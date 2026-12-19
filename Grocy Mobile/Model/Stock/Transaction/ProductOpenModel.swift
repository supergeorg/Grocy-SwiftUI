//
//  ProductOpenModel.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 27.10.20.
//

// amount    number
// The amount to mark as opened

// stock_entry_id    string
// A specific stock entry id to open, if used, the amount has to be 1

// allow_subproduct_substitution    boolean
// True when any in-stock sub product should be used when the given product is a parent product and currently not in-stock

// location_id    integer (Grocy 4.8.0)
// If supplied, only stock at the given location is opened. Older versions ignore it and open stock of any location.

import Foundation

struct ProductOpen: Codable {
    let amount: Double
    let stockEntryID: String?
    let allowSubproductSubstitution: Bool?
    let locationID: Int?

    enum CodingKeys: String, CodingKey {
        case amount
        case stockEntryID = "stock_entry_id"
        case allowSubproductSubstitution = "allow_subproduct_substitution"
        case locationID = "location_id"
    }

    init(
        amount: Double,
        stockEntryID: String? = nil,
        allowSubproductSubstitution: Bool? = nil,
        locationID: Int? = nil
    ) {
        self.amount = amount
        self.stockEntryID = stockEntryID
        self.allowSubproductSubstitution = allowSubproductSubstitution
        self.locationID = locationID
    }
}

/// Grocy before 4.8.0 ignores `location_id` when opening and opens the next stock entry of any location.
/// To open only stock at the chosen location there, the app opens that location's entries one by one with `stock_entry_id`,
/// in Grocy's own order: first due first, then first in first out.
enum OpenAtLocationPlan {
    /// A stock entry that could be opened. The amount is in the stock unit of the product being opened,
    /// also for an entry of a child product.
    struct Candidate: Equatable {
        let stockEntryID: String
        let amount: Double
        let bestBeforeDate: Date
        let purchasedDate: Date?
        let isOpen: Bool
    }

    /// One open request: this amount, in the stock unit of the product being opened, of this stock entry.
    struct Step: Equatable {
        let stockEntryID: String
        let amount: Double
    }

    /// The requests that open `amount` from `candidates`, all at one location. Empty when there's nothing to open;
    /// they open less than `amount` when the location doesn't have enough unopened stock.
    static func steps(opening amount: Double, from candidates: [Candidate]) -> [Step] {
        let unopened = candidates.filter { !$0.isOpen && $0.amount > 0 }
            .sorted { lhs, rhs in
                if lhs.bestBeforeDate != rhs.bestBeforeDate {
                    return lhs.bestBeforeDate < rhs.bestBeforeDate
                }
                return (lhs.purchasedDate ?? .distantFuture) < (rhs.purchasedDate ?? .distantFuture)
            }
        var remaining = amount
        var steps: [Step] = []
        for candidate in unopened where remaining > 0 {
            let opened = min(remaining, candidate.amount)
            steps.append(Step(stockEntryID: candidate.stockEntryID, amount: opened))
            remaining -= opened
        }
        return steps
    }

    /// The unopened amount the candidates hold.
    static func unopenedAmount(of candidates: [Candidate]) -> Double {
        candidates.filter { !$0.isOpen }.reduce(0) { $0 + $1.amount }
    }
}
