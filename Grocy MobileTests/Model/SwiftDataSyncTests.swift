//
//  SwiftDataSyncTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 13.11.26.
//

import Foundation
import SwiftData
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("SwiftData synchronization")
struct SwiftDataSyncTests {
    let container: ModelContainer
    let context: ModelContext
    let sync: SwiftDataSynchronizer

    init() throws {
        let schema = Schema(Grocy_MobileApp.mainModelTypes)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        context = container.mainContext
        context.autosaveEnabled = false
        sync = SwiftDataSynchronizer(modelContext: context)
    }

    private func stockElement(productID: Int, amount: Double = 1) throws -> StockElement {
        let json = """
            {"amount": \(amount), "amount_aggregated": \(amount), "value": 0, "best_before_date": "2999-12-31",
             "amount_opened": 0, "amount_opened_aggregated": 0, "is_aggregated_amount": 0, "due_type": 1, "product_id": \(productID)}
            """
        return try JSONDecoder().decode(StockElement.self, from: Data(json.utf8))
    }

    @Test("A changed object updates the stored object in place")
    func changedObjectKeepsIdentity() throws {
        try sync.syncPersistentCollection([MDLocation(id: 1, name: "Fridge"), MDLocation(id: 2, name: "Pantry")])
        let original = try #require(try context.fetch(FetchDescriptor<MDLocation>(predicate: #Predicate { $0.id == 1 })).first)
        let originalID = original.persistentModelID

        try sync.syncPersistentCollection([MDLocation(id: 1, name: "Freezer"), MDLocation(id: 2, name: "Pantry")])

        let stored = try context.fetch(FetchDescriptor<MDLocation>(sortBy: [SortDescriptor(\.id)]))
        #expect(stored.map(\.name) == ["Freezer", "Pantry"])
        #expect(stored.first?.persistentModelID == originalID)
        #expect(original.name == "Freezer")
    }

    @Test("Syncing one product's stock entries keeps the other products' entries")
    func scopedSyncKeepsOtherObjects() throws {
        try sync.syncPersistentCollection([
            StockEntry(id: 1, productID: 1), StockEntry(id: 2, productID: 1), StockEntry(id: 3, productID: 2),
        ])

        let productIDs = [1]
        try sync.syncPersistentCollection([StockEntry(id: 2, productID: 1)], scope: #Predicate<StockEntry> { productIDs.contains($0.productID) })

        let stored = try context.fetch(FetchDescriptor<StockEntry>(sortBy: [SortDescriptor(\.id)]))
        #expect(stored.map(\.id) == [2, 3])
    }

    @Test("An ID the server sends twice doesn't crash the sync")
    func duplicateID() throws {
        try sync.syncPersistentCollection([MDLocation(id: 1, name: "Fridge"), MDLocation(id: 1, name: "Fridge")])

        #expect(try context.fetch(FetchDescriptor<MDLocation>()).map(\.id) == [1])
    }

    @Test("An unknown due type is read as best before instead of crashing")
    func unknownDueType() throws {
        let json = """
            {"amount": 1, "amount_aggregated": 1, "value": 0, "best_before_date": "2999-12-31",
             "amount_opened": 0, "amount_opened_aggregated": 0, "is_aggregated_amount": 0, "due_type": 0, "product_id": 1}
            """
        #expect(try JSONDecoder().decode(StockElement.self, from: Data(json.utf8)).dueType == .bestBefore)
    }

    @Test("Objects missing from the server are deleted")
    func removedObjectIsDeleted() throws {
        try sync.syncPersistentCollection([MDLocation(id: 1, name: "Fridge"), MDLocation(id: 2, name: "Pantry")])
        try sync.syncPersistentCollection([MDLocation(id: 2, name: "Pantry")])

        let stored = try context.fetch(FetchDescriptor<MDLocation>())
        #expect(stored.map(\.id) == [2])
    }

    @Test("Syncing the stock again updates the stored element in place, so views holding it keep a live object")
    func stockSyncKeepsElement() throws {
        try sync.syncStockElements([try stockElement(productID: 1, amount: 1), try stockElement(productID: 2)])
        let original = try #require(try context.fetch(FetchDescriptor<StockElement>(predicate: #Predicate { $0.productID == 1 })).first)
        let originalID = original.persistentModelID

        try sync.syncStockElements([try stockElement(productID: 1, amount: 3), try stockElement(productID: 2)])

        let stored = try context.fetch(FetchDescriptor<StockElement>(sortBy: [SortDescriptor(\.productID)]))
        #expect(stored.count == 2)
        #expect(stored.first?.persistentModelID == originalID)
        #expect(original.amount == 3)
        #expect(original.dueType == .bestBefore)
    }

    @Test("A product that left the stock loses its stock element")
    func stockSyncDeletesRemovedProduct() throws {
        try sync.syncStockElements([try stockElement(productID: 1), try stockElement(productID: 2)])
        try sync.syncStockElements([try stockElement(productID: 2)])

        let stored = try context.fetch(FetchDescriptor<StockElement>())
        #expect(stored.map(\.productID) == [2])
    }

    @Test("A stock element the sync deleted is marked removed, a live or display-only one isn't")
    func removedStockElementIsMarked() throws {
        try sync.syncStockElements([try stockElement(productID: 1), try stockElement(productID: 2)])
        let elements = try context.fetch(FetchDescriptor<StockElement>(sortBy: [SortDescriptor(\.productID)]))
        let leaving = try #require(elements.first { $0.productID == 1 })
        let staying = try #require(elements.first { $0.productID == 2 })
        #expect(!leaving.isRemoved)

        try sync.syncStockElements([try stockElement(productID: 2)])
        #expect(leaving.isRemoved)
        #expect(!staying.isRemoved)
        #expect(!StockElement(notInStock: MDProduct(id: 3, name: "Not in stock")).isRemoved)
    }

    @Test("Updating a product keeps the stock element's link to it")
    func productUpdateKeepsStockLink() throws {
        try sync.syncPersistentCollection([MDProduct(id: 1, name: "Milk")])
        try sync.syncStockElements([try stockElement(productID: 1)])

        try sync.syncPersistentCollection([MDProduct(id: 1, name: "Oat milk")])

        let element = try #require(try context.fetch(FetchDescriptor<StockElement>()).first)
        #expect(element.product?.name == "Oat milk")
    }

    @Test("Stock synced before the products is linked once the products arrive")
    func stockBeforeProductsIsLinked() throws {
        try sync.syncStockElements([try stockElement(productID: 1)])
        #expect(try context.fetch(FetchDescriptor<StockElement>()).first?.product == nil)

        try sync.syncPersistentCollection([MDProduct(id: 1, name: "Milk")])
        try sync.linkStockElementsToProducts()

        let element = try #require(try context.fetch(FetchDescriptor<StockElement>()).first)
        #expect(element.product?.name == "Milk")
    }

    @Test("A new object is posted without its ID, so the server picks it")
    func postWithoutID() throws {
        let json = try JSONEncoder().encode(MDLocation(id: 7, name: "Fridge"))
        let posted = try #require(try JSONSerialization.jsonObject(with: GrocyViewModel.removingID(from: json)) as? [String: Any])
        #expect(posted["id"] == nil)
        #expect(posted["name"] as? String == "Fridge")
    }

    @Test("Resetting the cache removes the data from the store")
    func deleteAllCachedDataIsPersisted() throws {
        let profileSchema = Schema([ServerProfile.self, LoginCustomHeader.self])
        let profileContainer = try ModelContainer(
            for: profileSchema,
            configurations: ModelConfiguration(schema: profileSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let grocyVM = GrocyViewModel(modelContext: context, profileModelContext: profileContainer.mainContext)

        try sync.syncPersistentCollection([MDLocation(id: 1, name: "Fridge")])
        try sync.syncPersistentCollection([MDTaskCategory(id: 1, name: "Cleaning")])
        try sync.syncStockElements([try stockElement(productID: 1)])

        grocyVM.deleteAllCachedData()

        // A separate context only sees what was saved to the store.
        let otherContext = ModelContext(container)
        #expect(try otherContext.fetchCount(FetchDescriptor<MDLocation>()) == 0)
        #expect(try otherContext.fetchCount(FetchDescriptor<MDTaskCategory>()) == 0)
        #expect(try otherContext.fetchCount(FetchDescriptor<StockElement>()) == 0)
    }
}
