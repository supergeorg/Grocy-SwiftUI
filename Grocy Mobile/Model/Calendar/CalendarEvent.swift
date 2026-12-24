//
//  CalendarEvent.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// What a calendar event is about, as in the Grocy web calendar: a product's due date, a task, a chore, a battery's
/// next charge cycle or a meal plan entry. Each has its own color (the user settings `calendar_color_…`).
enum CalendarEventKind: String, CaseIterable, Identifiable {
    case product, task, chore, battery, mealPlan

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .product: "Products"
        case .task: "Tasks"
        case .chore: "Chores"
        case .battery: "Batteries"
        case .mealPlan: "Meal plan"
        }
    }

    var icon: String {
        switch self {
        case .product: MySymbols.product
        case .task: MySymbols.tasks
        case .chore: MySymbols.chores
        case .battery: MySymbols.batteries
        case .mealPlan: MySymbols.mealPlan
        }
    }

    /// The user setting that holds the kind's color (`#rrggbb`).
    var colorSettingKey: String {
        switch self {
        case .product: "calendar_color_products"
        case .task: "calendar_color_tasks"
        case .chore: "calendar_color_chores"
        case .battery: "calendar_color_batteries"
        case .mealPlan: "calendar_color_meal_plan"
        }
    }

    /// The color the user chose in Grocy, if any.
    func colorSetting(in userSettings: GrocyUserSettings?) -> String? {
        switch self {
        case .product: userSettings?.calendarColorProducts
        case .task: userSettings?.calendarColorTasks
        case .chore: userSettings?.calendarColorChores
        case .battery: userSettings?.calendarColorBatteries
        case .mealPlan: userSettings?.calendarColorMealPlan
        }
    }

    /// The app's own color of the kind, when Grocy has none: the same as the due agenda's.
    var defaultColor: Color {
        switch self {
        case .product: DueKind.product.color
        case .task: DueKind.task.color
        case .chore: DueKind.chore.color
        case .battery: DueKind.battery.color
        case .mealPlan: DueKind.mealPlan.color
        }
    }

    func color(in userSettings: GrocyUserSettings?) -> Color {
        colorSetting(in: userSettings).flatMap(Color.init(grocyHex:)) ?? defaultColor
    }

    /// Whether the server's feature flags show this kind in the calendar, as the Grocy web calendar decides.
    func isEnabled(in config: SystemConfig?) -> Bool {
        guard let config else { return true }
        switch self {
        case .product: return config.featureFlagStock && config.featureFlagStockBestBeforeDateTracking
        case .task: return config.featureFlagTasks
        case .chore: return config.featureFlagChores
        case .battery: return config.featureFlagBatteries
        case .mealPlan: return config.featureFlagRecipes && config.featureFlagRecipesMealplan
        }
    }
}

/// One event of the calendar. The same events as Grocy's web calendar (and its iCal feed): every product in stock on
/// its due date, every open task on its due date, every chore and battery on its next estimated time, and every meal
/// plan entry on its day (at its section's time, if the section has one).
struct CalendarEvent: Identifiable {
    enum Source {
        case product(productID: Int)
        case task(GrocyTask)
        case chore(choreID: Int)
        case battery(batteryID: Int)
        /// `recipe` is the planned recipe of a recipe entry.
        case mealPlan(MealPlanEntry, recipe: Recipe?)
    }

    var id: String
    var kind: CalendarEventKind
    var title: String
    /// Who a chore is assigned to, or the meal plan section.
    var detail: String?
    var start: Date
    /// Events without a time of day: shown above the hours, on their day.
    var isAllDay: Bool
    var source: Source

    /// The events of the given data, sorted by time (all-day events first on each day), then by kind and title.
    static func events(
        stock: [StockElement],
        tasks: [GrocyTask],
        chores: [Chore],
        batteries: [Battery],
        mealPlan: [MealPlanEntry],
        mealPlanSections: [MDMealPlanSection],
        recipes: [Recipe],
        mdProducts: [MDProduct],
        users: [GrocyUser],
        systemConfig: SystemConfig?,
        showsChoreAssignments: Bool = true,
        calendar: Calendar = .current
    ) -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        if CalendarEventKind.product.isEnabled(in: systemConfig) {
            for element in stock where element.amount > 0 {
                guard let date = element.bestBeforeDate else { continue }
                events.append(
                    CalendarEvent(
                        id: "product-\(element.productID)",
                        kind: .product,
                        title: element.product?.name ?? "",
                        start: calendar.startOfDay(for: date),
                        isAllDay: true,
                        source: .product(productID: element.productID)
                    )
                )
            }
        }
        if CalendarEventKind.task.isEnabled(in: systemConfig) {
            for task in tasks where !task.done {
                guard let date = task.dueDate else { continue }
                events.append(
                    CalendarEvent(
                        id: "task-\(task.id)",
                        kind: .task,
                        title: task.name,
                        start: calendar.startOfDay(for: date),
                        isAllDay: true,
                        source: .task(task)
                    )
                )
            }
        }
        if CalendarEventKind.chore.isEnabled(in: systemConfig) {
            let usersByID = Dictionary(users.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for chore in chores {
                guard let date = chore.nextEstimatedExecutionTime else { continue }
                let assignee = showsChoreAssignments ? chore.nextExecutionAssignedToUserID.flatMap { usersByID[$0]?.displayName } : nil
                events.append(
                    CalendarEvent(
                        id: "chore-\(chore.choreID)",
                        kind: .chore,
                        title: chore.choreName,
                        detail: assignee,
                        start: chore.trackDateOnly ? calendar.startOfDay(for: date) : date,
                        isAllDay: chore.trackDateOnly,
                        source: .chore(choreID: chore.choreID)
                    )
                )
            }
        }
        if CalendarEventKind.battery.isEnabled(in: systemConfig) {
            for battery in batteries {
                guard let date = battery.nextEstimatedChargeTime else { continue }
                events.append(
                    CalendarEvent(
                        id: "battery-\(battery.batteryID)",
                        kind: .battery,
                        title: battery.batteryName,
                        start: date,
                        isAllDay: false,
                        source: .battery(batteryID: battery.batteryID)
                    )
                )
            }
        }
        if CalendarEventKind.mealPlan.isEnabled(in: systemConfig) {
            let sectionsByID = Dictionary(mealPlanSections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let recipesByID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in mealPlan {
                let recipe = entry.type == .recipe ? entry.recipeID.flatMap { recipesByID[$0] } : nil
                let title: String
                switch entry.type {
                case .recipe: title = recipe?.name ?? ""
                case .product: title = entry.productID.flatMap { productsByID[$0]?.name } ?? ""
                case .note: title = entry.note
                }
                let section = sectionsByID[entry.sectionID]
                let day = calendar.startOfDay(for: entry.day)
                let time = section.flatMap { timeOfDay(of: $0.timeInfo, on: day, calendar: calendar) }
                events.append(
                    CalendarEvent(
                        id: "mealplan-\(entry.id)",
                        kind: .mealPlan,
                        title: title,
                        detail: section.map(\.name).flatMap { $0.isEmpty ? nil : $0 },
                        start: time ?? day,
                        isAllDay: time == nil,
                        source: .mealPlan(entry, recipe: recipe)
                    )
                )
            }
        }
        return events.sorted {
            ($0.start, $0.isAllDay ? 0 : 1, $0.kind.sortIndex, $0.title) < ($1.start, $1.isAllDay ? 0 : 1, $1.kind.sortIndex, $1.title)
        }
    }

    /// A meal plan section's time (`HH:mm`) on the given day, or nil for none.
    static func timeOfDay(of timeInfo: String, on day: Date, calendar: Calendar = .current) -> Date? {
        let parts = timeInfo.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}

extension CalendarEventKind {
    /// The order of the kinds within the same time, as Grocy lists them.
    var sortIndex: Int {
        // Not searched in `allCases`: sorting the events reads it in every comparison.
        switch self {
        case .product: 0
        case .task: 1
        case .chore: 2
        case .battery: 3
        case .mealPlan: 4
        }
    }
}

extension [CalendarEvent] {
    /// The events by day (the start of their day), for the month grid and the timelines.
    func byDay(calendar: Calendar) -> [Date: [CalendarEvent]] {
        Dictionary(grouping: self, by: { calendar.startOfDay(for: $0.start) })
    }
}
