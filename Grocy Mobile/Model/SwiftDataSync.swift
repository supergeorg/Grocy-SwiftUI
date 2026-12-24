//
//  SwiftDataActor.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.25.
//

import Foundation
import SwiftData

/// Helper struct for synchronizing SwiftData operations within a MainActor context.
/// This avoids the overhead and concurrency issues of a separate ModelActor
/// while maintaining proper transaction semantics.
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

            for element in stockElements {
                let product = productsById[element.productID]
                if let stored = existingByProductID[element.productID] {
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
                    existingByProductID[element.productID] = element
                }
            }

            try saveIfChanged()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Links every stock element to its product. Needed when the stock was synced before the products.
    func linkStockElementsToProducts() throws {
        do {
            let productsById = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDProduct>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var changed = false
            for element in try modelContext.fetch(FetchDescriptor<StockElement>()) {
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
        // The stored objects that aren't matched with an incoming one yet.
        var unmatched = Dictionary(grouping: existing, by: \.syncKey)
        var changed = false
        var changedObjects: [T] = []

        // Phase 1: Leave the objects that didn't change alone. First, so that of several objects with the same key,
        // a changed one doesn't take the stored object of an unchanged one.
        for newObject in incoming {
            if let index = unmatched[newObject.syncKey]?.firstIndex(where: { $0.hasSameContent(as: newObject) }) {
                unmatched[newObject.syncKey]?.remove(at: index)
            } else {
                changedObjects.append(newObject)
            }
        }

        // Phase 2: Handle insertions and updates
        for newObject in changedObjects {
            if !T.hasGeneratedID, unmatched[newObject.syncKey]?.isEmpty == false {
                // Inserting an object whose unique id already exists updates the stored row (upsert).
                // The existing instance keeps its identity, so views and relationships that hold it stay valid.
                // Deleting and re-inserting would invalidate them and nullify relationships such as StockElement.product.
                unmatched[newObject.syncKey]?.removeFirst()
            }
            modelContext.insert(newObject)
            changed = true
        }

        // Phase 3: Delete the objects the server no longer has, and those with a generated ID that were replaced
        for object in unmatched.values.joined() {
            modelContext.delete(object)
            changed = true
        }

        // Phase 4: Save all changes atomically
        do {
            try saveIfChanged()
        } catch {
            // Rollback on any error to maintain consistency
            modelContext.rollback()
            throw error
        }
        return changed
    }

    /// Saves only when there's something to save, because every save makes the views' queries fetch again.
    private func saveIfChanged() throws {
        if modelContext.hasChanges {
            try modelContext.save()
        }
    }
}
