//
//  StockTableWebStateTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Stock table layout shared with Grocy web")
struct StockTableWebStateTests {
    /// A state as Grocy web saves it (DataTables 1.10 with ColReorder): 20 columns and one userfield, the product group
    /// and the value shown, sorted by amount, descending, the product group dragged before the product.
    private let webState = """
        {"time":1764370000000,"start":0,"length":10,"order":[[3,"desc"]],\
        "search":{"search":"","smart":true,"regex":false,"caseInsensitive":true},\
        "columns":[\
        {"visible":true,"search":{"search":""}},{"visible":true,"search":{"search":""}},\
        {"visible":true,"search":{"search":""}},{"visible":true,"search":{"search":""}},\
        {"visible":true,"search":{"search":""}},{"visible":true,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":false,"search":{"search":""}},{"visible":false,"search":{"search":""}},\
        {"visible":true,"search":{"search":""}}],\
        "ColReorder":[0,2,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20]}
        """

    private func json(_ state: String?) throws -> [String: Any] {
        let data = try #require(state?.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("Reads the visible columns and the sort")
    func reads() {
        let visibilities = StockTableWebState.visibilities(in: webState)
        #expect(visibilities[.productGroup] == true)
        #expect(visibilities[.value] == true)
        #expect(visibilities[.minStockAmount] == false)
        #expect(visibilities[.parentProduct] == false)
        let sort = StockTableWebState.sort(in: webState)
        #expect(sort?.column == .amount)
        #expect(sort?.ascending == false)
    }

    @Test("Nothing saved, or a column Grocy web's table doesn't have")
    func readsNothing() {
        #expect(StockTableWebState.visibilities(in: nil).isEmpty)
        #expect(StockTableWebState.sort(in: nil) == nil)
        // Sorted by the hidden status column (7), which the app's table can't match.
        #expect(StockTableWebState.sort(in: #"{"time":1,"order":[[7,"asc"]],"columns":[]}"#) == nil)
    }

    @Test("Writes the app's columns and sort, keeps everything else")
    func writes() throws {
        let updated = StockTableWebState.updated(
            webState,
            visibilities: [.value: false, .minStockAmount: true],
            sort: (.nextDueDate, true),
            columnCount: 21,
            now: Date(timeIntervalSince1970: 1_764_400_000)
        )
        let state = try json(updated)
        let columns = try #require(state["columns"] as? [[String: Any]])
        #expect(columns.count == 21)
        #expect(columns[4]["visible"] as? Bool == false)
        #expect(columns[13]["visible"] as? Bool == true)
        // Untouched: the product group, the userfield and the columns' search.
        #expect(columns[2]["visible"] as? Bool == true)
        #expect(columns[20]["visible"] as? Bool == true)
        #expect(columns[2]["search"] != nil)
        #expect(state["ColReorder"] as? [Int] == [0, 2, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20])
        #expect(state["length"] as? Int == 10)
        #expect(state["time"] as? Int == 1_764_400_000_000)
        let order = try #require(state["order"] as? [[Any]])
        #expect(order.first?.first as? Int == 5)
        #expect(order.first?.last as? String == "asc")
        #expect(StockTableWebState.sort(in: updated)?.column == .nextDueDate)
    }

    @Test("A sort by an app-only column keeps the web's sort")
    func keepsSort() {
        let updated = StockTableWebState.updated(webState, visibilities: [:], sort: nil, columnCount: 21)
        #expect(StockTableWebState.sort(in: updated)?.column == .amount)
        #expect(StockTableWebState.isEquivalent(updated, webState))
    }

    @Test("Without a saved layout, a new one like Grocy web's defaults")
    func createsState() throws {
        let updated = StockTableWebState.updated(nil, visibilities: [.productGroup: true], sort: nil, columnCount: 22)
        let state = try json(updated)
        let columns = try #require(state["columns"] as? [[String: Any]])
        #expect(columns.count == 22)
        let visible = columns.indices.filter { columns[$0]["visible"] as? Bool == true }
        // Actions, product, product group (set here), amount and next due date.
        #expect(visible == [0, 1, 2, 3, 5])
        #expect(StockTableWebState.sort(in: updated)?.column == .nextDueDate)
        #expect(state["time"] as? Int != nil)
    }

    @Test("Saving again only when something changed")
    func equivalence() {
        let later = StockTableWebState.updated(webState, visibilities: [.value: true], sort: (.amount, false), columnCount: 21)
        #expect(StockTableWebState.isEquivalent(later, webState))
        let changed = StockTableWebState.updated(webState, visibilities: [.value: false], sort: (.amount, false), columnCount: 21)
        #expect(!StockTableWebState.isEquivalent(changed, webState))
        #expect(StockTableWebState.updated("not json", visibilities: [:], sort: nil, columnCount: 21) == nil)
    }
}
