//
//  GrocyWebTableStateTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Table layouts shared with Grocy web")
struct GrocyWebTableStateTests {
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
        let visibilities = GrocyWebTableState.visibilities(in: webState)
        #expect(visibilities[2] == true)
        #expect(visibilities[4] == true)
        #expect(visibilities[13] == false)
        #expect(visibilities[15] == false)
        #expect(visibilities[20] == true)
        let sort = GrocyWebTableState.sort(in: webState)
        #expect(sort?.column == 3)
        #expect(sort?.ascending == false)
    }

    @Test("Nothing saved")
    func readsNothing() {
        #expect(GrocyWebTableState.visibilities(in: nil).isEmpty)
        #expect(GrocyWebTableState.sort(in: nil) == nil)
        #expect(GrocyWebTableState.sort(in: #"{"time":1,"order":[],"columns":[]}"#) == nil)
    }

    @Test("Writes the app's columns and sort, keeps everything else")
    func writes() throws {
        let updated = GrocyWebTableState.updated(
            webState,
            table: .stockOverview,
            visibilities: [4: false, 13: true],
            sort: (5, true),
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
        #expect(GrocyWebTableState.sort(in: updated)?.column == 5)
    }

    @Test("A sort by an app-only column keeps the web's sort")
    func keepsSort() {
        let updated = GrocyWebTableState.updated(webState, table: .stockOverview, visibilities: [:], sort: nil, columnCount: 21)
        #expect(GrocyWebTableState.sort(in: updated)?.column == 3)
        #expect(GrocyWebTableState.isEquivalent(updated, webState))
    }

    @Test("Without a saved layout, a new one like Grocy web's defaults")
    func createsState() throws {
        let updated = GrocyWebTableState.updated(nil, table: .stockOverview, visibilities: [2: true], sort: nil, columnCount: 22)
        let state = try json(updated)
        let columns = try #require(state["columns"] as? [[String: Any]])
        #expect(columns.count == 22)
        let visible = columns.indices.filter { columns[$0]["visible"] as? Bool == true }
        // Actions, product, product group (set here), amount, next due date and the two userfields.
        #expect(visible == [0, 1, 2, 3, 5, 20, 21])
        #expect(GrocyWebTableState.sort(in: updated)?.column == 5)
        #expect(state["time"] as? Int != nil)
    }

    @Test("Saving again only when something changed")
    func equivalence() {
        let later = GrocyWebTableState.updated(webState, table: .stockOverview, visibilities: [4: true], sort: (3, false), columnCount: 21)
        #expect(GrocyWebTableState.isEquivalent(later, webState))
        let changed = GrocyWebTableState.updated(webState, table: .stockOverview, visibilities: [4: false], sort: (3, false), columnCount: 21)
        #expect(!GrocyWebTableState.isEquivalent(changed, webState))
        #expect(GrocyWebTableState.updated("not json", table: .stockOverview, visibilities: [:], sort: nil, columnCount: 21) == nil)
    }

    /// Grocy web's stock entries show the products' userfields before the entries'; the app only shows the entries'.
    @Test("Userfields only Grocy web shows still count for the columns' indexes")
    @MainActor
    func webOnlyUserfields() {
        let userfields = [
            MDUserField(id: 1, name: "brand", entity: "products", caption: "Brand", type: "text-single-line", showAsColumnInTables: true),
            MDUserField(id: 2, name: "hidden", entity: "products", caption: "Hidden", type: "text-single-line", showAsColumnInTables: false),
            MDUserField(id: 3, name: "batch", entity: "stock", caption: "Batch", type: "text-single-line", showAsColumnInTables: true),
        ]
        let ofEntity = { (entity: String) in userfields.filter { $0.entity == entity } }
        #expect(GrocyWebTable.stockEntries.firstUserfieldColumn(userfields: ofEntity) == 13)
        #expect(GrocyWebTable.stockEntries.columnCount(userfields: ofEntity) == 14)
        #expect(GrocyWebTable.stockOverview.firstUserfieldColumn(userfields: ofEntity) == 20)
        #expect(GrocyWebTable.stockOverview.columnCount(userfields: ofEntity) == 21)
    }
}
