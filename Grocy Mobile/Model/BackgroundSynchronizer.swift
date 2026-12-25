//
//  BackgroundSynchronizer.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.12.26.
//

import Foundation
import SwiftData
import Synchronization

/// What has to be done on the main actor after the background compared a server's answer with the stored data.
nonisolated enum StoreComparison: Sendable, Equatable {
    /// The store already has exactly this data.
    case unchanged
    /// Nothing was stored yet, so the background stored everything.
    case filled
    /// Only these objects differ: `changed` is the JSON array of the new and changed ones, `removed` are the stored ones to delete.
    case changed(Data, removed: [PersistentIdentifier])
}

/// Keeps a save in the background from bringing back data of a server the person just logged out of.
///
/// Every save in the background runs inside the lock and only for the current generation. Deleting the cached data starts a new
/// generation first, which waits for a running save, so the deletion includes what it wrote, and none can follow.
nonisolated final class StoreGate: Sendable {
    private let current = Mutex(0)

    var generation: Int { current.withLock { $0 } }

    func startNewGeneration() {
        current.withLock { $0 += 1 }
    }

    /// Runs `save`, or throws a `CancellationError` when the stored data was deleted since `generation`.
    func save(_ generation: Int, _ save: () throws -> Void) throws {
        try current.withLock { current in
            guard current == generation else { throw CancellationError() }
            try save()
        }
    }
}

/// Decodes the server's answers and compares them with the store away from the main thread, where that blocked the app (#390).
///
/// It only writes to a table that is still empty. Everything else is left to `SwiftDataSynchronizer` on the main actor, which
/// gets just the objects that differ. So nothing is changed or deleted behind the back of an open form or sheet, whose
/// objects belong to the main context, and unsaved edits aren't overwritten by an answer that didn't change.
///
/// `@Model` objects never leave the actor. Each call uses a new context, which reads what the main context saved last.
actor BackgroundSynchronizer {
    private let container: ModelContainer
    private let gate: StoreGate

    init(container: ModelContainer, gate: StoreGate) {
        self.container = container
        self.gate = gate
    }

    private func makeContext() -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }

    /// Compares a collection, and stores it if there's none yet.
    func compare<T: SyncedModel & SendableMetatype>(_ type: T.Type, with data: Data, generation: Int) throws -> StoreComparison {
        try Task.checkCancellation()
        let incoming = try Self.decode([T].self, from: data)
        let context = makeContext()
        let existing = try context.fetch(FetchDescriptor<T>())
        if existing.isEmpty {
            guard !incoming.isEmpty else { return .unchanged }
            for object in incoming {
                context.insert(object)
            }
            try gate.save(generation) { try context.save() }
            return .filled
        }
        let difference = SyncDifference(existing: existing, incoming: incoming)
        return try Self.comparison(changed: difference.changed, of: data, count: incoming.count, removed: difference.removed.map(\.persistentModelID))
    }

    /// Compares an object of which there is only one, and stores it if there's none yet.
    func compareSingleton<T: ContentComparable & SendableMetatype>(_ type: T.Type, with data: Data, generation: Int) throws -> StoreComparison {
        try Task.checkCancellation()
        let incoming = try Self.decode(T.self, from: data)
        let context = makeContext()
        let existing = try context.fetch(FetchDescriptor<T>())
        if existing.isEmpty {
            context.insert(incoming)
            try gate.save(generation) { try context.save() }
            return .filled
        }
        if existing.count == 1, let stored = existing.first, stored.hasSameContent(as: incoming) { return .unchanged }
        return .changed(data, removed: [])
    }

    /// Compares the stock, including the links to the products, and stores it with its links if there's none yet.
    func compareStock(with data: Data, generation: Int) throws -> StoreComparison {
        try Task.checkCancellation()
        let incoming = try Self.decode([StockElement].self, from: data)
        let context = makeContext()
        let existing = try context.fetch(FetchDescriptor<StockElement>())
        guard !(existing.isEmpty && incoming.isEmpty) else { return .unchanged }
        let products = Dictionary(try context.fetch(FetchDescriptor<MDProduct>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if existing.isEmpty {
            var seen = Set<Int>()
            for element in incoming where seen.insert(element.productID).inserted {
                element.product = products[element.productID]
                context.insert(element)
            }
            try gate.save(generation) { try context.save() }
            return .filled
        }

        var storedByProductID: [Int: StockElement] = [:]
        var removed: [PersistentIdentifier] = []
        let incomingProductIDs = Set(incoming.map(\.productID))
        for element in existing {
            // A second element of a product is left over from an earlier version, which replaced all elements on every sync.
            if incomingProductIDs.contains(element.productID), storedByProductID[element.productID] == nil {
                storedByProductID[element.productID] = element
            } else {
                removed.append(element.persistentModelID)
            }
        }
        let changed = incoming.indices.filter { index in
            guard let stored = storedByProductID[incoming[index].productID] else { return true }
            return stored != incoming[index] || stored.product?.persistentModelID != products[stored.productID]?.persistentModelID
        }
        return try Self.comparison(changed: changed, of: data, count: incoming.count, removed: removed)
    }

    /// The products whose stock isn't linked to them, for example because it was stored first.
    func productIDsOfUnlinkedStock() throws -> [Int] {
        let context = makeContext()
        let elements = try context.fetch(FetchDescriptor<StockElement>())
        guard !elements.isEmpty else { return [] }
        let products = Dictionary(
            try context.fetch(FetchDescriptor<MDProduct>()).map { ($0.id, $0.persistentModelID) },
            uniquingKeysWith: { first, _ in first }
        )
        return elements.filter { $0.product?.persistentModelID != products[$0.productID] }.map(\.productID)
    }

    // MARK: - Helpers

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError.decodingError(error: error)
        }
    }

    private static func comparison(changed: [Int], of data: Data, count: Int, removed: [PersistentIdentifier]) throws -> StoreComparison {
        if changed.isEmpty && removed.isEmpty { return .unchanged }
        if changed.count == count { return .changed(data, removed: removed) }
        // Only the part that differs, so the main actor doesn't decode the rest again.
        guard let objects = try JSONSerialization.jsonObject(with: data) as? [Any], objects.count == count else {
            throw APIError.internalError
        }
        return .changed(try JSONSerialization.data(withJSONObject: changed.map { objects[$0] }), removed: removed)
    }
}

/// Which objects of a server's answer differ from the stored ones.
nonisolated struct SyncDifference<T: SyncedModel> {
    /// The positions of the new and changed objects in the answer.
    private(set) var changed: [Int] = []
    /// The stored objects the server no longer has, and those with a generated ID that a changed one replaces.
    let removed: [T]

    init(existing: [T], incoming: [T]) {
        // The stored objects that aren't matched with an incoming one yet.
        var unmatched = Dictionary(grouping: existing, by: \.syncKey)
        // The unchanged objects first, so that of several objects with the same key, a changed one doesn't take the stored
        // object of an unchanged one.
        for (index, object) in incoming.enumerated() {
            if let match = unmatched[object.syncKey]?.firstIndex(where: { $0.hasSameContent(as: object) }) {
                unmatched[object.syncKey]?.remove(at: match)
            } else {
                changed.append(index)
            }
        }
        if !T.hasGeneratedID {
            // Inserting an object whose unique id already exists updates the stored row (upsert).
            // The existing instance keeps its identity, so views and relationships that hold it stay valid.
            // Deleting and re-inserting would invalidate them and nullify relationships such as StockElement.product.
            for index in changed where unmatched[incoming[index].syncKey]?.isEmpty == false {
                unmatched[incoming[index].syncKey]?.removeFirst()
            }
        }
        removed = unmatched.values.flatMap { $0 }
    }
}
