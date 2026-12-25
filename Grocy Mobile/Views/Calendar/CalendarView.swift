//
//  CalendarView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.26.
//

import SwiftData
import SwiftUI

#if os(iOS)
    import UIKit
#else
    import AppKit
#endif

/// A calendar item's own page, pushed from the calendar.
enum DueDestination: Hashable {
    /// A product's stock entries.
    case product(productID: Int)
    case chore(choreID: Int)
    case task(GrocyTask)
    case battery(batteryID: Int)
    /// A planned recipe.
    case recipe(Recipe)
    /// The meal plan, at the day of a planned product or note.
    case mealPlan(day: Date)
}

/// Why the calendar couldn't be added to the system's calendar.
private enum CalendarSyncProblem {
    /// Grocy didn't give the link.
    case error(String)
    /// Nothing opened the subscription link.
    case noCalendarApp
}

/// What the next up rows look up, built once for the list: searching all quantity units for every product took almost
/// half of the calendar's time with a large household. A class, like `StockRowLookups`, so comparing it is cheap.
final class CalendarRowLookups {
    let quantityUnitsByID: [Int: MDQuantityUnit]
    let colors: [DueKind: Color]

    init(quantityUnits: MDQuantityUnits, colors: [DueKind: Color]) {
        quantityUnitsByID = Dictionary(quantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.colors = colors
    }

    /// The unit the product's stock is counted in.
    func quantityUnit(for product: MDProduct?) -> MDQuantityUnit? {
        product.flatMap { quantityUnitsByID[$0.quIDStock] }
    }
}

/// The calendar, as in the Grocy web app: its month, week and day views, and "Next up" in place of the web calendar's
/// list. Grocy's calendar events are the products' due dates, the tasks, chores and batteries, and the meal plan
/// (`CalendarEvent`); "Previous" and "Next" move by the shown period. The calendar can be subscribed to in the system's
/// Calendar app (Grocy's iCal feed), and its colors are configured like in the web app.
///
/// "Next up" is the agenda of everything that is expired, overdue, due today or due soon, and the meals planned for the
/// coming week, in one list. Swiping does the item (consume or open the product, complete the task, track the chore,
/// charge the battery, mark the meal as done). Each kind can be hidden (`DueKindToggles`), and each
/// section collapsed; all are shown by default.
///
/// The complete lists (chores, tasks, batteries, equipment) open from the settings button (`AccountView`).
struct CalendarView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    @Query(filter: #Predicate<StockElement> { $0.amountAggregated > 0 }) private var stock: Stock
    @Query private var volatileStockList: [VolatileStock]
    @Query private var mdProducts: MDProducts
    @Query private var mdQuantityUnits: MDQuantityUnits
    @Query private var chores: Chores
    @Query(filter: #Predicate<GrocyTask> { !$0.done }) private var openTasks: GrocyTasks
    @Query private var batteries: Batteries
    @Query private var grocyUsers: GrocyUsers
    @Query private var mdChores: MDChores
    @Query private var mealPlan: MealPlanEntries
    @Query private var mealPlanSections: MDMealPlanSections
    @Query private var recipes: Recipes
    @Query private var fulfillments: RecipeFulfilments
    @Query(sort: \ShoppingListDescription.id) private var shoppingLists: ShoppingListDescriptions
    @Query private var mdBatteries: MDBatteries
    @Query private var userSettingsList: GrocyUserSettingsList
    @Query private var systemConfigList: [SystemConfig]

    @AppStorage(DueKind.hiddenKindsStorageKey) private var hiddenKindsValue: String = ""
    @AppStorage(DueUrgency.collapsedStorageKey) private var collapsedValue: String = ""
    @AppStorage(CalendarMode.storageKey) private var mode: CalendarMode = .nextUp
    @AppStorage("localizationKey") private var localizationKey: String = "en"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.grocyFeatures) private var features

    @State private var filteredKind: DueKind? = nil
    @State private var doneCount: Int = 0
    @State private var errorMessage: String? = nil
    @State private var choreInteractionRouter = ChoreInteractionNavigationRouter()
    @State private var batteryInteractionRouter = BatteryInteractionNavigationRouter()
    @State private var stockInteractionRouter = StockInteractionNavigationRouter()
    @State private var itemActions = CalendarItemActions()

    /// A day of the shown month, week or day; switching between them keeps it. In the month, the selected day.
    @State private var shownDate: Date = Date()
    /// Where the next period comes in from, so titles and days slide the way the person moved.
    @State private var moveEdge: Edge = .trailing
    @State private var showColors: Bool = false
    /// The page of the event opened in the month, week or day.
    @State private var eventOpener = CalendarEventOpener()
    /// Grocy's iCal feed, loaded once it's needed.
    @State private var feedURL: URL? = nil
    @State private var syncProblem: CalendarSyncProblem? = nil
    @State private var deviceCalendar = DeviceCalendarStore.shared
    @State private var showRemoveCopy: Bool = false

    private var systemConfig: SystemConfig? { systemConfigList.first }

    /// The meal plan is next up and in the calendar views, when the server has it.
    private var showsMealPlan: Bool {
        CalendarEventKind.mealPlan.isEnabled(in: systemConfig)
    }

    private var dataToUpdate: [ObjectEntities] {
        [.products, .quantity_units, .chores, .tasks, .task_categories, .batteries]
            + (showsMealPlan ? [.meal_plan, .meal_plan_sections, .recipes, .shopping_lists] : [])
    }
    private var additionalDataToUpdate: [AdditionalEntities] {
        [.stock, .volatileStock, .chores, .batteries, .user_settings, .current_user, .users] + (showsMealPlan ? [.recipeFulfillments] : [])
    }
    private var hiddenKinds: Set<DueKind> { DueKind.hiddenKinds(from: hiddenKindsValue) }

    /// What the meal plan entries' actions need, as in the meal plan.
    private var mealPlanLookup: MealPlanLookup {
        MealPlanLookup(
            recipes: recipes,
            fulfillments: fulfillments,
            products: mdProducts,
            quantityUnits: mdQuantityUnits,
            stock: stock,
            sections: mealPlanSections,
            systemConfig: systemConfig
        )
    }

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    private var allItems: [DueItem] {
        DueItem.items(
            stock: stock,
            volatileStock: volatileStockList.first,
            mdProducts: mdProducts,
            chores: chores,
            tasks: openTasks,
            batteries: batteries,
            mealPlan: showsMealPlan ? mealPlan : [],
            mealPlanSections: mealPlanSections,
            recipes: recipes,
            userSettings: userSettingsList.first,
            systemConfig: systemConfig,
            hiddenKinds: hiddenKinds
        )
    }

    /// The kinds shown: enabled on the server and not hidden by the user.
    private var kinds: [DueKind] {
        DueKind.allCases.filter { $0.place.isEnabled(in: systemConfig) && !hiddenKinds.contains($0) }
    }

    private var collapsed: Set<DueUrgency> { DueUrgency.collapsed(from: collapsedValue) }

    private func toggleCollapsed(_ urgency: DueUrgency) {
        var newCollapsed = collapsed
        if newCollapsed.contains(urgency) { newCollapsed.remove(urgency) } else { newCollapsed.insert(urgency) }
        withAnimation(reduceMotion ? nil : .default) {
            collapsedValue = DueUrgency.encode(collapsed: newCollapsed)
        }
    }

    // MARK: - Calendar

    private var modes: [CalendarMode] { CalendarMode.available(in: systemConfig) }

    /// The stored mode, unless the server turned the calendar off.
    private var shownMode: CalendarMode { modes.contains(mode) ? mode : .nextUp }

    /// Weeks start on Grocy's `CALENDAR_FIRST_DAY_OF_WEEK`, else on the locale's first day.
    private var calendar: Calendar {
        MealPlanNames.calendar(
            mealPlanFirstDayOfWeek: nil,
            calendarFirstDayOfWeek: systemConfig?.calendarFirstDayOfWeek,
            locale: Locale(identifier: localizationKey)
        )
    }

    private var events: [CalendarEvent] {
        CalendarEvent.events(
            stock: stock,
            tasks: openTasks,
            chores: chores,
            batteries: batteries,
            mealPlan: showsMealPlan ? mealPlan : [],
            mealPlanSections: mealPlanSections,
            recipes: recipes,
            mdProducts: mdProducts,
            users: grocyUsers,
            systemConfig: systemConfig,
            showsChoreAssignments: features.choreAssignments,
            calendar: calendar
        )
    }

    private var colors: [CalendarEventKind: Color] {
        Dictionary(uniqueKeysWithValues: CalendarEventKind.allCases.map { ($0, $0.color(in: userSettingsList.first)) })
    }

    /// The next up kinds' colors: the calendar colors configured in Grocy.
    private var dueColors: [DueKind: Color] {
        Dictionary(uniqueKeysWithValues: DueKind.allCases.map { ($0, $0.color(in: userSettingsList.first)) })
    }

    /// The shown days of the week or the day.
    private var shownDays: [Date] {
        switch shownMode {
        case .week: calendar.daysOfWeek(startingAt: calendar.startOfWeek(for: shownDate))
        default: [calendar.startOfDay(for: shownDate)]
        }
    }

    /// The first day of the shown period: it identifies the period, so its days are replaced (and slide) when it changes.
    private var periodStart: Date {
        switch shownMode {
        case .month: calendar.dateInterval(of: .month, for: shownDate)?.start ?? shownDate
        case .week: calendar.startOfWeek(for: shownDate)
        case .day, .nextUp: calendar.startOfDay(for: shownDate)
        }
    }

    private var showsToday: Bool {
        switch shownMode {
        case .month: calendar.isDateInToday(shownDate)
        case .week: calendar.startOfWeek(for: Date()) == periodStart
        case .day, .nextUp: calendar.isDateInToday(shownDate)
        }
    }

    private var periodTitle: String {
        let isThisYear = calendar.isDate(shownDate, equalTo: Date(), toGranularity: .year)
        switch shownMode {
        case .month:
            return shownDate.formatted(.dateTime.month(.wide).year().locale(locale))
        case .week:
            guard let lastDay = shownDays.last else { return "" }
            return (periodStart..<lastDay).formatted(.interval.day().month(.abbreviated).year().locale(locale))
        case .day, .nextUp:
            let style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale)
            return shownDate.formatted(isThisYear ? style : style.year())
        }
    }

    private func move(by value: Int) {
        guard let component = shownMode.component, let date = calendar.date(byAdding: component, value: value, to: shownDate) else { return }
        moveEdge = value > 0 ? .trailing : .leading
        withAnimation(reduceMotion ? nil : .snappy) {
            shownDate = date
        }
    }

    private func showToday() {
        let today = Date()
        moveEdge = today > shownDate ? .trailing : .leading
        withAnimation(reduceMotion ? nil : .snappy) {
            shownDate = today
        }
    }

    private func openDay(_ day: Date) {
        withAnimation(reduceMotion ? nil : .snappy) {
            shownDate = day
            mode = .day
        }
    }

    /// A horizontal swipe moves to the previous or next period, as in Calendar. Vertical drags are left to scrolling.
    private var periodSwipe: some Gesture {
        DragGesture(minimumDistance: Sizes.minimumHitTarget / 2)
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > Sizes.minimumHitTarget * 1.5, abs(width) > abs(value.translation.height) * 2 else { return }
                // Swiping to the left brings the next period, like turning a page.
                move(by: width < 0 ? 1 : -1)
            }
    }

    // MARK: - Calendar sync

    /// Grocy's iCal feed, the same link as "Share/Integrate calendar (iCal)" in the web app.
    private func loadFeedURL() async -> URL? {
        if let feedURL { return feedURL }
        do {
            let url = try await grocyVM.getCalendarSharingLink()
            feedURL = url
            return url
        } catch {
            GrocyLogger.error("Getting the calendar's sharing link failed. \(error)")
            syncProblem = .error((error as? APIError)?.displayMessage ?? error.localizedDescription)
            return nil
        }
    }

    /// Subscribes to the feed in the system's Calendar app, which keeps it up to date by itself.
    private func subscribeInCalendar() async {
        guard let url = await loadFeedURL() else { return }
        guard let subscriptionURL = CalendarSharingLink.subscriptionURL(for: url) else {
            syncProblem = .noCalendarApp
            return
        }
        openURL(subscriptionURL) { accepted in
            if accepted {
                GrocyLogger.info("Opening the calendar subscription was successful.")
            } else {
                GrocyLogger.error("Opening the calendar subscription failed.")
                syncProblem = .noCalendarApp
            }
        }
    }

    /// Copies the events into a calendar on the device; from then on, the copy is updated while the app runs.
    private func copyToDeviceCalendar() async {
        do {
            try await deviceCalendar.copy(events, requestAccess: true)
            doneCount += 1
        } catch {
            GrocyLogger.error("Copying the calendar to the device failed. \(error)")
            syncProblem = .error(error.localizedDescription)
        }
    }

    /// Updates the device's copy when the events change, if there is one.
    private func updateDeviceCalendar() async {
        guard deviceCalendar.isLinked else { return }
        do {
            try await deviceCalendar.copy(events, requestAccess: false)
        } catch {
            GrocyLogger.error("Updating the calendar on the device failed. \(error)")
        }
    }

    private func removeDeviceCalendar() {
        do {
            try deviceCalendar.removeCopy()
        } catch {
            GrocyLogger.error("Removing the calendar from the device failed. \(error)")
            syncProblem = .error(error.localizedDescription)
        }
    }

    /// What the device's copy shows, so it's updated only when that changes.
    private var deviceCalendarSignature: Int {
        // Without a copy on the device there's nothing to update, so the events aren't built just for this.
        guard deviceCalendar.isLinked else { return 0 }
        var hasher = Hasher()
        hasher.combine(deviceCalendar.isLinked)
        for event in events {
            hasher.combine(event.id)
            hasher.combine(event.title)
            hasher.combine(event.detail)
            hasher.combine(event.start)
        }
        return hasher.finalize()
    }

    private func copyFeedURL() async {
        guard let url = await loadFeedURL() else { return }
        #if os(iOS)
            UIPasteboard.general.url = url
        #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        #endif
        doneCount += 1
    }

    // MARK: - Views

    var body: some View {
        content
            .navigationTitle("Calendar")
            .actionFailureAlert()
            .toolbar {
                toolbarContent
            }
            .navigationDestination(for: DueDestination.self) { destination in
                dueDestinationView(destination)
            }
            .navigationDestination(item: $eventOpener.openedEvent) { destination in
                switch destination {
                case .product(let productID):
                    StockEntriesDestinationView(productID: productID)
                case .due(let destination):
                    dueDestinationView(destination)
                }
            }
            .environment(\.calendarEventOpener, eventOpener)
            .choreInteractionSheets(router: choreInteractionRouter)
            .stockInteractionSheet(router: stockInteractionRouter)
            .batteryInteractionSheets(router: batteryInteractionRouter)
            .calendarItemActions(itemActions, lookup: mealPlanLookup)
            .sheet(isPresented: $showColors) {
                NavigationStack {
                    CalendarColorsFormView()
                }
                .presentationSizing(.form)
            }
            .alert(
                "Couldn't save the change",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                ),
                actions: {
                    Button("OK", role: .cancel) {}
                },
                message: {
                    Text(errorMessage ?? "")
                }
            )
            .alert(
                "Couldn't add the calendar",
                isPresented: Binding(
                    get: { syncProblem != nil },
                    set: { if !$0 { syncProblem = nil } }
                ),
                actions: {
                    Button("OK", role: .cancel) {}
                },
                message: {
                    switch syncProblem {
                    case .error(let message): Text(message)
                    case .noCalendarApp, nil: Text("No app can subscribe to the calendar. Copy the link and add it to your calendar app.")
                    }
                }
            )
            .alert("Remove the Grocy calendar from this device?", isPresented: $showRemoveCopy) {
                Button("Cancel", role: .cancel) {}
                Button("Remove") {
                    removeDeviceCalendar()
                }
            } message: {
                Text("The copied events are removed from Calendar. Grocy's own calendar isn't changed.")
            }
            .sensoryFeedback(.success, trigger: doneCount)
            .task {
                await updateData()
            }
            .task(id: deviceCalendarSignature) {
                await updateDeviceCalendar()
            }
    }

    @ViewBuilder
    private func dueDestinationView(_ destination: DueDestination) -> some View {
        switch destination {
        case .product(let productID):
            StockEntriesDestinationView(productID: productID)
        case .chore(let choreID):
            CalendarChoreDetailsView(choreID: choreID)
        case .task(let task):
            TaskFormView(existingTask: task)
        case .battery(let batteryID):
            CalendarBatteryDetailsView(batteryID: batteryID)
        case .recipe(let recipe):
            RecipeView(initialRecipe: recipe)
        case .mealPlan(let day):
            MealPlanView(initialDate: day)
        }
    }

    @ViewBuilder
    private var content: some View {
        if shownMode == .nextUp {
            nextUpList
        } else {
            periodContent
        }
    }

    private var periodContent: some View {
        let eventsByDay = events.byDay(calendar: calendar)
        return ZStack {
            Group {
                switch shownMode {
                case .month:
                    CalendarMonthView(
                        month: shownDate,
                        selectedDay: $shownDate,
                        eventsByDay: eventsByDay,
                        calendar: calendar,
                        showsWeekNumbers: systemConfig?.calendarShowWeekOfYear ?? true,
                        colors: colors,
                        openDay: openDay,
                        eventMenu: eventMenu
                    )
                case .week, .day, .nextUp:
                    CalendarTimelineView(
                        days: shownDays,
                        eventsByDay: eventsByDay,
                        calendar: calendar,
                        colors: colors,
                        openDay: openDay,
                        eventMenu: eventMenu
                    )
                }
            }
            .id("\(shownMode.rawValue)-\(periodStart.timeIntervalSinceReferenceDate)")
            .transition(.push(from: moveEdge))
        }
        .overlay {
            if grocyVM.failedToLoadObjects.contains(where: { dataToUpdate.contains($0) })
                || grocyVM.failedToLoadAdditionalObjects.contains(where: { additionalDataToUpdate.contains($0) })
            {
                ServerProblemView()
            }
        }
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        #if os(iOS)
            .simultaneousGesture(periodSwipe)
        #endif
        // The period switcher floats above the days (the navigation layer).
        .floatingTopBar {
            CalendarPeriodBar(mode: shownMode, title: periodTitle, showsToday: showsToday, moveEdge: moveEdge, move: move(by:), showToday: showToday)
                .padding(.vertical, Spacing.small)
        }
    }

    private var nextUpList: some View {
        let allItems = allItems
        let items = allItems.filter { filteredKind == nil || $0.kind == filteredKind }
        let counts = Dictionary(grouping: allItems, by: \.kind).mapValues(\.count)
        let lookups = CalendarRowLookups(quantityUnits: mdQuantityUnits, colors: dueColors)

        return List {
            ForEach(DueUrgency.allCases) { urgency in
                let group = items.filter { $0.urgency == urgency }
                if !group.isEmpty {
                    Section {
                        if !collapsed.contains(urgency) {
                            ForEach(group) { item in
                                row(for: item, lookups: lookups)
                            }
                        }
                    } header: {
                        DueSectionHeader(urgency: urgency, count: group.count, isExpanded: !collapsed.contains(urgency)) {
                            toggleCollapsed(urgency)
                        }
                    }
                }
            }
        }
        .overlay {
            if grocyVM.failedToLoadObjects.contains(where: { dataToUpdate.contains($0) })
                || grocyVM.failedToLoadAdditionalObjects.contains(where: { additionalDataToUpdate.contains($0) })
            {
                ServerProblemView()
            } else if items.isEmpty {
                EmptyDataView(objects: dataToUpdate, additionalObjects: additionalDataToUpdate) {
                    ContentUnavailableView {
                        Label("Nothing due", systemImage: MySymbols.done)
                    } description: {
                        Text("Products, tasks, chores and batteries that are overdue or due soon, and the meals planned for the coming week, show up here.")
                    }
                }
            }
        }
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .floatingTopBar {
            if kinds.count > 1 {
                DueFilterActionsView(filteredKind: $filteredKind, kinds: kinds, counts: counts, colors: lookups.colors)
                    .padding(.vertical, Spacing.small)
            }
        }
        .animation(.default, value: filteredKind)
        .onChange(of: hiddenKindsValue) {
            // A hidden kind can't stay the filter.
            if let filteredKind, hiddenKinds.contains(filteredKind) {
                self.filteredKind = nil
            }
        }
    }

    // MARK: - Toolbar

    private var modeBinding: Binding<CalendarMode> {
        Binding(
            get: { shownMode },
            set: { newMode in withAnimation(reduceMotion ? nil : .snappy) { mode = newMode } }
        )
    }

    private var modePicker: some View {
        Picker(selection: modeBinding) {
            ForEach(modes) { mode in
                Label(mode.title, systemImage: mode.icon)
                    .tag(mode)
            }
        } label: {
            Label("View", systemImage: shownMode.icon)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Which events the calendar shows, and how, are list options: at the leading edge with the other lists' filters.
        #if os(macOS)
            if modes.count > 1 {
                ToolbarItem(placement: .listOptions) {
                    modePicker
                        .labelStyle(.titleOnly)
                        .pickerStyle(.segmented)
                }
            }
            if shownMode == .nextUp {
                ToolbarItem(placement: .listOptions) {
                    Menu {
                        Section("Show") {
                            DueKindToggles()
                        }
                    } label: {
                        // Not the filter symbol: this chooses which kinds the agenda shows at all, the capsules filter them.
                        Label("Show", systemImage: MySymbols.show)
                            .macHelp("Show")
                    }
                }
            }
        #else
            ToolbarItem(placement: .listOptions) {
                Menu {
                    if modes.count > 1 {
                        modePicker
                            .pickerStyle(.inline)
                    }
                    if shownMode == .nextUp {
                        Section("Show") {
                            DueKindToggles()
                        }
                    }
                } label: {
                    Label("View", systemImage: shownMode.icon)
                }
            }
        #endif
        if modes.count > 1 {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        Task { await subscribeInCalendar() }
                    } label: {
                        Label("Subscribe in Calendar", systemImage: MySymbols.calendarSync)
                        Text("Kept up to date by Grocy")
                    }
                    if deviceCalendar.isLinked {
                        Button(role: .destructive) {
                            showRemoveCopy = true
                        } label: {
                            Label("Remove copy from Calendar", systemImage: MySymbols.calendarRemoveCopy)
                        }
                    } else {
                        Button {
                            Task { await copyToDeviceCalendar() }
                        } label: {
                            Label("Copy to Calendar", systemImage: MySymbols.calendarCopy)
                            Text("Updated while the app is open")
                        }
                    }
                    Menu {
                        Button {
                            Task { await copyFeedURL() }
                        } label: {
                            Label("Copy link", systemImage: MySymbols.copyLink)
                        }
                        if let feedURL {
                            ShareLink(item: feedURL)
                        }
                    } label: {
                        Label("Calendar link (iCal)", systemImage: MySymbols.copyLink)
                    }
                    Divider()
                    Button {
                        showColors = true
                    } label: {
                        Label("Configure colors", systemImage: MySymbols.calendarColors)
                    }
                } label: {
                    Label("Add to Calendar", systemImage: MySymbols.calendarSync)
                        .macHelp("Add to Calendar")
                }
                .task {
                    // Loaded ahead, so the menu can offer to share it. A failure is shown once it's used.
                    if feedURL == nil, let url = try? await grocyVM.getCalendarSharingLink() {
                        feedURL = url
                    }
                }
            }
        }
    }

    // MARK: - Rows

    private func destination(for item: DueItem) -> DueDestination {
        switch item.source {
        case .product(let stockElement): .product(productID: stockElement.productID)
        case .chore(let chore): .chore(choreID: chore.choreID)
        case .task(let task): .task(task)
        case .battery(let battery): .battery(batteryID: battery.batteryID)
        case .mealPlan(let entry, _, let recipe, _): recipe.map { .recipe($0) } ?? .mealPlan(day: entry.day)
        }
    }

    private func user(for item: DueItem) -> GrocyUser? {
        let userID: Int?
        switch item.source {
        case .chore(let chore): userID = features.choreAssignments ? chore.nextExecutionAssignedToUserID : nil
        case .task(let task): userID = task.assignedToUserID
        case .product, .battery, .mealPlan: userID = nil
        }
        guard let userID else { return nil }
        return grocyUsers.first(where: { $0.id == userID })
    }

    private func doneTitle(for item: DueItem) -> LocalizedStringKey {
        switch item.kind {
        case .product: "Consume"
        case .chore: "Track chore execution now"
        case .task: "Mark task as completed"
        case .battery: "Track charge cycle"
        case .mealPlan: "Mark as done"
        }
    }

    private func doneIcon(for item: DueItem) -> String {
        switch item.kind {
        case .product: MySymbols.consume
        case .chore: MySymbols.choreTrackNext
        case .task: MySymbols.done
        case .battery: MySymbols.batteryCharge
        case .mealPlan: MySymbols.done
        }
    }

    /// A row: a link to the item's page, with its quick actions and its context menu.
    ///
    /// It's one view for every kind, without a branch. Otherwise SwiftUI doesn't know that each item is one row, and the
    /// list builds the rows of all items to count them, not only the visible ones (as in `StockTableRow`).
    private func row(for item: DueItem, lookups: CalendarRowLookups) -> some View {
        let quantityUnit = quantityUnit(for: item, lookups: lookups)
        return NavigationLink(value: destination(for: item)) {
            DueItemRowView(item: item, user: user(for: item), color: lookups.colors[item.kind])
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            leadingActions(for: item, quantityUnit: quantityUnit)
        }
        // No full swipe for products: it consumed the whole stock by accident, so "All" needs a deliberate tap (#225).
        .swipeActions(edge: .trailing, allowsFullSwipe: item.kind != .product) {
            trailingActions(for: item, quantityUnit: quantityUnit)
        }
        .contextMenu {
            menuEntries(for: item, quantityUnit: quantityUnit)
        }
    }

    private func quantityUnit(for item: DueItem, lookups: CalendarRowLookups) -> MDQuantityUnit? {
        guard case .product(let stockElement) = item.source else { return nil }
        return lookups.quantityUnit(for: stockElement.product)
    }

    /// Products have the same quick actions as in the stock overview: consume or open the quick consume amount, or
    /// consume all. The others are done.
    @ViewBuilder
    private func leadingActions(for item: DueItem, quantityUnit: MDQuantityUnit?) -> some View {
        if case .product(let stockElement) = item.source {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeQA], quantityUnit: quantityUnit)
            }
            if features.openedTracking, (stockElement.amount - stockElement.amountOpened) > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.openQA], quantityUnit: quantityUnit)
            }
        } else {
            Button {
                Task { await markDone(item) }
            } label: {
                Label("OK", systemImage: doneIcon(for: item))
            }
            .tint(.green)
            // A swipe action is a VoiceOver action, which reads only its name: the short visible title gets a full one.
            .accessibilityLabel(Text(doneTitle(for: item)))
        }
    }

    @ViewBuilder
    private func trailingActions(for item: DueItem, quantityUnit: MDQuantityUnit?) -> some View {
        if case .product(let stockElement) = item.source {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeAll], quantityUnit: quantityUnit)
            }
        } else if case .chore(let chore) = item.source {
            Button {
                Task { await trackChore(chore, skipped: true) }
            } label: {
                Label("Skip", systemImage: MySymbols.choreSkipNext)
            }
            .tint(.gray)
            // A swipe action is a VoiceOver action, which reads only its name: the short visible title gets a full one.
            .accessibilityLabel("Skip next chore schedule")
        }
    }

    /// The actions of an item's context menu, in the next up list and on the calendar's events: the same as in the
    /// item's own list (stock overview, tasks, chores, batteries, meal plan).
    /// A product's actions also need its stock quantity unit.
    @ViewBuilder
    private func menuEntries(for item: DueItem, quantityUnit: MDQuantityUnit? = nil) -> some View {
        switch item.source {
        case .product(let stockElement):
            StockTableMenuEntriesView(stockElement: stockElement, quantityUnit: quantityUnit)
        case .task(let task):
            Button {
                Task { await completeTask(task) }
            } label: {
                Label("Mark task as completed", systemImage: MySymbols.done)
            }
            Divider()
            Button {
                eventOpener.openedEvent = .due(.task(task))
            } label: {
                Label("Edit task", systemImage: MySymbols.edit)
            }
            Button(role: .destructive) {
                itemActions.taskToDelete = task
            } label: {
                Label("Delete this item", systemImage: MySymbols.delete)
            }
        case .chore(let chore):
            Button {
                Task { await trackChore(chore) }
            } label: {
                Label("Track chore execution now", systemImage: MySymbols.choreTrackNext)
            }
            Button {
                Task { await trackChore(chore, skipped: true) }
            } label: {
                Label("Reschedule next execution", systemImage: MySymbols.choreSkipNext)
            }
            Divider()
            Button {
                choreInteractionRouter.present(.choreOverview(choreID: chore.choreID))
            } label: {
                Label("Chore overview", systemImage: MySymbols.info)
            }
            Button {
                choreInteractionRouter.present(.choreLog(choreID: chore.choreID))
            } label: {
                Label("Chore journal", systemImage: MySymbols.stockJournal)
            }
            Button {
                if let mdChore = mdChores.first(where: { $0.id == chore.choreID }) {
                    choreInteractionRouter.present(.editChore(mdChore: mdChore))
                }
            } label: {
                Label("Edit chore", systemImage: MySymbols.edit)
            }
        case .battery(let battery):
            Button {
                Task { await chargeBattery(battery) }
            } label: {
                Label("Track charge cycle", systemImage: MySymbols.batteryCharge)
            }
            Button {
                batteryInteractionRouter.present(.trackChargeCycle(batteryID: battery.batteryID))
            } label: {
                Label("Track charge cycle at…", systemImage: MySymbols.date)
            }
            Divider()
            Button {
                batteryInteractionRouter.present(.batteryOverview(batteryID: battery.batteryID))
            } label: {
                Label("Battery overview", systemImage: MySymbols.info)
            }
            Button {
                batteryInteractionRouter.present(.batteryJournal(batteryID: battery.batteryID))
            } label: {
                Label("Battery journal", systemImage: MySymbols.stockJournal)
            }
            Button {
                if let mdBattery = mdBatteries.first(where: { $0.id == battery.batteryID }) {
                    batteryInteractionRouter.present(.editBattery(mdBattery: mdBattery))
                }
            } label: {
                Label("Edit battery", systemImage: MySymbols.edit)
            }
        case .mealPlan(let entry, let title, _, _):
            MealPlanEntryActionsView(
                entry: entry,
                lookup: mealPlanLookup,
                showsShoppingList: systemConfig?.featureFlagShoppinglist ?? true
            ) { action in
                itemActions.perform(
                    action,
                    on: CalendarItemActions.Meal(entry: entry, title: title),
                    shoppingListID: shoppingLists.first?.id,
                    grocyVM: grocyVM
                )
            }
        }
    }

    /// The next up item of a calendar event, for its context menu; nil when its object is gone.
    private func dueItem(for event: CalendarEvent) -> DueItem? {
        let source: DueItem.Source
        switch event.source {
        case .product(let productID):
            guard let element = stock.first(where: { $0.productID == productID }) else { return nil }
            source = .product(element)
        case .task(let task):
            source = .task(task)
        case .chore(let choreID):
            guard let chore = chores.first(where: { $0.choreID == choreID }) else { return nil }
            source = .chore(chore)
        case .battery(let batteryID):
            guard let battery = batteries.first(where: { $0.batteryID == batteryID }) else { return nil }
            source = .battery(battery)
        case .mealPlan(let entry, let recipe):
            source = .mealPlan(entry, title: event.title, recipe: recipe, section: event.detail)
        }
        // The urgency doesn't matter for the menu.
        return DueItem(source: source, date: event.start, urgency: .dueSoon)
    }

    /// The same actions on a calendar event as on its row in the next up list (right click or long press).
    private func eventMenu(_ event: CalendarEvent) -> AnyView? {
        guard let item = dueItem(for: event) else { return nil }
        var quantityUnit: MDQuantityUnit?
        if case .product(let stockElement) = item.source, let quantityUnitID = stockElement.product?.quIDStock {
            quantityUnit = mdQuantityUnits.first(where: { $0.id == quantityUnitID })
        }
        return AnyView(menuEntries(for: item, quantityUnit: quantityUnit))
    }

    // MARK: - Actions

    private func markDone(_ item: DueItem) async {
        switch item.source {
        case .product:
            // Products use the stock overview's actions (see `productRow`).
            break
        case .chore(let chore):
            await trackChore(chore)
        case .task(let task):
            await completeTask(task)
        case .battery(let battery):
            await chargeBattery(battery)
        case .mealPlan(let entry, _, _, _):
            await markMealDone(entry)
        }
    }

    /// The meal plan's own action, which also reloads the recipes and their fulfilment; it shows its own errors.
    private func markMealDone(_ entry: MealPlanEntry) async {
        let successes = itemActions.successCount
        await itemActions.setDone(true, for: entry, grocyVM: grocyVM)
        if itemActions.successCount > successes {
            doneCount += 1
        }
    }

    private func trackChore(_ chore: Chore, skipped: Bool = false) async {
        do {
            let executeInfo = ChoreExecuteModel(trackedTime: Date().grocyDateTimeString, doneBy: nil, skipped: skipped)
            _ = try await grocyVM.executeChore(id: chore.id, content: executeInfo)
            GrocyLogger.info("Tracking chore was successful.")
            doneCount += 1
            await updateData()
        } catch {
            GrocyLogger.error("Tracking chore failed. \(error)")
            show(error)
        }
    }

    private func completeTask(_ task: GrocyTask) async {
        do {
            try await grocyVM.executeTask(taskID: task.id, content: TaskExecuteModel(doneTime: Date().grocyDateTimeString))
            GrocyLogger.info("Completing task was successful.")
            doneCount += 1
            await updateData()
        } catch {
            GrocyLogger.error("Completing task failed. \(error)")
            show(error)
        }
    }

    private func chargeBattery(_ battery: Battery) async {
        do {
            try await grocyVM.chargeBattery(id: battery.batteryID, content: BatteryChargeModel(trackedTime: Date().grocyDateTimeString))
            GrocyLogger.info("Tracking charge cycle was successful.")
            doneCount += 1
            await grocyVM.requestData(objects: [.battery_charge_cycles], additionalObjects: [.batteries])
        } catch {
            GrocyLogger.error("Tracking charge cycle failed. \(error)")
            show(error)
        }
    }

    private func show(_ error: Error) {
        if let apiError = error as? APIError {
            errorMessage = apiError.displayMessage
        } else {
            errorMessage = error.localizedDescription
        }
    }
}

/// A section header that collapses and expands its section. The whole header is the button, with a disclosure chevron,
/// and the count stays visible while the section is collapsed.
private struct DueSectionHeader: View {
    var urgency: DueUrgency
    var count: Int
    var isExpanded: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack {
                Label("\(Text(urgency.title)) (\(count))", systemImage: urgency.icon)
                    .foregroundStyle(urgency.color)
                Spacer()
                Image(systemName: MySymbols.disclosure)
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Sizes.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
        .accessibilityHint(isExpanded ? Text("Collapses the section") : Text("Expands the section"))
        .accessibilityAddTraits(.isHeader)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        CalendarView()
            .phonePlaceDestinations()
    }
}
