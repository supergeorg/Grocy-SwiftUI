//
//  ProductPurchaseSummaries.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation

/// A product's last purchase, from Grocy's view `products_last_purchased`, which Grocy web's stock overview shows
/// (last purchased, last price). Only kept in memory: the view's `id` is the same dummy for every row.
nonisolated struct ProductLastPurchased: Codable, Equatable, Sendable {
    var productID: Int
    var purchasedDate: Date?
    /// The price per stock quantity unit.
    var price: Double?

    enum CodingKeys: String, CodingKey {
        case productID = "product_id"
        case purchasedDate = "purchased_date"
        case price
    }

    init(productID: Int, purchasedDate: Date? = nil, price: Double? = nil) {
        self.productID = productID
        self.purchasedDate = purchasedDate
        self.price = price
    }

    init(from decoder: Decoder) throws {
        do {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            productID = try container.decodeFlexibleInt(forKey: .productID)
            purchasedDate = getDateFromString(try? container.decodeIfPresent(String.self, forKey: .purchasedDate))
            price = try container.decodeFlexibleDoubleIfPresent(forKey: .price)
        } catch {
            throw APIError.decodingError(error: error)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(productID, forKey: .productID)
        try container.encodeIfPresent(purchasedDate, forKey: .purchasedDate)
        try container.encodeIfPresent(price, forKey: .price)
    }
}

typealias ProductsLastPurchased = [ProductLastPurchased]

/// A product's average purchase price per stock quantity unit, from Grocy's view `products_average_price`. Only kept
/// in memory, like `ProductLastPurchased`.
nonisolated struct ProductAveragePrice: Codable, Equatable, Sendable {
    var productID: Int
    var price: Double?

    enum CodingKeys: String, CodingKey {
        case productID = "product_id"
        case price
    }

    init(productID: Int, price: Double? = nil) {
        self.productID = productID
        self.price = price
    }

    init(from decoder: Decoder) throws {
        do {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            productID = try container.decodeFlexibleInt(forKey: .productID)
            price = try container.decodeFlexibleDoubleIfPresent(forKey: .price)
        } catch {
            throw APIError.decodingError(error: error)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(productID, forKey: .productID)
        try container.encodeIfPresent(price, forKey: .price)
    }
}

typealias ProductsAveragePrice = [ProductAveragePrice]
