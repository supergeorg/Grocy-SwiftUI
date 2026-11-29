//
//  ProductPurchaseSummariesTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Last purchase and average price of products")
struct ProductPurchaseSummariesTests {
    @Test("A row of products_last_purchased is decoded, as Grocy 4.7.1 returns it")
    func lastPurchased() throws {
        let json = """
            [{"id":1,"product_id":70,"amount":2,"best_before_date":"2026-11-29","purchased_date":"2026-11-29","location_id":47,
            "shopping_location_id":null,"price":1.25},
            {"id":1,"product_id":"71","amount":1,"best_before_date":"2999-12-31","purchased_date":"2026-11-28","location_id":47,
            "shopping_location_id":null,"price":null}]
            """
        let purchases = try JSONDecoder().decode(ProductsLastPurchased.self, from: Data(json.utf8))
        #expect(purchases.map(\.productID) == [70, 71])
        #expect(purchases[0].price == 1.25)
        #expect(purchases[1].price == nil)
        let components = Calendar.current.dateComponents([.year, .month, .day], from: try #require(purchases[0].purchasedDate))
        #expect(components.year == 2026 && components.month == 11 && components.day == 29)
    }

    @Test("A row of products_average_price is decoded")
    func averagePrice() throws {
        let json = #"[{"id":1,"product_id":70,"price":1.25},{"id":1,"product_id":71,"price":"2.5"}]"#
        let prices = try JSONDecoder().decode(ProductsAveragePrice.self, from: Data(json.utf8))
        #expect(prices.map(\.productID) == [70, 71])
        #expect(prices.map(\.price) == [1.25, 2.5])
    }
}
