//
//  AmountFormatter.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 30.11.20.
//

import Foundation

extension Double {
    var formattedAmount: String {
        CachedFormatter.decimalFormatter().string(from: NSNumber(value: self)) ?? "Format Error"
    }

    /// An energy value (kcal or kJ) in whole numbers, like Grocy web and the meal plan: sums of ingredients come with
    /// many decimals ("293.825 kcal").
    var formattedEnergy: String {
        let locale = Locale.current
        let formatter: NumberFormatter = CachedFormatter.cached("energy.\(locale.identifier)") {
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = 0
            return formatter
        }
        return formatter.string(from: NSNumber(value: self)) ?? "Format Error"
    }
}
