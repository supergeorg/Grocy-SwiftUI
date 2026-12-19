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
