//
//  ProductStatus.swift
//  grocy-ios
//
//  Created by Georg Meissner on 12.11.20.
//

import Foundation
import SwiftUI

enum ProductStatus: LocalizedStringKey {
    case all = "All"
    case expiringSoon = "Due soon"
    case overdue = "Overdue"
    case expired = "Expired"
    case belowMinStock = "Below min. stock amount"

    var caseName: String {
        switch self {
        case .all:
            return "all"
        case .expiringSoon:
            return "expiringSoon"
        case .overdue:
            return "overdue"
        case .expired:
            return "expired"
        case .belowMinStock:
            return "belowMinStock"
        }
    }

    func getDescription(amount: Int, dueSoonDays: Int? = 5) -> LocalizedStringKey {
        switch self {
        case .all:
            return "No description"
        case .expiringSoon:
            return "\(Text("\(amount) products are due")) \(Text("within the next \(dueSoonDays ?? 5) days"))"
        case .overdue:
            return "\(amount) products are overdue"
        case .expired:
            return "\(amount) products are expired"
        case .belowMinStock:
            return "\(amount) products are below defined min. stock amount"
        }
    }

    func getIconName() -> String {
        switch self {
        case .expiringSoon:
            return MySymbols.expiringSoon
        case .overdue:
            return MySymbols.overdue
        case .expired:
            return MySymbols.expired
        case .belowMinStock:
            return MySymbols.belowMinStock
        default:
            return "tag.fill"
        }
    }

    /// Creates a ProductStatus from its case name
    static func fromCaseName(_ name: String) -> ProductStatus? {
        switch name {
        case "all":
            return .all
        case "expiringSoon":
            return .expiringSoon
        case "overdue":
            return .overdue
        case "expired":
            return .expired
        case "belowMinStock":
            return .belowMinStock
        default:
            return nil
        }
    }
}

extension Optional where Wrapped == ProductStatus {
    /// Orders the status column of the Mac's tables: the most urgent first.
    var tableRank: Int {
        switch self {
        case .expired: 0
        case .overdue: 1
        case .expiringSoon: 2
        case .belowMinStock: 3
        default: 4
        }
    }
}
