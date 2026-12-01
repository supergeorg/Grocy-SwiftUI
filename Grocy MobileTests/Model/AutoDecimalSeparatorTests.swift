//
//  AutoDecimalSeparatorTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 30.11.26.
//

import Testing

@testable import Grocy_Mobile

@Suite("Automatic decimal separator for prices")
struct AutoDecimalSeparatorTests {
    @Test(
        "Digits without a separator get one before the decimal places",
        arguments: [
            ("123", 2, 1.23),
            ("5", 2, 0.05),
            ("1999", 2, 19.99),
            ("€123", 2, 1.23),
            ("1234", 3, 1.234),
        ]
    )
    func addsSeparator(text: String, decimalPlaces: Int, expected: Double) throws {
        let value = try #require(AutoDecimalSeparator.value(of: text, decimalSeparator: ".", decimalPlaces: decimalPlaces))
        #expect(abs(value - expected) < 0.000_001)
    }

    @Test("A typed separator is kept", arguments: ["1.23", "€1.50", "0.5"])
    func keepsTypedSeparator(text: String) {
        #expect(AutoDecimalSeparator.value(of: text, decimalSeparator: ".", decimalPlaces: 2) == nil)
    }

    @Test("Uses the locale's separator")
    func localeSeparator() {
        #expect(AutoDecimalSeparator.value(of: "1,23 €", decimalSeparator: ",", decimalPlaces: 2) == nil)
        #expect(AutoDecimalSeparator.value(of: "123 €", decimalSeparator: ",", decimalPlaces: 2) == 1.23)
    }

    @Test("Without decimal places or digits, the text is read as usual")
    func noDecimalPlacesOrDigits() {
        #expect(AutoDecimalSeparator.value(of: "123", decimalSeparator: ".", decimalPlaces: 0) == nil)
        #expect(AutoDecimalSeparator.value(of: "", decimalSeparator: ".", decimalPlaces: 2) == nil)
        #expect(AutoDecimalSeparator.value(of: "€", decimalSeparator: ".", decimalPlaces: 2) == nil)
    }
}
