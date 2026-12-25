//
//  SwiftDataActor.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.25.
//

import Foundation
import SwiftData

/// Writes the server's data to SwiftData on the main actor, where the objects live that views, forms and sheets hold.
/// Decoding whole answers and comparing them with the store is `BackgroundSynchronizer`'s part; this gets what differs.
struct SwiftDataSynchronizer {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Syncs a collection: inserts new objects, updates changed ones and deletes those the server no longer has.
    /// Unchanged objects aren't touched, and without any change nothing is saved.
    /// - Returns: Whether something changed.
    @discardableResult
    func syncPersistentCollection<T: SyncedModel>(_ incomingObjects: [T]) throws -> Bool {
        let existingObjects: [T]
        do {
            existingObjects = try modelContext.fetch(FetchDescriptor<T>())
        } catch {
            // If fetch fails, clear and insert the new objects in a clean state
            try clearAndInsertObjects(incomingObjects)
            return true
        }
        return try synchronizeObjects(existing: existingObjects, incoming: incomingObjects)
    }

    /// Syncs one part of a collection, such as one product's stock entries. Only the stored objects that match `scope` are
    /// deleted when the server no longer has them; the rest of the collection stays as it is.
    @discardableResult
    func syncPersistentCollection<T: SyncedModel>(_ incomingObjects: [T], scope: Predicate<T>) throws -> Bool {
        let existingObjects = try modelContext.fetch(FetchDescriptor<T>(predicate: scope))
        return try synchronizeObjects(existing: existingObjects, incoming: incomingObjects)
    }

    /// Generic sync for singleton models (one instance exists).
    /// Replaces the stored object with the new value, unless both have the same content.
    /// - Returns: The object that is stored now.
    @discardableResult
    func syncSingletonModel<T: ContentComparable>(
        _ modelType: T.Type,
        with value: T?
    ) throws -> T? {
        if let value, let stored = try? modelContext.fetch(FetchDescriptor<T>()), stored.count == 1, let current = stored.first,
            current.hasSameContent(as: value)
        {
            return current
        }
        do {
            try modelContext.delete(model: modelType)
            if let value = value {
                modelContext.insert(value)
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        return value
    }

    /// Specialized sync for StockElement with product relationship resolution.
    /// Fetches MDProducts from modelContext to establish relationships.
    func syncStockElements(
        _ stockElements: [StockElement]
    ) throws {
        do {
            let existing = try modelContext.fetch(FetchDescriptor<StockElement>())

            // Matched by product: the server has one stock element per product, and decoded elements get a new `id`
            // each time. Updating the stored element in place keeps it alive, so a sheet or a row that still holds
            // it doesn't read a deleted object (which crashes SwiftData: "backing data was detached from a context").
            var existingByProductID: [Int: StockElement] = [:]
            for item in existing {
                if existingByProductID[item.productID] == nil {
                    existingByProductID[item.productID] = item
                } else {
                    // A duplicate from an earlier version, which replaced all elements on every sync.
                    modelContext.delete(item)
                }
            }

            // Delete the products that left the stock
            let incomingProductIDs = Set(stockElements.map(\.productID))
            for (productID, item) in existingByProductID where !incomingProductIDs.contains(productID) {
                modelContext.delete(item)
                existingByProductID[productID] = nil
            }

            // Fetch all products for relationship resolution
            let productsById = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDProduct>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            write(stockElements, stored: existingByProductID, products: productsById)
            try saveIfChanged()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    // MARK: - After a comparison in the background

    /// Whether objects of this type have changes that aren't saved, for example in an open form. The background doesn't see
    /// them, so these types are compared here.
    func hasUnsavedChanges<T: PersistentModel>(of type: T.Type) -> Bool {
        guard modelContext.hasChanges else { return false }
        return modelContext.changedModelsArray.contains { $0 is T } || modelContext.insertedModelsArray.contains { $0 is T }
            || modelContext.deletedModelsArray.contains { $0 is T }
    }

    /// Writes the objects that `BackgroundSynchronizer` found to be new or changed, and deletes the removed ones.
    func apply<T: SyncedModel>(changed: [T], removed: [PersistentIdentifier]) throws {
        do {
            try delete(T.self, ids: removed)
            for object in changed {
                // Updates the stored row with the same id (see `SyncDifference`).
                modelContext.insert(object)
            }
            try saveIfChanged()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// The same for the stock, whose stored elements are updated in place (see `syncStockElements`).
    func applyStock(changed: [StockElement], removed: [PersistentIdentifier]) throws {
        do {
            try delete(StockElement.self, ids: removed)
            let productIDs = changed.map(\.productID)
            let stored = Dictionary(
                try modelContext.fetch(FetchDescriptor<StockElement>(predicate: #Predicate { productIDs.contains($0.productID) }))
                    .filter { !$0.isDeleted }.map { ($0.productID, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let products = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { productIDs.contains($0.id) })).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            write(changed, stored: stored, products: products)
            try saveIfChanged()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func delete<T: PersistentModel>(_ type: T.Type, ids: [PersistentIdentifier]) throws {
        guard !ids.isEmpty else { return }
        for object in try modelContext.fetch(FetchDescriptor<T>(predicate: #Predicate { ids.contains($0.persistentModelID) })) {
            modelContext.delete(object)
        }
    }

    /// Updates the stored elements in place, inserts the others and links them to their products.
    private func write(_ elements: [StockElement], stored: [Int: StockElement], products: [Int: MDProduct]) {
        var storedByProductID = stored
        for element in elements {
            let product = products[element.productID]
            if let stored = storedByProductID[element.productID] {
                stored.update(from: element)
                if stored.product?.persistentModelID != product?.persistentModelID {
                    stored.product = product
                }
            } else {
                // Link to existing product if available
                if let product {
                    element.product = product
                }
                modelContext.insert(element)
                storedByProductID[element.productID] = element
            }
        }
    }

    /// Links the stock elements of these products (or all) to them. Needed when the stock was synced before the products.
    func linkStockElementsToProducts(productIDs: [Int]? = nil) throws {
        do {
            var productsDescriptor = FetchDescriptor<MDProduct>()
            var stockDescriptor = FetchDescriptor<StockElement>()
            if let productIDs {
                guard !productIDs.isEmpty else { return }
                productsDescriptor.predicate = #Predicate { productIDs.contains($0.id) }
                stockDescriptor.predicate = #Predicate { productIDs.contains($0.productID) }
            }
            let productsById = Dictionary(
                try modelContext.fetch(productsDescriptor).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var changed = false
            for element in try modelContext.fetch(stockDescriptor) {
                let product = productsById[element.productID]
                if element.product?.persistentModelID != product?.persistentModelID {
                    element.product = product
                    changed = true
                }
            }
            if changed {
                try modelContext.save()
            }
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Clears existing objects and inserts new ones atomically.
    private func clearAndInsertObjects<T: PersistentModel>(_ newObjects: [T]) throws {
        let fetchDescriptor = FetchDescriptor<T>()
        let existingObjects = try modelContext.fetch(fetchDescriptor)

        // Delete all existing objects
        for object in existingObjects {
            modelContext.delete(object)
        }

        // Insert new objects
        for newObject in newObjects {
            modelContext.insert(newObject)
        }

        // Save with error handling
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Synchronizes existing objects with incoming data, handling inserts, updates, and deletes.
    /// All operations are performed atomically within the model context.
    /// - Returns: Whether something changed.
    private func synchronizeObjects<T: SyncedModel>(
        existing: [T],
        incoming: [T]
    ) throws -> Bool {
        let difference = SyncDifference(existing: existing, incoming: incoming)
        for index in difference.changed {
            modelContext.insert(incoming[index])
        }
        for object in difference.removed {
            modelContext.delete(object)
        }

        // Save all changes atomically
        do {
            try saveIfChanged()
        } catch {
            // Rollback on any error to maintain consistency
            modelContext.rollback()
            throw error
        }
        return !difference.changed.isEmpty || !difference.removed.isEmpty
    }

    /// Saves only when there's something to save, because every save makes the views' queries fetch again.
    private func saveIfChanged() throws {
        if modelContext.hasChanges {
            try modelContext.save()
        }
    }
}
