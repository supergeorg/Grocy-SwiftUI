//
//  PriceFormatTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 26.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Price formats")
struct PriceFormatTests {
    @Test("Prices are shown with two decimals", arguments: [(3.0, "$3.00"), (2.5, "$2.50"), (2.8525, "$2.85")])
    func display(price: Double, expected: String) {
        let formatter = CachedFormatter.currencyFormatter(currencyCode: "USD", localizationKey: "en")
        #expect(formatter.string(from: NSNumber(value: price)) == expected)
    }

    @Test("A currency without decimals doesn't get any")
    func yen() throws {
        let formatter = CachedFormatter.currencyFormatter(currencyCode: "JPY", localizationKey: "en")
        #expect(try #require(formatter.string(from: 300)).hasSuffix("300"))
    }

    @Test("A price field shows two decimals, also for a whole price", arguments: [3.0, 2.5], [0, 2, 4])
    func input(price: Double, decimalPlacesSetting: Int) throws {
        let userSettings = try JSONDecoder().decode(
            GrocyUserSettings.self,
            from: Data(#"{"stock_decimal_places_prices_input": \#(decimalPlacesSetting)}"#.utf8)
        )
        let formatter = amountInputFormatter(currencySymbol: "$", userSettings: userSettings)
        let text = try #require(formatter.string(from: NSNumber(value: price)))
        let separator = try #require(formatter.currencyDecimalSeparator)
        let decimals = try #require(text.components(separatedBy: separator).last).filter(\.isNumber)
        #expect(text.contains(separator))
        #expect(decimals.count == 2)
    }
}
