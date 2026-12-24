//
//  DueItem.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.26.
//

import SwiftUI

/// How urgent a due item is, and the agenda's section. Each item is in exactly one group (unlike the overview filters,
/// where "due soon" includes "due today").
enum DueUrgency: Int, CaseIterable, Identifiable, Comparable {
    /// Products past their expiration date (not only best before).
    case expired
    case overdue, dueToday, dueSoon

    var id: Self { self }

    static func < (lhs: DueUrgency, rhs: DueUrgency) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .expired: "Expired"
        case .overdue: "Overdue"
        case .dueToday: "Due today"
        case .dueSoon: "Due soon"
        }
    }

    var icon: String {
        switch self {
        case .expired: MySymbols.expired
        case .overdue: MySymbols.overdue
        case .dueToday: MySymbols.today
        case .dueSoon: MySymbols.soon
        }
    }

    var color: Color {
        switch self {
        case .expired, .overdue: Color(.GrocyColors.grocyRed)
        case .dueToday: Color(.GrocyColors.grocyBlue)
        case .dueSoon: Color(.GrocyColors.grocyYellow)
        }
    }

    var backgroundColor: Color {
        switch self {
        case .expired, .overdue: Color(.GrocyColors.grocyRedBackground)
        case .dueToday: Color(.GrocyColors.grocyBlueBackground)
        case .dueSoon: Color(.GrocyColors.grocyYellowBackground)
        }
    }

    /// Counted in the calendar tab's badge. "Due soon" doesn't need attention today.
    var needsAttention: Bool {
        switch self {
        case .expired, .overdue, .dueToday: true
        case .dueSoon: false
        }
    }

    /// The sections the user collapsed, as comma-separated raw values. All are expanded by default.
    static let collapsedStorageKey = "dueCollapsedSections"

    static func collapsed(from value: String) -> Set<DueUrgency> {
        Set(value.split(separator: ",").compactMap { Int($0).flatMap(DueUrgency.init(rawValue:)) })
    }

    static func encode(collapsed: Set<DueUrgency>) -> String {
        DueUrgency.allCases.filter { collapsed.contains($0) }.map { String($0.rawValue) }.joined(separator: ",")
    }

    /// Day-based, as in the chores and tasks overviews: overdue before today, due soon within `dueSoonDays`.
    static func forDay(of date: Date?, dueSoonDays: Int) -> DueUrgency? {
        guard let days = daysDifference(for: date) else { return nil }
        if days < 0 { return .overdue }
        if days == 0 { return .dueToday }
        return days <= dueSoonDays ? .dueSoon : nil
    }
}

/// What a due item is: an expiring product, a task, a chore, a battery or a meal plan entry. In the order of the
/// calendar's colors (`CalendarEventKind`), whose colors they use.
enum DueKind: String, CaseIterable, Identifiable {
    case product, task, chore, battery, mealPlan

    var id: Self { self }

    /// The kinds the user hid from the calendar's next up agenda, as comma-separated raw values. All kinds are shown by default.
    static let hiddenKindsStorageKey = "dueHiddenKinds"

    static func hiddenKinds(from value: String) -> Set<DueKind> {
        Set(value.split(separator: ",").compactMap { DueKind(rawValue: String($0)) })
    }

    static func encode(hiddenKinds: Set<DueKind>) -> String {
        DueKind.allCases.filter { hiddenKinds.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    var title: LocalizedStringKey { calendarKind.title }

    /// The name of one item's kind, shown in the row.
    var singularTitle: LocalizedStringKey {
        switch self {
        case .product: "Product"
        case .task: "Task"
        case .chore: "Chore"
        case .battery: "Battery"
        case .mealPlan: "Meal plan"
        }
    }

    var icon: String { calendarKind.icon }

    /// The app's own color of the kind, when Grocy has none, each tied to its meaning: products red for food that
    /// spoils, tasks yellow like a sticky note, chores turquoise for water and cleaning, batteries green for charge,
    /// and the meal plan blue.
    var color: Color {
        switch self {
        case .product: Color(.GrocyColors.grocyRed)
        case .task: Color(.GrocyColors.grocyYellow)
        case .chore: Color(.GrocyColors.grocyTurquoise)
        case .battery: Color(.GrocyColors.grocyGreen)
        case .mealPlan: Color(.GrocyColors.grocyBlue)
        }
    }

    /// The calendar's kind of event, whose color (configured in Grocy, shared with the web app) the kind uses.
    var calendarKind: CalendarEventKind {
        switch self {
        case .product: .product
        case .task: .task
        case .chore: .chore
        case .battery: .battery
        case .mealPlan: .mealPlan
        }
    }

    /// The kind's color: the calendar color configured in Grocy, else its own.
    func color(in userSettings: GrocyUserSettings?) -> Color {
        calendarKind.color(in: userSettings)
    }

    /// The complete list of this kind.
    var place: PhonePlace {
        switch self {
        case .product: .stock
        case .task: .tasks
        case .chore: .chores
        case .battery: .batteries
        case .mealPlan: .mealPlan
        }
    }
}

/// One entry of the calendar's next up agenda: a product to use up, a task to complete, a chore to do, a battery to
/// charge or a planned meal.
struct DueItem: Identifiable {
    enum Source {
        case product(StockElement)
        case task(GrocyTask)
        case chore(Chore)
        case battery(Battery)
        /// `title` is the recipe's or product's name or the note, `recipe` the planned recipe, `section` the section's name.
        case mealPlan(MealPlanEntry, title: String, recipe: Recipe?, section: String?)
    }

    var source: Source
    var date: Date?
    var urgency: DueUrgency

    var kind: DueKind {
        switch source {
        case .product: .product
        case .task: .task
        case .chore: .chore
        case .battery: .battery
        case .mealPlan: .mealPlan
        }
    }

    /// Products use the stock element's own ID, which changes with every stock sync (the old elements are deleted).
    /// A row keyed only by the product would be kept, and SwiftUI would compare the deleted element with the new one,
    /// which crashes ("backing data was detached").
    var id: String {
        switch source {
        case .product(let element): "product-\(element.id)"
        case .task(let task): "task-\(task.id)"
        case .chore(let chore): "chore-\(chore.id)"
        case .battery(let battery): "battery-\(battery.id)"
        case .mealPlan(let entry, _, _, _): "mealplan-\(entry.id)"
        }
    }

    var name: String {
        switch source {
        case .product(let element): element.product?.name ?? ""
        case .task(let task): task.name
        case .chore(let chore): chore.choreName
        case .battery(let battery): battery.batteryName
        case .mealPlan(_, let title, _, _): title
        }
    }

    /// How many days ahead the meal plan is next up (Grocy has no "due soon" setting for it): the coming week.
    static let mealPlanDays = 6

    /// Everything due within each kind's "due soon" days (from the user settings), most urgent and earliest first,
    /// and the meals planned for today and the coming week that aren't done yet. Done tasks, kinds the server
    /// disabled and kinds the user hid are left out.
    ///
    /// Products follow the stock overview (Grocy's volatile stock), so both show the same products.
    ///
    /// `sorted: false` leaves the items in no particular order, for counting: sorting compares the names of SwiftData
    /// objects, and the calendar tab's badge counted on every update of the tab bar.
    static func items(
        stock: [StockElement],
        volatileStock: VolatileStock?,
        mdProducts: [MDProduct],
        chores: [Chore],
        tasks: [GrocyTask],
        batteries: [Battery],
        mealPlan: [MealPlanEntry] = [],
        mealPlanSections: [MDMealPlanSection] = [],
        recipes: [Recipe] = [],
        userSettings: GrocyUserSettings?,
        systemConfig: SystemConfig?,
        hiddenKinds: Set<DueKind> = [],
        now: Date = .now,
        sorted: Bool = true
    ) -> [DueItem] {
        var items: [DueItem] = []
        // Without due date tracking (FEATURE_FLAG_STOCK_BEST_BEFORE_DATE_TRACKING), no product is due.
        if systemConfig?.featureFlagStock != false, systemConfig?.featureFlagStockBestBeforeDateTracking != false, !hiddenKinds.contains(.product),
            let volatileStock
        {
            let stockByProductID = Dictionary(stock.map { ($0.productID, $0) }, uniquingKeysWith: { first, _ in first })
            let expiredIDs = Set(volatileStock.expiredProducts.map(\.productID))
            let overdueIDs = Set(volatileStock.overdueProducts.map(\.productID))
            let dueIDs = Set(volatileStock.dueProducts.map(\.productID))
            let dueSoonDays = userSettings?.stockDueSoonDays ?? 5
            for productID in expiredIDs.union(overdueIDs).union(dueIDs) {
                guard let element = stockByProductID[productID] else { continue }
                let urgency: DueUrgency
                if expiredIDs.contains(productID) {
                    urgency = .expired
                } else if overdueIDs.contains(productID) {
                    urgency = .overdue
                } else {
                    urgency = DueUrgency.forDay(of: element.bestBeforeDate, dueSoonDays: dueSoonDays) == .dueToday ? .dueToday : .dueSoon
                }
                items.append(DueItem(source: .product(element), date: element.bestBeforeDate, urgency: urgency))
            }
        }
        if systemConfig?.featureFlagTasks != false, !hiddenKinds.contains(.task) {
            let dueSoonDays = userSettings?.tasksDueSoonDays ?? 5
            for task in tasks where !task.done {
                guard let date = task.dueDate, let urgency = DueUrgency.forDay(of: date, dueSoonDays: dueSoonDays) else { continue }
                items.append(DueItem(source: .task(task), date: date, urgency: urgency))
            }
        }
        if systemConfig?.featureFlagChores != false, !hiddenKinds.contains(.chore) {
            let dueSoonDays = userSettings?.choresDueSoonDays ?? 5
            for chore in chores {
                guard let date = chore.nextEstimatedExecutionTime, let urgency = DueUrgency.forDay(of: date, dueSoonDays: dueSoonDays) else { continue }
                items.append(DueItem(source: .chore(chore), date: date, urgency: urgency))
            }
        }
        if systemConfig?.featureFlagBatteries != false, !hiddenKinds.contains(.battery) {
            let dueSoonDays = userSettings?.batteriesDueSoonDays ?? 5
            for battery in batteries {
                // Batteries follow Grocy's own rules (time-based overdue), as in the batteries overview.
                guard let date = battery.nextEstimatedChargeTime, let status = BatteryStatus.status(of: battery, dueSoonDays: dueSoonDays, now: now) else {
                    continue
                }
                let urgency: DueUrgency
                switch status {
                case .overdue: urgency = .overdue
                case .dueToday: urgency = .dueToday
                case .dueSoon: urgency = .dueSoon
                case .all: continue
                }
                items.append(DueItem(source: .battery(battery), date: date, urgency: urgency))
            }
        }
        if DueKind.mealPlan.place.isEnabled(in: systemConfig), !hiddenKinds.contains(.mealPlan) {
            let sectionsByID = Dictionary(mealPlanSections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let recipesByID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // Past meals aren't overdue: the meal plan only looks ahead.
            for entry in mealPlan where !entry.done {
                guard let days = daysDifference(for: entry.day), (0...mealPlanDays).contains(days) else { continue }
                let recipe = entry.type == .recipe ? entry.recipeID.flatMap { recipesByID[$0] } : nil
                let title: String
                switch entry.type {
                case .recipe: title = recipe?.name ?? ""
                case .product: title = entry.productID.flatMap { productsByID[$0]?.name } ?? ""
                case .note: title = entry.note
                }
                let section = sectionsByID[entry.sectionID]
                let date = section.flatMap { CalendarEvent.timeOfDay(of: $0.timeInfo, on: entry.day) } ?? entry.day
                let sectionName = section.map(\.name).flatMap { $0.isEmpty ? nil : $0 }
                items.append(
                    DueItem(
                        source: .mealPlan(entry, title: title, recipe: recipe, section: sectionName),
                        date: date,
                        urgency: days == 0 ? .dueToday : .dueSoon
                    )
                )
            }
        }
        guard sorted else { return items }
        // The names are read once per item, not in every comparison: they're attributes of SwiftData objects, a product's
        // even of the element's product, and a large household has thousands of due products.
        return items.map { (urgency: $0.urgency, date: $0.date ?? .distantFuture, name: $0.name, item: $0) }
            .sorted { ($0.urgency, $0.date, $0.name) < ($1.urgency, $1.date, $1.name) }
            .map { $0.item }
    }
}
