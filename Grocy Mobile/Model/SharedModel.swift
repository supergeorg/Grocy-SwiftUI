//
//  SharedModel.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 20.11.20.
//

import Foundation

enum DueType: Int, Codable {
    case bestBefore = 1
    case expires = 2
}

// MARK: - Widget stock summary

/// The counts shown by the stock widget.
///
/// The app writes them to the App Group's `UserDefaults` after each volatile stock sync, and the widget reads them from there.
/// The widget must not open the SwiftData store: a `ModelContainer` with a different schema migrates the shared store to that schema,
/// which drops the app's other tables.
nonisolated struct WidgetStockSummary: Codable, Equatable {
    static let appGroupID = "group.georgappdev.Grocy"
    static let defaultsKey = "widgetStockSummary"
    static let widgetKind = "Grocy_Widget"

    var dueSoon: Int
    var overdue: Int
    var expired: Int
    var belowMinStock: Int
    var updated: Date

    static func load() -> WidgetStockSummary? {
        guard let data = UserDefaults(suiteName: appGroupID)?.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(WidgetStockSummary.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroupID)?.set(data, forKey: Self.defaultsKey)
    }

    static func clear() {
        UserDefaults(suiteName: appGroupID)?.removeObject(forKey: defaultsKey)
    }
}

// MARK: - Widget shared store

/// Reads and writes the data the widgets show in the App Group's `UserDefaults`.
///
/// Like ``WidgetStockSummary``, the widgets never open the SwiftData store. The app writes small summaries after each sync.
nonisolated enum WidgetSharedStore {
    static let shoppingListKind = "Grocy_ShoppingListWidget"
    static let choresKind = "Grocy_ChoresWidget"
    static let tasksKind = "Grocy_TasksWidget"
    static let batteriesKind = "Grocy_BatteriesWidget"
    static let mealPlanKind = "Grocy_MealPlanWidget"
    static let calendarKind = "Grocy_CalendarWidget"
    /// The shopping list control (iOS), which shows how many items are left to buy.
    static let shoppingListControlKind = "georgappdev.Grocy.ShoppingListControl"

    static let shoppingListKey = "widgetShoppingListSummary"
    static let choresKey = "widgetChoresSummary"
    static let tasksKey = "widgetTasksSummary"
    static let batteriesKey = "widgetBatteriesSummary"
    static let mealPlanKey = "widgetMealPlanSummary"
    static let calendarKey = "widgetCalendarSummary"
    /// The app's language override (`@AppStorage("localizationKey")`), so the widgets use the same language as the app.
    static let localizationKey = "widgetLocalizationKey"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: WidgetStockSummary.appGroupID)
    }

    static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults?.set(data, forKey: key)
    }

    static func remove(forKey key: String) {
        defaults?.removeObject(forKey: key)
    }

    static var locale: Locale {
        if let identifier = defaults?.string(forKey: localizationKey) {
            return Locale(identifier: identifier)
        }
        return .current
    }

    static func saveLocalization(_ identifier: String) {
        defaults?.set(identifier, forKey: localizationKey)
    }

    // MARK: Pending actions

    /// The entries checked off in a widget that the app hasn't finished yet. They're kept in a file in the App Group
    /// container instead of `UserDefaults`, so the widget always reads what the intent wrote a moment before, whichever
    /// process wrote it.
    private static var pendingActionsURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetStockSummary.appGroupID)?
            .appendingPathComponent("WidgetPendingActions.json")
    }

    /// The checked off entries that haven't expired (`WidgetPendingAction.isExpired`).
    static func pendingActions(now: Date = Date()) -> [WidgetPendingAction] {
        guard let url = pendingActionsURL, let data = try? Data(contentsOf: url),
            let actions = try? JSONDecoder().decode([WidgetPendingAction].self, from: data)
        else { return [] }
        return actions.filter { !$0.isExpired(now: now) }
    }

    private static func savePendingActions(_ actions: [WidgetPendingAction]) {
        guard let url = pendingActionsURL, let data = try? JSONEncoder().encode(actions) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// The IDs of the entries of a widget kind that were checked off and aren't done yet.
    static func pendingIDs(forKind kind: String, now: Date = Date()) -> Set<Int> {
        Set(pendingActions(now: now).filter { $0.kind == kind }.map(\.id))
    }

    /// Marks an entry as checked off (`isPending`), or removes the mark. `isQueued` marks an action that the app still
    /// has to carry out, the next time it runs.
    static func setPending(_ isPending: Bool, id: Int, kind: String, isQueued: Bool = false, now: Date = Date()) {
        var actions = pendingActions(now: now).filter { !($0.kind == kind && $0.id == id) }
        if isPending {
            actions.append(WidgetPendingAction(kind: kind, id: id, date: now, isQueued: isQueued))
        }
        savePendingActions(actions)
    }

    /// Takes the queued actions, for the app to carry out. They stay checked off, now as running.
    static func takeQueuedActions(now: Date = Date()) -> [WidgetPendingAction] {
        let actions = pendingActions(now: now)
        let queued = actions.filter { $0.isQueued == true }
        guard !queued.isEmpty else { return [] }
        savePendingActions(actions.map { WidgetPendingAction(kind: $0.kind, id: $0.id, date: $0.isQueued == true ? now : $0.date) })
        return queued
    }

    static func removePendingActions() {
        savePendingActions([])
    }
}

/// An entry checked off in a widget (a shopping list item, chore, task or battery), shown as done right away while the app
/// carries out the action and syncs.
nonisolated struct WidgetPendingAction: Codable, Equatable {
    /// How long a running action stays checked off at most, so one the app never finished doesn't stay checked.
    static let lifetime: TimeInterval = 120
    /// How long a queued action waits for the app to run.
    static let queuedLifetime: TimeInterval = 24 * 60 * 60

    /// The widget kind, for example `WidgetSharedStore.shoppingListKind`.
    var kind: String
    var id: Int
    var date: Date
    /// Whether the action still waits for the app: the widget's intent ran while the app couldn't take it.
    var isQueued: Bool?

    func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(date) >= (isQueued == true ? Self.queuedLifetime : Self.lifetime)
    }
}

/// The shopping lists shown by the shopping list widget. Only items that aren't done are included.
nonisolated struct WidgetShoppingListSummary: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: Int
        var name: String
        var amount: String
    }

    struct List: Codable, Equatable, Identifiable {
        var id: Int
        var name: String
        var items: [Item]
    }

    var lists: [List]
    var updated: Date
}

/// The chores or tasks shown by the chores and tasks widgets.
///
/// The due dates are stored instead of precomputed states, so the widget can work out "overdue" and "due today" when it renders.
nonisolated struct WidgetDueSummary: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: Int
        var name: String
        var dueDate: Date?
        var assignedToMe: Bool
    }

    var items: [Item]
    var dueSoonDays: Int
    var updated: Date
}

/// The meal plan entries of today and the coming days, shown by the meal plan widget.
///
/// Entries are stored with their day, so the widget can move on to the next day at midnight without the app.
nonisolated struct WidgetMealPlanSummary: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        var id: Int
        /// The start of the entry's day.
        var day: Date
        /// The recipe's or product's name, or the note.
        var title: String
        /// The section's name (for example "Breakfast"), empty for entries without a section.
        var section: String
        /// The section's sort number, so the entries of a day are in the order of the meal plan.
        var sectionOrder: Int
        var isRecipe: Bool
        var done: Bool
    }

    var entries: [Entry]
    var updated: Date
    /// The meal plan's color chosen in Grocy (`calendar_color_meal_plan`, `#rrggbb`), or nil for the app's own.
    var colorHex: String? = nil

    /// The entries planned on the day of `date`, in the meal plan's order.
    func entries(on date: Date, calendar: Calendar = .current) -> [Entry] {
        entries
            .filter { calendar.isDate($0.day, inSameDayAs: date) }
            .sorted { ($0.sectionOrder, $0.id) < ($1.sectionOrder, $1.id) }
    }
}

/// The events of the calendar widget: the same as the app's calendar (products, tasks, chores, batteries and the meal plan),
/// from the overdue ones to two weeks ahead.
nonisolated struct WidgetCalendarSummary: Codable, Equatable {
    /// The raw values are `CalendarEventKind`'s.
    enum Kind: String, Codable {
        case product, task, chore, battery, mealPlan
    }

    struct Event: Codable, Equatable, Identifiable {
        var id: String
        var kind: Kind
        var title: String
        /// Who a chore is assigned to, or the meal plan section.
        var detail: String?
        var start: Date
        var isAllDay: Bool
        /// The color the user chose for the kind in Grocy (`#rrggbb`), or nil for the app's own.
        var colorHex: String?
    }

    var events: [Event]
    var updated: Date
    /// The first day of the week set in Grocy (1 is Sunday), for the month grid. `nil` for the locale's.
    var firstWeekday: Int? = nil
}

/// The deep links the widgets open. `GrocyDeepLink` parses them in the app.
nonisolated enum WidgetDeepLink {
    static func stock(filter: String) -> URL {
        url("grocy://stock/filter/\(filter)")
    }

    static func shoppingList(id: Int?) -> URL {
        if let id {
            return url("grocy://shoppinglist/list/\(id)")
        }
        return url("grocy://shoppinglist")
    }

    static func chores(filter: String) -> URL {
        url("grocy://chores/filter/\(filter)")
    }

    static func tasks(filter: String) -> URL {
        url("grocy://tasks/filter/\(filter)")
    }

    static let batteries = url("grocy://batteries")
    static let mealPlan = url("grocy://mealplan")
    static let calendar = url("grocy://calendar")
    /// Quick Scan, the barcode scanner (iOS).
    static let quickScan = url("grocy://quickscan")

    private static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(filePath: "/")
    }
}
