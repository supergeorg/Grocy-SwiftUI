//
//  AutoDecimalSeparatorFormatter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation

/// Grocy's user setting "Add decimal separator automatically for price inputs": a price typed without a decimal
/// separator gets one before its last digits, as many as the allowed decimal places. With 2 places, 123 is 1.23.
nonisolated enum AutoDecimalSeparator {
    /// The value of `text`, or nil when it already has a decimal separator (or no digits) and is read as usual.
    static func value(of text: String, decimalSeparator: String, decimalPlaces: Int) -> Double? {
        guard decimalPlaces > 0, !decimalSeparator.isEmpty, !text.contains(decimalSeparator) else { return nil }
        let digits = text.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, let whole = Double(digits) else { return nil }
        return whole / pow(10, Double(decimalPlaces))
    }
}

/// A number formatter for price fields that adds the decimal separator automatically (see `AutoDecimalSeparator`).
/// It always shows all decimal places, so a formatted price keeps its value when it's read again.
nonisolated final class AutoDecimalSeparatorFormatter: NumberFormatter, @unchecked Sendable {
    override func getObjectValue(
        _ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?,
        for string: String,
        errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) -> Bool {
        let separator = (numberStyle == .currency ? currencyDecimalSeparator : decimalSeparator) ?? "."
        if let value = AutoDecimalSeparator.value(of: string, decimalSeparator: separator, decimalPlaces: maximumFractionDigits) {
            unsafe obj?.pointee = NSNumber(value: value)
            return true
        }
        return unsafe super.getObjectValue(obj, for: string, errorDescription: error)
    }
}
