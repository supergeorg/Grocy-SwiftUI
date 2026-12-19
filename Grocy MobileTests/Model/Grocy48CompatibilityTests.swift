//
//  Grocy48CompatibilityTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 19.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Grocy 4.7.1 and 4.8.0")
struct Grocy48CompatibilityTests {
    private static func element(productID: Int, dueType: Int, date: String) -> String {
        """
        {"amount":"1","amount_aggregated":"1","value":"0","best_before_date":"\(date)","amount_opened":"0",
        "amount_opened_aggregated":"0","is_aggregated_amount":"0","due_type":"\(dueType)","product_id":"\(productID)"}
        """
    }

    @Test("Grocy 4.7.1 lists expired products as overdue too, the app counts them once")
    func overdueLeavesOutExpiredProducts() throws {
        let overdue = Self.element(productID: 1, dueType: 1, date: "2026-12-01")
        let expired = Self.element(productID: 2, dueType: 2, date: "2026-12-01")
        // As Grocy 4.7.1 returns it: the expired product is in both lists.
        let json = """
            {"due_products":[],"overdue_products":[\(overdue),\(expired)],"expired_products":[\(expired)],"missing_products":[]}
            """
        let volatileStock = try JSONDecoder().decode(VolatileStock.self, from: Data(json.utf8))
        #expect(volatileStock.overdueProducts.map(\.productID) == [1])
        #expect(volatileStock.expiredProducts.map(\.productID) == [2])
    }

    @Test("Grocy 4.8.0's lists are kept as they are")
    func grocy480ListsAreKept() throws {
        let overdue = Self.element(productID: 1, dueType: 1, date: "2026-12-01")
        let expired = Self.element(productID: 2, dueType: 2, date: "2026-12-01")
        let json = """
            {"due_products":[],"overdue_products":[\(overdue)],"expired_products":[\(expired)],"missing_products":[]}
            """
        let volatileStock = try JSONDecoder().decode(VolatileStock.self, from: Data(json.utf8))
        #expect(volatileStock.overdueProducts.map(\.productID) == [1])
        #expect(volatileStock.expiredProducts.map(\.productID) == [2])
    }

    @Test("Opening sends the location only when there is one")
    func openSendsTheLocation() throws {
        let withLocation = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ProductOpen(amount: 1, locationID: 3))) as? [String: Any]
        #expect(withLocation?["location_id"] as? Int == 3)
        let withoutLocation = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ProductOpen(amount: 1))) as? [String: Any]
        #expect(withoutLocation?["location_id"] == nil)
    }

    @Test("The due date type preset is read from the user settings")
    func decodesTheDueTypePreset() throws {
        let settings = try JSONDecoder().decode(GrocyUserSettings.self, from: Data(#"{"product_presets_default_due_type":"2"}"#.utf8))
        #expect(settings.productPresetsDefaultDueType == 2)
        let older = try JSONDecoder().decode(GrocyUserSettings.self, from: Data("{}".utf8))
        #expect(older.productPresetsDefaultDueType == nil)
    }
}
