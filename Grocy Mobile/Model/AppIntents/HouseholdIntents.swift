//
//  HouseholdIntents.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.12.26.
//

import AppIntents
import Foundation
import SwiftData

// The type names, parameter names and the meaning of the returned values are part of the people's saved shortcuts.
// Don't rename them; add new parameters as optionals.

/// How many names Siri reads out of a longer list. The returned value always has all of them.
private let spokenListLimit = 8

/// "Milk, eggs and bread", or "Milk, eggs and 5 more" for a longer list.
private func spokenList(_ names: [String]) -> String {
    guard names.count > spokenListLimit else {
        return names.formatted(.list(type: .and))
    }
    let shown = Array(names.prefix(spokenListLimit - 1))
    let more = String(localized: "\(names.count - shown.count) more")
    return (shown + [more]).formatted(.list(type: .and))
}

/// For example "tomorrow" or "in 3 days".
private func relativeDay(_ date: Date) -> String {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: date)).day ?? 0
    let formatter = RelativeDateTimeFormatter()
    formatter.dateTimeStyle = .named
    return formatter.localizedString(from: DateComponents(day: days))
}

// MARK: - Track Chore

/// Tracks a chore as done now. Returns the chore, with when it's due next.
struct TrackChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Track Chore"
    static let description = IntentDescription(
        "Tracks the next execution of a chore as done now.",
        categoryName: "Chores",
        searchKeywords: ["chore", "done", "track", "household"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Chore")
    var chore: ChoreEntity

    @Parameter(title: "Skipped", description: "Whether the chore was skipped instead of done.", default: false)
    var skipped: Bool

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Track \(\.$chore)") {
            \.$skipped
        }
    }

    init() {}

    init(chore: ChoreEntity, skipped: Bool = false) {
        self.chore = chore
        self.skipped = skipped
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ChoreEntity> & ProvidesDialog {
        let nextDue = try await grocyVM.trackChoreForIntent(choreID: chore.id, skipped: skipped)
        let name = chore.name
        let dialog: IntentDialog
        switch (skipped, nextDue) {
        case (false, let nextDue?):
            dialog = IntentDialog("Tracked \(name). It's due again \(relativeDay(nextDue)).")
        case (false, nil):
            dialog = IntentDialog("Tracked \(name).")
        case (true, let nextDue?):
            dialog = IntentDialog("Skipped \(name). It's due again \(relativeDay(nextDue)).")
        case (true, nil):
            dialog = IntentDialog("Skipped \(name).")
        }
        return .result(value: ChoreEntity(id: chore.id, name: name, nextDue: nextDue), dialog: dialog)
    }
}

// MARK: - Complete Task

struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let description = IntentDescription(
        "Marks a Grocy task as done.",
        categoryName: "Tasks",
        searchKeywords: ["task", "done", "complete", "to-do"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Task")
    var task: TaskEntity

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Complete \(\.$task)")
    }

    init() {}

    init(task: TaskEntity) {
        self.task = task
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await grocyVM.completeTaskForIntent(taskID: task.id)
        return .result(dialog: IntentDialog("Completed \(task.name)."))
    }
}

// MARK: - Track Battery Charge

/// Tracks a charge cycle of a battery now. Returns the battery, with when it's due next.
struct TrackBatteryChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Track Battery Charge"
    static let description = IntentDescription(
        "Tracks a charge cycle of a battery now.",
        categoryName: "Batteries",
        searchKeywords: ["battery", "charge", "charged", "track"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Battery")
    var battery: BatteryEntity

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Track a charge cycle of \(\.$battery)")
    }

    init() {}

    init(battery: BatteryEntity) {
        self.battery = battery
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<BatteryEntity> & ProvidesDialog {
        let nextCharge = try await grocyVM.chargeBatteryForIntent(batteryID: battery.id)
        let dialog: IntentDialog =
            if let nextCharge {
                IntentDialog("Tracked a charge cycle of \(battery.name). It's due again \(relativeDay(nextCharge)).")
            } else {
                IntentDialog("Tracked a charge cycle of \(battery.name).")
            }
        let updated = BatteryEntity(id: battery.id, name: battery.name, usedIn: battery.usedIn, nextCharge: nextCharge)
        return .result(value: updated, dialog: dialog)
    }
}

// MARK: - Due chores and tasks

/// Answers "Which chores are due?": the chores that are overdue or due today. Returns their names.
struct GetDueChoresIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Due Chores"
    static let description = IntentDescription(
        "Tells which chores are overdue or due today.",
        categoryName: "Chores",
        searchKeywords: ["chores", "due", "today", "overdue", "household"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Only assigned to me", default: false)
    var onlyAssignedToMe: Bool

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get due chores") {
            \.$onlyAssignedToMe
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[ChoreEntity]> & ProvidesDialog {
        try await grocyVM.ensureLoggedInForIntent()
        await grocyVM.requestData(additionalObjects: [.chores, .current_user])
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let currentUserID = grocyVM.currentUser?.id
        let chores = try grocyVM.modelContext.fetch(FetchDescriptor<Chore>())
            .filter { chore in
                guard let due = chore.nextEstimatedExecutionTime, due < endOfToday else { return false }
                return !onlyAssignedToMe || (currentUserID != nil && chore.nextExecutionAssignedToUserID == currentUserID)
            }
            .sorted { ($0.nextEstimatedExecutionTime ?? .distantFuture) < ($1.nextEstimatedExecutionTime ?? .distantFuture) }
        let dialog: IntentDialog =
            chores.isEmpty
            ? IntentDialog("No chores are due today.")
            : IntentDialog("\(chores.count) chores are due: \(spokenList(chores.map(\.choreName))).")
        return .result(value: chores.map { ChoreEntity($0) }, dialog: dialog)
    }
}

/// Answers "Which tasks are due?": the open tasks that are overdue or due today. Returns them.
struct GetDueTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Due Tasks"
    static let description = IntentDescription(
        "Tells which open tasks are overdue or due today.",
        categoryName: "Tasks",
        searchKeywords: ["tasks", "due", "today", "overdue", "to-do"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Only assigned to me", default: false)
    var onlyAssignedToMe: Bool

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get due tasks") {
            \.$onlyAssignedToMe
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[TaskEntity]> & ProvidesDialog {
        try await grocyVM.ensureLoggedInForIntent()
        await grocyVM.requestData(objects: [.tasks], additionalObjects: [.current_user])
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let currentUserID = grocyVM.currentUser?.id
        let tasks = try grocyVM.modelContext.fetch(FetchDescriptor<GrocyTask>(predicate: #Predicate { $0.done == false }))
            .filter { task in
                guard let due = task.dueDate, due < endOfToday else { return false }
                return !onlyAssignedToMe || (currentUserID != nil && task.assignedToUserID == currentUserID)
            }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        let dialog: IntentDialog =
            tasks.isEmpty
            ? IntentDialog("No tasks are due today.")
            : IntentDialog("\(tasks.count) tasks are due: \(spokenList(tasks.map(\.name))).")
        return .result(value: tasks.map { TaskEntity($0) }, dialog: dialog)
    }
}

// MARK: - Shopping list

/// Answers "What's on my shopping list?". Returns the names of the items still to buy.
struct GetShoppingListItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Shopping List"
    static let description = IntentDescription(
        "Tells what's still to buy on a Grocy shopping list.",
        categoryName: "Shopping list",
        searchKeywords: ["shopping", "list", "buy", "groceries", "what"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Shopping list", description: "The list to read. Leave it empty for the default shopping list.")
    var shoppingList: ShoppingListEntity?

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get the items of \(\.$shoppingList)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        try await grocyVM.ensureLoggedInForIntent()
        // Each sync of these writes the shopping list widget's summary, which has the items' names and amounts.
        await grocyVM.requestData(objects: [.shopping_list, .shopping_lists, .products, .quantity_units])
        let listID = shoppingList?.id ?? ShoppingListEntity.defaultListID
        let summary = WidgetSharedStore.load(WidgetShoppingListSummary.self, forKey: WidgetSharedStore.shoppingListKey)
        guard let list = summary?.lists.first(where: { $0.id == listID }) else {
            throw GrocyIntentError.shoppingListNotFound
        }
        let names = list.items.map(\.name)
        let dialog: IntentDialog =
            names.isEmpty
            ? IntentDialog("Nothing left to buy on \(list.name).")
            : IntentDialog("\(names.count) items on \(list.name): \(spokenList(names)).")
        return .result(value: names, dialog: dialog)
    }
}

// MARK: - Meal plan

/// Answers "What's on the meal plan today?". Returns the names of the day's entries.
struct GetMealPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Meal Plan"
    static let description = IntentDescription(
        "Tells what's planned on the meal plan for a day.",
        categoryName: "Meal plan",
        searchKeywords: ["meal plan", "dinner", "lunch", "cook", "today", "eat"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Day", description: "Leave it empty for today.")
    var day: Date?

    @Dependency private var grocyVM: GrocyViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get the meal plan of \(\.$day)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        try await grocyVM.ensureLoggedInForIntent()
        await grocyVM.requestData(objects: [.meal_plan, .meal_plan_sections, .recipes, .products])
        let date = day ?? .now
        let entries = grocyVM.mealPlanWidgetEntries(from: date, days: 1)
        let names = entries.map { entry in
            entry.section.isEmpty ? entry.title : String(localized: "\(entry.section): \(entry.title)")
        }
        let isToday = Calendar.current.isDateInToday(date)
        let dayName = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let dialog: IntentDialog
        switch (names.isEmpty, isToday) {
        case (true, true): dialog = IntentDialog("Nothing is planned for today.")
        case (true, false): dialog = IntentDialog("Nothing is planned for \(dayName).")
        case (false, true): dialog = IntentDialog("Today's meal plan: \(spokenList(names)).")
        case (false, false): dialog = IntentDialog("The meal plan for \(dayName): \(spokenList(names)).")
        }
        return .result(value: entries.map(\.title), dialog: dialog)
    }
}
