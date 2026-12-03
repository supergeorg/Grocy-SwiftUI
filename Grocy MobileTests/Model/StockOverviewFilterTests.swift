//
//  StockOverviewFilterTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import SwiftData
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Stock overview filter")
struct StockOverviewFilterTests {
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

    /// Milk (group 1), Cheese (group 2, its parent is Milk) and Bread (group 1).
    private func elements() throws -> [StockElement] {
        let milk = MDProduct(id: 1, name: "Milk")
        milk.productGroupID = 1
        let cheese = MDProduct(id: 2, name: "Cheese")
        cheese.productGroupID = 2
        cheese.parentProductID = 1
        let bread = MDProduct(id: 3, name: "Bread")
        bread.productGroupID = 1
        try sync.syncPersistentCollection([milk, cheese, bread])
        return try context.fetch(FetchDescriptor<MDProduct>(sortBy: [SortDescriptor(\.id)])).map(StockElement.init(notInStock:))
    }

    private func names(_ elements: [StockElement]) -> Set<String> {
        Set(elements.compactMap { $0.product?.name })
    }

    @Test("The search also matches the parent product's name")
    func searchMatchesParent() throws {
        var filter = StockOverviewFilter()
        filter.searchString = "milk"
        filter.productNamesByID = [1: "Milk", 2: "Cheese", 3: "Bread"]
        #expect(names(filter.apply(to: try elements()).filtered) == ["Milk", "Cheese"])
    }

    @Test("Product group, shopping list and location filters")
    func filters() throws {
        let elements = try elements()
        var filter = StockOverviewFilter()
        filter.productGroupID = 1
        #expect(names(filter.apply(to: elements).filtered) == ["Milk", "Bread"])

        filter = StockOverviewFilter()
        filter.shoppingList = .onShoppingList
        filter.productIDsOnShoppingList = [3]
        #expect(names(filter.apply(to: elements).filtered) == ["Bread"])
        filter.shoppingList = .notOnShoppingList
        #expect(names(filter.apply(to: elements).filtered) == ["Milk", "Cheese"])

        filter = StockOverviewFilter()
        filter.productIDsAtLocation = [2]
        #expect(names(filter.apply(to: elements).filtered) == ["Cheese"])
    }

    @Test("Overdue leaves out the expired products")
    func overdueWithoutExpired() throws {
        var filter = StockOverviewFilter()
        filter.status = .overdue
        filter.overdueProductIDs = [1, 2]
        filter.expiredProductIDs = [2]
        #expect(names(filter.apply(to: try elements()).filtered) == ["Milk"])
        filter.status = .expired
        #expect(names(filter.apply(to: try elements()).filtered) == ["Cheese"])
    }

    @Test("Grouped by product group")
    func grouping() throws {
        var filter = StockOverviewFilter()
        filter.grouping = .productGroup
        let grouped = filter.apply(to: try elements()).grouped
        #expect(names(grouped[AnyHashable(1)] ?? []) == ["Milk", "Bread"])
        #expect(names(grouped[AnyHashable(2)] ?? []) == ["Cheese"])
    }
}
