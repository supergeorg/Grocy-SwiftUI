//
//  StockEntriesTableItemTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 27.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Stock entries table")
@MainActor
struct StockEntriesTableItemTests {
    private func entry(dueInDays days: Int) -> StockEntry {
        StockEntry(id: 1, productID: 1, bestBeforeDate: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date())
    }

    @Test("Due status by day and due type")
    func dueStatus() {
        #expect(entry(dueInDays: -1).dueStatus(dueType: .bestBefore, dueSoonDays: 5) == .overdue)
        #expect(entry(dueInDays: -1).dueStatus(dueType: .expires, dueSoonDays: 5) == .expired)
        #expect(entry(dueInDays: 0).dueStatus(dueType: .expires, dueSoonDays: 5) == .expiringSoon)
        #expect(entry(dueInDays: 5).dueStatus(dueType: .bestBefore, dueSoonDays: nil) == .expiringSoon)
        #expect(entry(dueInDays: 30).dueStatus(dueType: .bestBefore, dueSoonDays: 5) == nil)
    }

    @Test("The price is per price quantity unit, and missing values stay empty")
    func values() {
        let quantityUnit = MDQuantityUnit(id: 1, name: "Pack", namePlural: "Packs")
        func item(price: Double?, timestamp: Date) -> StockEntriesTableItem {
            StockEntriesTableItem(
                entry: StockEntry(id: 7, productID: 1, amount: 2, price: price, rowCreatedTimestamp: timestamp),
                status: nil,
                quantityUnit: quantityUnit,
                priceQuantityUnit: quantityUnit,
                priceFactor: 6,
                location: nil,
                store: nil
            )
        }
        let priced = item(price: 0.5, timestamp: Date(timeIntervalSince1970: 0))
        #expect(priced.id == 7)
        #expect(priced.price == 3)
        #expect(priced.quantityUnit == "Packs")
        #expect(priced.timestamp != nil)
        let empty = item(price: 0, timestamp: .distantPast)
        #expect(empty.price == nil)
        #expect(empty.timestamp == nil)
        #expect(empty.locationName.isEmpty)
    }
}
