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

    @Test("Groups are ascending, entries without a value last, in their order within a group")
    func groups() {
        let entries = [
            StockEntry(id: 1, locationID: 2),
            StockEntry(id: 2, locationID: nil),
            StockEntry(id: 3, locationID: 1),
            StockEntry(id: 4, locationID: 2),
        ]
        let names = [1: "Fridge", 2: "Pantry"]
        let byLocation = StockEntriesGroup.groups(of: entries) { .init(name: $0.locationID.flatMap { names[$0] }) }
        #expect(byLocation.map(\.id) == [.name("Fridge"), .name("Pantry"), .ungrouped])
        #expect(byLocation.map { $0.entries.map(\.id) } == [[3], [1, 4], [2]])

        let day = Calendar.current.startOfDay(for: Date())
        let dated = [
            StockEntry(id: 1, bestBeforeDate: .neverOverdue),
            StockEntry(id: 2, bestBeforeDate: day.addingTimeInterval(3600)),
            StockEntry(id: 3, bestBeforeDate: day),
        ]
        let byDueDate = StockEntriesGroup.groups(of: dated) { .init(day: $0.bestBeforeDate) }
        #expect(byDueDate.map(\.id) == [.date(day), .date(.neverOverdue)])
        #expect(byDueDate.first?.entries.map(\.id) == [2, 3])
    }

    @Test("Groupings are saved and restored, unknown ones aren't")
    func groupingRawValues() {
        for grouping in [StockEntriesGrouping.none, .dueDate, .location, .store, .purchasedDate, .userfield("batch")] {
            #expect(StockEntriesGrouping(rawValue: grouping.rawValue) == grouping)
        }
        #expect(StockEntriesGrouping(rawValue: "product") == nil)
    }

    @Test("Sorted in both directions, equal values in their order and missing ones last")
    func sorting() {
        let day = Calendar.current.startOfDay(for: Date())
        let entries = [
            StockEntry(id: 1, amount: 2, bestBeforeDate: day, price: nil, locationID: 1),
            StockEntry(id: 2, amount: 10, bestBeforeDate: .neverOverdue, purchasedDate: day, price: 3, locationID: 2),
            StockEntry(id: 3, amount: 2, bestBeforeDate: day, purchasedDate: day.addingTimeInterval(-86400), price: 1.5, locationID: nil),
            StockEntry(id: 4, amount: 1, bestBeforeDate: day, price: 0, locationID: 1),
        ]
        func ids(_ category: StockEntriesSortCategory, _ order: SortOrder) -> [Int] {
            entries.sorted(by: category, order: order, locationNames: [1: "Shelf 10", 2: "Shelf 2"], storeNames: [:]).map(\.id)
        }
        #expect(ids(.dueDate, .forward) == [1, 3, 4, 2])
        #expect(ids(.dueDate, .reverse) == [2, 1, 3, 4])
        #expect(ids(.amount, .forward) == [4, 1, 3, 2])
        #expect(ids(.amount, .reverse) == [2, 1, 3, 4])
        #expect(ids(.purchasedDate, .forward) == [3, 2, 1, 4])
        #expect(ids(.price, .forward) == [3, 2, 1, 4])
        #expect(ids(.price, .reverse) == [2, 3, 1, 4])
        #expect(ids(.location, .forward) == [2, 1, 4, 3])
        #expect(ids(.store, .reverse) == [1, 2, 3, 4])
    }
}
