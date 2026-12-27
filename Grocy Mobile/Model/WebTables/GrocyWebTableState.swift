//
//  GrocyWebTableState.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation

/// A table of Grocy web whose layout the app's Mac tables share: its HTML ID, its columns before the userfields and the
/// defaults of its DataTables setup (`public/viewjs/<page>.js`). Columns are counted from 0, the actions column.
nonisolated struct GrocyWebTable: Sendable {
    /// The table's HTML ID, as in `datatables_state_<id>`.
    var id: String
    /// The table's columns before its userfields.
    var fixedColumnCount: Int
    /// The entities whose userfields (those shown in tables) follow the fixed columns.
    var userfieldEntities: [String]
    /// The entities whose userfields come before those of `userfieldEntities` in Grocy web's table, but that the app's
    /// table doesn't show. They still count for the columns' indexes.
    var webOnlyUserfieldEntities: [String] = []
    /// The columns DataTables hides as long as nothing is saved (`'visible': false`). Columns hidden only with
    /// `d-none` count as visible for DataTables.
    var hiddenColumns: Set<Int>
    /// The sort as long as nothing is saved.
    var defaultOrder: (column: Int, ascending: Bool)

    /// The user setting Grocy web saves the table's layout in.
    var settingKey: String {
        "datatables_state_\(id)"
    }

    func isVisibleByDefault(_ column: Int) -> Bool {
        !hiddenColumns.contains(column)
    }
}

extension GrocyWebTable {
    /// `views/stockoverview.blade.php`
    static let stockOverview = GrocyWebTable(
        id: "stock-overview-table",
        fixedColumnCount: 20,
        userfieldEntities: ["products"],
        hiddenColumns: [2, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19],
        defaultOrder: (5, true)
    )

    /// `views/stockentries.blade.php`: actions, product (ID and name), amount, due date, location, store, price, purchased
    /// date (shown and hidden), timestamp and note. The web page also shows the product's userfields, before the entries'; the
    /// app's page is always of one product, so it leaves out what's the same in every row.
    static let stockEntries = GrocyWebTable(
        id: "stockentries-table",
        fixedColumnCount: 12,
        userfieldEntities: ["stock"],
        webOnlyUserfieldEntities: ["products"],
        hiddenColumns: [10],
        defaultOrder: (2, true)
    )

    /// `views/shoppinglist.blade.php`: actions, product / note, amount, product group, status, last price (unit and
    /// total), default store and barcodes.
    static let shoppingList = GrocyWebTable(
        id: "shoppinglist-table",
        fixedColumnCount: 9,
        userfieldEntities: ["shopping_list", "products"],
        hiddenColumns: [3, 5, 6, 7, 8],
        defaultOrder: (1, true)
    )

    /// `views/choresoverview.blade.php`: actions, chore, next estimated tracking, last tracked, assigned to and two
    /// hidden columns (status, assigned user's ID).
    static let choresOverview = GrocyWebTable(
        id: "chores-overview-table",
        fixedColumnCount: 7,
        userfieldEntities: ["chores"],
        hiddenColumns: [],
        defaultOrder: (2, true)
    )

    /// `views/tasks.blade.php`: actions, task, due, category, assigned to and two hidden columns (status, category ID).
    static let tasks = GrocyWebTable(
        id: "tasks-table",
        fixedColumnCount: 7,
        userfieldEntities: ["tasks"],
        hiddenColumns: [],
        defaultOrder: (2, true)
    )

    /// `views/batteriesoverview.blade.php`: actions, battery, used in, last charged, next planned charge cycle and the
    /// hidden status.
    static let batteriesOverview = GrocyWebTable(
        id: "batteries-overview-table",
        fixedColumnCount: 6,
        userfieldEntities: ["batteries"],
        hiddenColumns: [],
        defaultOrder: (4, true)
    )

    /// `views/stockjournal.blade.php`: actions, product, amount, transaction time, transaction type, location, done by
    /// and note. Its userfields are those of the stock entries.
    static let stockJournal = GrocyWebTable(
        id: "stock-journal-table",
        fixedColumnCount: 8,
        userfieldEntities: ["stock"],
        hiddenColumns: [],
        defaultOrder: (3, false)
    )

    /// `views/stockjournalsummary.blade.php`: actions, product, transaction type, user and amount.
    static let stockJournalSummary = GrocyWebTable(
        id: "stock-journal-summary-table",
        fixedColumnCount: 5,
        userfieldEntities: [],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/choresjournal.blade.php`: actions, chore, tracked time, scheduled tracking time, time of tracking (hidden)
    /// and done by.
    static let choresJournal = GrocyWebTable(
        id: "chores-journal-table",
        fixedColumnCount: 6,
        userfieldEntities: ["chores_log"],
        hiddenColumns: [4],
        defaultOrder: (2, false)
    )

    /// `views/batteriesjournal.blade.php`: actions, battery and tracked time.
    static let batteriesJournal = GrocyWebTable(
        id: "batteries-journal-table",
        fixedColumnCount: 3,
        userfieldEntities: ["battery_charge_cycles"],
        hiddenColumns: [],
        defaultOrder: (2, false)
    )

    /// `views/locations.blade.php`: actions, name and description.
    static let locations = GrocyWebTable(
        id: "locations-table",
        fixedColumnCount: 3,
        userfieldEntities: ["locations"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/recipes.blade.php`: actions, name, desired servings (hidden), due score, requirements fulfilled and four
    /// hidden columns (sort, filter, ingredient names, grouping).
    static let recipes = GrocyWebTable(
        id: "recipes-table",
        fixedColumnCount: 9,
        userfieldEntities: ["recipes"],
        hiddenColumns: [2],
        defaultOrder: (1, true)
    )

    /// `views/equipment.blade.php`: actions and name.
    static let equipment = GrocyWebTable(
        id: "equipment-table",
        fixedColumnCount: 2,
        userfieldEntities: ["equipment"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/quantityunits.blade.php`: actions, name and description.
    static let quantityUnits = GrocyWebTable(
        id: "quantityunits-table",
        fixedColumnCount: 3,
        userfieldEntities: ["quantity_units"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/productgroups.blade.php`: actions, name, description and product count.
    static let productGroups = GrocyWebTable(
        id: "productgroups-table",
        fixedColumnCount: 4,
        userfieldEntities: ["product_groups"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/shoppinglocations.blade.php` (stores): actions, name and description.
    static let stores = GrocyWebTable(
        id: "shoppinglocations-table",
        fixedColumnCount: 3,
        userfieldEntities: ["shopping_locations"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/taskcategories.blade.php`: actions, name and description.
    static let taskCategories = GrocyWebTable(
        id: "taskcategories-table",
        fixedColumnCount: 3,
        userfieldEntities: ["task_categories"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/chores.blade.php`: actions, name, period type and description.
    static let chores = GrocyWebTable(
        id: "chores-table",
        fixedColumnCount: 4,
        userfieldEntities: ["chores"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/batteries.blade.php`: actions, name, description, used in and charge cycle interval.
    static let batteries = GrocyWebTable(
        id: "batteries-table",
        fixedColumnCount: 5,
        userfieldEntities: ["batteries"],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/products.blade.php`: actions, name, location, min. stock amount, default quantity unit purchase, quantity
    /// unit stock, product group, default store, Grocycode and picture.
    static let products = GrocyWebTable(
        id: "products-table",
        fixedColumnCount: 10,
        userfieldEntities: ["products"],
        hiddenColumns: [7, 8, 9],
        defaultOrder: (1, true)
    )

    /// `views/userfields.blade.php`: actions, entity, name, caption, type and sort number.
    static let userfields = GrocyWebTable(
        id: "userfields-table",
        fixedColumnCount: 6,
        userfieldEntities: [],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/userentities.blade.php`: actions, name and caption.
    static let userEntities = GrocyWebTable(
        id: "userentities-table",
        fixedColumnCount: 3,
        userfieldEntities: [],
        hiddenColumns: [],
        defaultOrder: (1, true)
    )

    /// `views/userobjects.blade.php`: actions and the user entity's userfields, one table per user entity.
    @MainActor
    static func userObjects(of userEntity: MDUserEntity) -> GrocyWebTable {
        GrocyWebTable(
            id: "userobjects-table-\(userEntity.id)",
            fixedColumnCount: 1,
            userfieldEntities: [userEntity.userfieldEntity],
            hiddenColumns: [],
            defaultOrder: (1, true)
        )
    }

    /// The index of the first userfield column the app shows, after the fixed columns and the userfields only Grocy web
    /// shows. `userfields` returns the userfields of an entity.
    @MainActor
    func firstUserfieldColumn(userfields: (String) -> MDUserFields) -> Int {
        webOnlyUserfieldEntities.reduce(fixedColumnCount) { $0 + Self.tableUserfields(userfields($1)).count }
    }

    /// The number of columns of Grocy web's table, with all its userfields.
    @MainActor
    func columnCount(userfields: (String) -> MDUserFields) -> Int {
        userfieldEntities.reduce(firstUserfieldColumn(userfields: userfields)) { $0 + Self.tableUserfields(userfields($1)).count }
    }

    /// The userfields Grocy web shows as columns of a table, in its order (`UserfieldsService::GetFields`: by sort
    /// number, fields without one first, then by name).
    @MainActor
    static func tableUserfields(_ userfields: MDUserFields) -> MDUserFields {
        userfields
            .filter(\.showAsColumnInTables)
            .sorted { lhs, rhs in
                if lhs.sortNumber != rhs.sortNumber {
                    return (lhs.sortNumber ?? .min) < (rhs.sortNumber ?? .min)
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }
}

/// Grocy web saves the layout of each table as a user setting, so it's the same on every device: the DataTables state
/// (DataTables 1.10 with ColReorder 1.5) as a JSON string. The app's tables read and write the parts they have too,
/// the visible columns and the sorted column, and keep everything else as it is.
///
/// The state's `columns` and `order` use the columns' original indexes (ColReorder converts them), so a column
/// reordered on the web keeps its index. The app's own column order, widths and app-only columns stay on the device.
nonisolated enum GrocyWebTableState {
    /// The saved visibility of each column, by its index.
    static func visibilities(in state: String?) -> [Int: Bool] {
        guard let columns = parse(state)?["columns"] as? [[String: Any]] else { return [:] }
        var visibilities: [Int: Bool] = [:]
        for (index, column) in columns.enumerated() {
            if let visible = column["visible"] as? Bool {
                visibilities[index] = visible
            }
        }
        return visibilities
    }

    /// The saved sorted column.
    static func sort(in state: String?) -> (column: Int, ascending: Bool)? {
        guard let order = parse(state)?["order"] as? [[Any]],
            let first = order.first, first.count >= 2,
            let index = first[0] as? Int,
            let direction = first[1] as? String
        else { return nil }
        return (index, direction != "desc")
    }

    /// The state with the app's visible columns and sort, everything else kept. Without a saved state, a new one like
    /// Grocy web's defaults with `columnCount` columns (the fixed ones and the userfields shown in tables); DataTables
    /// ignores a state whose number of columns differs from the table's. Nil if the saved state isn't valid JSON.
    static func updated(
        _ state: String?,
        table: GrocyWebTable,
        visibilities: [Int: Bool],
        sort: (column: Int, ascending: Bool)?,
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
                "order": [[table.defaultOrder.column, table.defaultOrder.ascending ? "asc" : "desc"]],
                "columns": (0..<columnCount).map { index in ["visible": table.isVisibleByDefault(index)] },
            ]
        }
        var columns = json["columns"] as? [[String: Any]] ?? []
        for (index, visible) in visibilities where index < columns.count {
            columns[index]["visible"] = visible
        }
        json["columns"] = columns
        if let sort {
            json["order"] = [[sort.column, sort.ascending ? "asc" : "desc"]]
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
