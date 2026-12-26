//
//  Grocy48IntegrationTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 19.12.26.
//

import Foundation
import SwiftData
import Testing

@testable import Grocy_Mobile

/// What changed with Grocy 4.8.0, against a real Grocy server. Every test runs on both supported versions:
/// on 4.8.0 it checks the new behavior, on 4.7.1 that the app hides the feature or does the same itself.
/// Run it against both: `TestServer/run-integration-tests.sh` and `GROCY_VERSION=4.7.1 TestServer/run-integration-tests.sh`.
@MainActor
@Suite(
    "Grocy 4.8.0 changes against a real Grocy server",
    .tags(.integration),
    .serialized,
    .enabled(if: GrocyTestServer.isConfigured, GrocyTestServer.notConfiguredComment)
)
struct Grocy48IntegrationTests {
    let grocyVM: GrocyViewModel
    let container: ModelContainer
    let profileContainer: ModelContainer

    init() async throws {
        (grocyVM, container, profileContainer) = try await GrocyTestServer.makeLoggedInViewModel()
    }

    // MARK: - Helpers

    /// Objects to delete after a test, newest first, also when it fails.
    private final class Cleanup {
        var objects: [(ObjectEntities, Int)] = []
        func add(_ object: ObjectEntities, _ id: Int) { objects.insert((object, id), at: 0) }
    }

    private func withCleanup(_ body: (Cleanup) async throws -> Void) async throws {
        let cleanup = Cleanup()
        do {
            try await body(cleanup)
        } catch {
            for (object, id) in cleanup.objects { try? await grocyVM.deleteMDObject(object: object, id: id) }
            throw error
        }
        for (object, id) in cleanup.objects { try? await grocyVM.deleteMDObject(object: object, id: id) }
    }

    private func uniqueName(_ prefix: String) -> String {
        "IT \(prefix) \(UUID().uuidString.prefix(8))"
    }

    private func createLocation(_ cleanup: Cleanup) async throws -> Int {
        let id = try await grocyVM.postMDObject(object: .locations, content: MDLocation(name: uniqueName("Location"))).createdObjectID
        cleanup.add(.locations, id)
        return id
    }

    private func createProduct(locationID: Int, dueType: DueType = .bestBefore, _ cleanup: Cleanup) async throws -> Int {
        let unitID = try await grocyVM.postMDObject(object: .quantity_units, content: MDQuantityUnit(name: uniqueName("Unit"))).createdObjectID
        cleanup.add(.quantity_units, unitID)
        let product = MDProduct(
            name: uniqueName("Product"),
            locationID: locationID,
            quIDPurchase: unitID,
            quIDStock: unitID,
            quIDConsume: unitID,
            quIDPrice: unitID,
            dueType: dueType
        )
        let id = try await grocyVM.postMDObject(object: .products, content: product).createdObjectID
        // Before its unit, so the unit can be deleted.
        cleanup.add(.products, id)
        return id
    }

    private func purchase(productID: Int, locationID: Int, bestBefore: String = "2999-12-31") async throws {
        let buy = ProductBuy(
            amount: 1,
            bestBeforeDate: bestBefore,
            transactionType: .purchase,
            price: nil,
            locationID: locationID,
            storeID: nil,
            note: nil
        )
        try await grocyVM.postStockObject(id: productID, stockModePost: .add, content: buy)
    }

    private func createUserfield(entity: String, _ cleanup: Cleanup) async throws -> String {
        let name = "it\(UUID().uuidString.prefix(8).lowercased())"
        let field = MDUserField(
            id: -1,
            name: name,
            entity: entity,
            caption: "IT field",
            type: UserFieldType.textSingleLine.rawValue,
            showAsColumnInTables: false
        )
        let id = try await grocyVM.postMDObject(object: .userfields, content: field).createdObjectID
        cleanup.add(.userfields, id)
        return name
    }

    private var isGrocy48: Bool { grocyVM.serverSupports(.copyShoppingList) }

    // MARK: - Stock entry userfields

    /// They're saved under the edit's transaction ID and read by the `stock_id`. The first value matters: Grocy silently drops
    /// one that's sent under the `stock_id`.
    @Test("Userfield values of a stock entry are saved and come with the entries")
    func stockEntryUserfields() async throws {
        try await withCleanup { cleanup in
            let field = try await createUserfield(entity: "stock", cleanup)
            let locationID = try await createLocation(cleanup)
            let productID = try await createProduct(locationID: locationID, cleanup)
            try await purchase(productID: productID, locationID: locationID)
            await grocyVM.requestData(objects: [.stock])
            let entry = try #require(try container.mainContext.fetch(FetchDescriptor<StockEntry>()).first { $0.productID == productID })

            for value in ["First", "Kept"] {
                var changes = UserfieldChanges()
                changes.values[field] = value
                let bookings = try await grocyVM.putStockProductEntry(id: entry.id, content: entry)
                try await grocyVM.saveStockEntryUserfields(bookings: bookings, changes: changes)
                #expect(try await grocyVM.getUserfieldValues(entity: "stock", objectID: entry.stockID).values[field] == value)
            }
            #expect(try await grocyVM.getUserfieldValuesOfObjects(.stock)[entry.id]?[field] == "Kept")
        }
    }

    // MARK: - Shopping list copy

    @Test("Copying a shopping list copies its items (4.8.0); 4.7.1 doesn't have it")
    func copyShoppingList() async throws {
        try await withCleanup { cleanup in
            let listID = try await grocyVM.postMDObject(object: .shopping_lists, content: ShoppingListDescription(name: uniqueName("List")))
                .createdObjectID
            cleanup.add(.shopping_lists, listID)
            for note in ["Apples", "Bread"] {
                let itemID = try await grocyVM.postMDObject(object: .shopping_list, content: ShoppingListItem(note: note, amount: 2, shoppingListID: listID))
                    .createdObjectID
                cleanup.add(.shopping_list, itemID)
            }

            guard isGrocy48 else {
                await #expect(throws: (any Error).self) { _ = try await grocyVM.copyShoppingList(listID: listID) }
                return
            }

            let copyID = try await grocyVM.copyShoppingList(listID: listID)
            cleanup.add(.shopping_lists, copyID)
            let items: [ShoppingListItem] = try await grocyVM.grocyApi.getObject(object: .shopping_list)
            let copiedItems = items.filter { $0.shoppingListID == copyID }
            for item in copiedItems { cleanup.add(.shopping_list, item.id) }
            #expect(copiedItems.map(\.note).sorted() == ["Apples", "Bread"])
            #expect(copiedItems.allSatisfy { $0.amount == 2 })

            await grocyVM.requestData(objects: [.shopping_lists])
            let lists = try container.mainContext.fetch(FetchDescriptor<ShoppingListDescription>())
            #expect(lists.contains(where: { $0.id == copyID }))
        }
    }

    // MARK: - Due date type preset

    @Test("The due date type preset for new products is a user setting of 4.8.0 only")
    func dueTypePreset() async throws {
        let key = GrocyUserSettings.CodingKeys.productPresetsDefaultDueType.rawValue
        guard grocyVM.serverSupports(.productPresetDueType) else {
            await grocyVM.requestData(additionalObjects: [.user_settings])
            #expect(grocyVM.userSettings?.productPresetsDefaultDueType == nil)
            return
        }

        try await grocyVM.putUserSettingsEntry(settingKey: key, content: GrocyUserSettingsInt(value: DueType.expires.rawValue))
        do {
            grocyVM.timeStampsAdditionalObjects[.user_settings] = nil
            await grocyVM.requestData(additionalObjects: [.user_settings])
            #expect(grocyVM.userSettings?.productPresetsDefaultDueType == DueType.expires.rawValue)
        }
        try await grocyVM.putUserSettingsEntry(settingKey: key, content: GrocyUserSettingsInt(value: DueType.bestBefore.rawValue))
    }

    // MARK: - Open at a location

    @Test("Opening with a location only opens stock there on 4.8.0")
    func openAtLocation() async throws {
        try await withCleanup { cleanup in
            let first = try await createLocation(cleanup)
            let second = try await createLocation(cleanup)
            let productID = try await createProduct(locationID: first, cleanup)
            try await purchase(productID: productID, locationID: first)
            try await purchase(productID: productID, locationID: second)

            try await grocyVM.postStockObject(id: productID, stockModePost: .open, content: ProductOpen(amount: 1, locationID: second))

            let entries: StockEntries = try await grocyVM.grocyApi.getStockProductInfo(stockModeGet: .entries, productID: productID, queries: nil)
            let opened = entries.filter(\.stockEntryOpen)
            #expect(opened.count == 1)
            if grocyVM.serverSupports(.openProductAtLocation) {
                #expect(opened.first?.locationID == second)
            }
            // Delete the stock with the product: consume everything first, Grocy refuses to delete a product in stock.
            let consume = ProductConsume(amount: 2, transactionType: .consume, spoiled: false)
            try await grocyVM.postStockObject(id: productID, stockModePost: .consume, content: consume)
        }
    }

    // MARK: - Overdue and expired

    @Test("An expired product is counted as expired only, not also as overdue")
    func expiredIsNotOverdue() async throws {
        try await withCleanup { cleanup in
            let location = try await createLocation(cleanup)
            let overdueID = try await createProduct(locationID: location, dueType: .bestBefore, cleanup)
            let expiredID = try await createProduct(locationID: location, dueType: .expires, cleanup)
            // Two days ago, so it's in the past also in the server's time zone.
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let date = formatter.string(from: Date().addingTimeInterval(-2 * 24 * 60 * 60))
            try await purchase(productID: overdueID, locationID: location, bestBefore: date)
            try await purchase(productID: expiredID, locationID: location, bestBefore: date)

            grocyVM.timeStampsAdditionalObjects[.volatileStock] = nil
            await grocyVM.requestData(additionalObjects: [.volatileStock])
            let volatileStock = try #require(grocyVM.volatileStock)
            #expect(volatileStock.overdueProducts.contains(where: { $0.productID == overdueID }))
            #expect(!volatileStock.overdueProducts.contains(where: { $0.productID == expiredID }))
            #expect(volatileStock.expiredProducts.contains(where: { $0.productID == expiredID }))

            for productID in [overdueID, expiredID] {
                try await grocyVM.postStockObject(
                    id: productID,
                    stockModePost: .consume,
                    content: ProductConsume(amount: 1, transactionType: .consume, spoiled: false)
                )
            }
        }
    }

    // MARK: - Userfields of copies

    @Test("A copied product keeps its userfield values on both versions")
    func copiedProductKeepsUserfields() async throws {
        try await withCleanup { cleanup in
            let field = try await createUserfield(entity: "products", cleanup)
            let location = try await createLocation(cleanup)
            let productID = try await createProduct(locationID: location, cleanup)
            try await grocyVM.putUserfieldValues(entity: "products", objectID: productID, values: [field: "Kept"])

            let copyID = try await grocyVM.copyProduct(productID: productID)
            cleanup.add(.products, copyID)

            let values = try await grocyVM.getUserfieldValues(entity: "products", objectID: copyID).values
            #expect(values[field] == "Kept")
        }
    }

    @Test("A copied recipe keeps its userfield values on both versions")
    func copiedRecipeKeepsUserfields() async throws {
        try await withCleanup { cleanup in
            let field = try await createUserfield(entity: "recipes", cleanup)
            let recipeID = try await grocyVM.postMDObject(object: .recipes, content: Recipe(name: uniqueName("Recipe"))).createdObjectID
            cleanup.add(.recipes, recipeID)
            try await grocyVM.putUserfieldValues(entity: "recipes", objectID: recipeID, values: [field: "Kept"])

            let copyID = try await grocyVM.copyRecipe(recipeID: recipeID)
            cleanup.add(.recipes, copyID)

            let values = try await grocyVM.getUserfieldValues(entity: "recipes", objectID: copyID).values
            #expect(values[field] == "Kept")
        }
    }
}
