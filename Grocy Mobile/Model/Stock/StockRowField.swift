//
//  StockRowField.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 02.12.26.
//

import SwiftUI

/// A fact the stock overview's list rows can show besides the name, the status and the amount, which are always shown.
/// The user turns each on or off in the stock settings (`StockRowFieldsSettingsView`); all are on by default.
enum StockRowField: String, CaseIterable, Identifiable {
    case picture
    case dueDate
    case productGroup
    case parentProduct
    case defaultLocation
    case defaultStore
    case minStockAmount
    case lastPurchased
    case value
    case lastPrice
    case averagePrice
    case energy
    case productDescription
    case userfields

    var id: Self { self }

    /// The fields the user turned off, as comma-separated raw values.
    static let hiddenFieldsStorageKey = "stockRowHiddenFields"

    static func hiddenFields(from value: String) -> Set<StockRowField> {
        Set(value.split(separator: ",").compactMap { StockRowField(rawValue: String($0)) })
    }

    static func encode(hiddenFields: Set<StockRowField>) -> String {
        allCases.filter { hiddenFields.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    var title: LocalizedStringKey {
        switch self {
        case .picture: "Product picture"
        case .dueDate: "Next due date"
        case .productGroup: "Product group"
        case .parentProduct: "Parent product"
        case .defaultLocation: "Default location"
        case .defaultStore: "Default store"
        case .minStockAmount: "Min. stock amount"
        case .lastPurchased: "Last purchased"
        case .value: "Value"
        case .lastPrice: "Last price"
        case .averagePrice: "Average price"
        case .energy: "Energy"
        case .productDescription: "Product description"
        case .userfields: "Userfields"
        }
    }

    var icon: String {
        switch self {
        case .picture: MySymbols.picture
        case .dueDate: MySymbols.date
        case .productGroup: MySymbols.productGroup
        case .parentProduct: MySymbols.parentProduct
        case .defaultLocation: MySymbols.location
        case .defaultStore: MySymbols.store
        case .minStockAmount: MySymbols.belowMinStock
        case .lastPurchased: MySymbols.purchase
        case .value, .lastPrice, .averagePrice: MySymbols.price
        case .energy: MySymbols.energy
        case .productDescription: MySymbols.description
        case .userfields: MySymbols.userfields
        }
    }

    /// Whether the server's features allow the field: without them, the row never shows it, so there's no switch.
    func isAvailable(with features: GrocyFeatures) -> Bool {
        switch self {
        case .dueDate: features.dueDateTracking
        case .defaultLocation: features.locationTracking
        case .defaultStore, .value, .lastPrice, .averagePrice: features.stockPriceTracking
        default: true
        }
    }
}
