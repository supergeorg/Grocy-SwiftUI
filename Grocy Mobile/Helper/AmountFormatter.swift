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
}
