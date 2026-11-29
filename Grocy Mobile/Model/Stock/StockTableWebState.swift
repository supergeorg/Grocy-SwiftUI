//
//  StockTableWebState.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation

/// A column of Grocy web's stock overview table that the app's stock table also has, by its index in the web table
/// (`views/stockoverview.blade.php`: 0 is the actions column, the userfields follow the last fixed column).
nonisolated enum StockTableWebColumn: Int, CaseIterable, Sendable {
    case product = 1
    case productGroup = 2
    case amount = 3
    case value = 4
    case nextDueDate = 5
    case caloriesPerStockQU = 9
    case calories = 10
    case minStockAmount = 13
    case parentProduct = 15
    case defaultLocation = 16

    /// The ID of the app's table column.
    var customizationID: String {
        switch self {
        case .product: "product"
        case .productGroup: "productGroup"
        case .amount: "amount"
        case .value: "value"
        case .nextDueDate: "dueDate"
        case .caloriesPerStockQU: "caloriesPerStockQU"
        case .calories: "calories"
        case .minStockAmount: "minStockAmount"
        case .parentProduct: "parentProduct"
        case .defaultLocation: "defaultLocation"
        }
    }

    /// Shown in Grocy web as long as nothing is saved: its stock overview hides all other columns at first.
    var isVisibleByDefault: Bool {
        switch self {
        case .product, .amount, .nextDueDate: true
        default: false
        }
    }
}

/// Grocy web saves the layout of each table as a user setting, so it's the same on every device: the DataTables state
/// (DataTables 1.10 with ColReorder 1.5) as a JSON string. The app's stock table reads and writes the parts it has too,
/// the visible columns and the sorted column, and keeps everything else as it is.
///
/// The state's `columns` and `order` use the columns' original indexes (ColReorder converts them), so a column
/// reordered on the web keeps its index. The app's own column order, widths and app-only columns stay on the device.
nonisolated enum StockTableWebState {
    /// `datatables_state_` and the table's HTML ID.
    static let settingKey = "datatables_state_stock-overview-table"
    /// The web table's columns before its userfields: actions, product, …, default store.
    static let fixedColumnCount = 20

    /// The saved visibility of the columns the app has, by column.
    static func visibilities(in state: String?) -> [StockTableWebColumn: Bool] {
        guard let columns = parse(state)?["columns"] as? [[String: Any]] else { return [:] }
        var visibilities: [StockTableWebColumn: Bool] = [:]
        for column in StockTableWebColumn.allCases where column.rawValue < columns.count {
            if let visible = columns[column.rawValue]["visible"] as? Bool {
                visibilities[column] = visible
            }
        }
        return visibilities
    }

    /// The saved sorted column, if the app has it.
    static func sort(in state: String?) -> (column: StockTableWebColumn, ascending: Bool)? {
        guard let order = parse(state)?["order"] as? [[Any]],
            let first = order.first, first.count >= 2,
            let index = first[0] as? Int,
            let direction = first[1] as? String,
            let column = StockTableWebColumn(rawValue: index)
        else { return nil }
        return (column, direction != "desc")
    }

    /// The state with the app's visible columns and sort, everything else kept. Without a saved state, a new one with
    /// `columnCount` columns (`fixedColumnCount` and the product userfields shown in tables); DataTables ignores a
    /// state whose number of columns differs from the table's. Nil if the saved state isn't valid JSON.
    static func updated(
        _ state: String?,
        visibilities: [StockTableWebColumn: Bool],
        sort: (column: StockTableWebColumn, ascending: Bool)?,
        columnCount: Int,
        now: Date = Date()
    ) -> String? {
        var json: [String: Any]
        if let state, !state.isEmpty {
            guard let parsed = parse(state) else { return nil }
            json = parsed
        } else {
            json = [
                "start": 0,
                "order": [[StockTableWebColumn.nextDueDate.rawValue, "asc"]],
                "columns": (0..<columnCount).map { index in
                    ["visible": index == 0 || StockTableWebColumn(rawValue: index)?.isVisibleByDefault == true]
                },
            ]
        }
        var columns = json["columns"] as? [[String: Any]] ?? []
        for (column, visible) in visibilities where column.rawValue < columns.count {
            columns[column.rawValue]["visible"] = visible
        }
        json["columns"] = columns
        if let sort {
            json["order"] = [[sort.column.rawValue, sort.ascending ? "asc" : "desc"]]
        }
        json["time"] = Int((now.timeIntervalSince1970 * 1000).rounded())
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether two states are the same apart from the time they were saved, so an unchanged layout isn't saved again.
    static func isEquivalent(_ a: String?, _ b: String?) -> Bool {
        guard var stateA = parse(a), var stateB = parse(b) else { return a == b }
        stateA["time"] = nil
        stateB["time"] = nil
        return NSDictionary(dictionary: stateA).isEqual(to: stateB)
    }

    private static func parse(_ state: String?) -> [String: Any]? {
        guard let data = state?.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
