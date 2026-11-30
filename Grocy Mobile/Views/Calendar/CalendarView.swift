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

/// A product to add to the shopping list (sheet item).
private struct ShoppingListProduct: Identifiable {
    let id: Int
}

/// The calendar, as in the Grocy web app: its month, week and day views, and "Next up" in place of the web calendar's
/// list. Grocy's calendar events are the products' due dates, the tasks, chores and batteries, and the meal plan
/// (`CalendarEvent`); "Previous" and "Next" move by the shown period. The calendar can be subscribed to in the system's
/// Calendar app (Grocy's iCal feed), and its colors are configured like in the web app.
///
/// "Next up" is the agenda of everything that is expired, overdue, due today or due soon, and the products below their
/// minimum stock amount, in one list. Swiping does the item (consume or open the product, add it to the shopping list,
/// track the chore, complete the task, charge the battery). Each kind can be hidden (`DueKindToggles`), and each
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
    @State private var shoppingListProduct: ShoppingListProduct? = nil

    /// A day of the shown month, week or day; switching between them keeps it. In the month, the selected day.
    @State private var shownDate: Date = Date()
    /// Where the next period comes in from, so titles and days slide the way the person moved.
    @State private var moveEdge: Edge = .trailing
    @State private var showColors: Bool = false
    /// Grocy's iCal feed, loaded once it's needed.
    @State private var feedURL: URL? = nil
    @State private var syncProblem: CalendarSyncProblem? = nil

    private var systemConfig: SystemConfig? { systemConfigList.first }

    /// The meal plan is only in the calendar views (as in the Grocy web calendar), and only when the server has it.
    private var showsMealPlan: Bool {
        modes.count > 1 && CalendarEventKind.mealPlan.isEnabled(in: systemConfig)
    }

    private var dataToUpdate: [ObjectEntities] {
        [.products, .quantity_units, .chores, .tasks, .task_categories, .batteries] + (showsMealPlan ? [.meal_plan, .meal_plan_sections, .recipes] : [])
    }
    private let additionalDataToUpdate: [AdditionalEntities] = [.stock, .volatileStock, .chores, .batteries, .user_settings, .current_user, .users]
    private var hiddenKinds: Set<DueKind> { DueKind.hiddenKinds(from: hiddenKindsValue) }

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
            .toolbar {
                toolbarContent
            }
            .stockEntriesDestination()
            .navigationDestination(for: DueDestination.self) { destination in
                switch destination {
                case .chore(let choreID):
                    ChoreDetailsView(choreID: choreID)
                        .environment(choreInteractionRouter)
                case .task(let task):
                    TaskFormView(existingTask: task)
                case .battery(let batteryID):
                    BatteryDetailsView(batteryID: batteryID)
                        .environment(batteryInteractionRouter)
                case .recipe(let recipe):
                    RecipeView(initialRecipe: recipe)
                case .mealPlan(let day):
                    MealPlanView(initialDate: day)
                }
            }
            .sheet(item: $choreInteractionRouter.presentedInteraction) { interaction in
                NavigationStack {
                    switch interaction {
                    case .choreLog(let choreID):
                        ChoreLogView(choreID: choreID, isPopup: true)
                    case .choreOverview(let choreID):
                        ChoreDetailsView(choreID: choreID, isPopup: true)
                    case .editChore(let mdChore):
                        MDChoreFormView(existingChore: mdChore, isPopup: true)
                    }
                }
                // The chore log is a list.
                .listSheetSize()
                .environment(choreInteractionRouter)
            }
            .stockInteractionSheet(router: stockInteractionRouter)
            .sheet(item: $shoppingListProduct) { item in
                NavigationStack {
                    ShoppingListEntryFormView(productIDToSelect: item.id, isPopup: true)
                }
            }
            .sheet(item: $batteryInteractionRouter.presentedInteraction) { interaction in
                NavigationStack {
                    switch interaction {
                    case .batteryJournal(let batteryID):
                        BatteriesJournalView(batteryID: batteryID, isPopup: true)
                    case .batteryOverview(let batteryID):
                        BatteryDetailsView(batteryID: batteryID, isPopup: true)
                    case .trackChargeCycle(let batteryID):
                        BatteryTrackingView(mdBatteryID: batteryID, isPopup: true)
                    case .editBattery(let mdBattery):
                        MDBatteryFormView(existingBattery: mdBattery, isPopup: true)
                    }
                }
                // The battery journal is a list.
                .listSheetSize()
                .environment(batteryInteractionRouter)
            }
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
            .sensoryFeedback(.success, trigger: doneCount)
            .task {
                await updateData()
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
                        openDay: openDay
                    )
                case .week, .day, .nextUp:
                    CalendarTimelineView(days: shownDays, eventsByDay: eventsByDay, calendar: calendar, colors: colors, openDay: openDay)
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
            await updateData()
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

        return List {
            ForEach(DueUrgency.allCases) { urgency in
                let group = items.filter { $0.urgency == urgency }
                if !group.isEmpty {
                    Section {
                        if !collapsed.contains(urgency) {
                            ForEach(group) { item in
                                row(for: item)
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
                ContentUnavailableView {
                    Label("Nothing due", systemImage: MySymbols.done)
                } description: {
                    Text("Products, chores, tasks and batteries that are overdue or due soon, and products below their minimum stock amount, show up here.")
                }
            }
        }
        .refreshable {
            await updateData()
        }
        .floatingTopBar {
            if kinds.count > 1 {
                DueFilterActionsView(filteredKind: $filteredKind, kinds: kinds, counts: counts, colors: dueColors)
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
                ToolbarItem(placement: .navigation) {
                    modePicker
                        .labelStyle(.titleOnly)
                        .pickerStyle(.segmented)
                }
            }
            if shownMode == .nextUp {
                ToolbarItem(placement: .navigation) {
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
            ToolbarItem(placement: .navigation) {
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
                    }
                    Button {
                        Task { await copyFeedURL() }
                    } label: {
                        Label("Copy link", systemImage: MySymbols.copyLink)
                    }
                    if let feedURL {
                        ShareLink(item: feedURL)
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

    private func destination(for item: DueItem) -> DueDestination? {
        switch item.source {
        case .product, .belowMinStock: nil
        case .chore(let chore): .chore(choreID: chore.choreID)
        case .task(let task): .task(task)
        case .battery(let battery): .battery(batteryID: battery.batteryID)
        }
    }

    private func user(for item: DueItem) -> GrocyUser? {
        let userID: Int?
        switch item.source {
        case .chore(let chore): userID = features.choreAssignments ? chore.nextExecutionAssignedToUserID : nil
        case .task(let task): userID = task.assignedToUserID
        case .product, .belowMinStock, .battery: userID = nil
        }
        guard let userID else { return nil }
        return grocyUsers.first(where: { $0.id == userID })
    }

    private func doneTitle(for item: DueItem) -> LocalizedStringKey {
        switch item.kind {
        case .product: "Consume"
        case .belowMinStock: "Add to shopping list"
        case .chore: "Track chore execution now"
        case .task: "Mark task as completed"
        case .battery: "Track charge cycle"
        }
    }

    private func doneIcon(for item: DueItem) -> String {
        switch item.kind {
        case .product: MySymbols.consume
        case .belowMinStock: MySymbols.addToShoppingList
        case .chore: MySymbols.choreTrackNext
        case .task: MySymbols.done
        case .battery: MySymbols.batteryCharge
        }
    }

    @ViewBuilder
    private func row(for item: DueItem) -> some View {
        if case .product(let stockElement) = item.source {
            productRow(for: item, stockElement: stockElement)
        } else if case .belowMinStock(let product, let inStock, _) = item.source {
            belowMinStockRow(for: item, product: product, inStock: inStock)
        } else if let destination = destination(for: item) {
            householdRow(for: item, destination: destination)
        }
    }

    /// The same quick actions as in the stock overview: consume or open the quick consume amount, or consume all.
    private func productRow(for item: DueItem, stockElement: StockElement) -> some View {
        NavigationLink(value: StockEntriesDestination(productID: stockElement.productID)) {
            DueItemRowView(item: item, quantityUnit: quantityUnit(for: stockElement.product), color: dueColors[item.kind])
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeQA], quantityUnit: quantityUnit(for: stockElement.product))
            }
            if features.openedTracking, (stockElement.amount - stockElement.amountOpened) > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.openQA], quantityUnit: quantityUnit(for: stockElement.product))
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeAll], quantityUnit: quantityUnit(for: stockElement.product))
            }
        }
        .contextMenu {
            StockTableMenuEntriesView(stockElement: stockElement, quantityUnit: quantityUnit(for: stockElement.product))
        }
    }

    @ViewBuilder
    private func belowMinStockRow(for item: DueItem, product: MDProduct, inStock: StockElement?) -> some View {
        Group {
            // Opens the product's current stock element, or a stand-in if it isn't in stock.
            NavigationLink(value: StockEntriesDestination(productID: product.id)) {
                DueItemRowView(item: item, quantityUnit: quantityUnit(for: product), color: dueColors[item.kind])
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                shoppingListProduct = ShoppingListProduct(id: product.id)
            } label: {
                Label("Add to shopping list", systemImage: MySymbols.addToShoppingList)
            }
            .tint(.blue)
        }
        .contextMenu {
            if let inStock {
                StockTableMenuEntriesView(stockElement: inStock, quantityUnit: quantityUnit(for: product))
            } else {
                Button {
                    shoppingListProduct = ShoppingListProduct(id: product.id)
                } label: {
                    Label("Add to shopping list", systemImage: MySymbols.addToShoppingList)
                }
            }
        }
    }

    private func quantityUnit(for product: MDProduct?) -> MDQuantityUnit? {
        mdQuantityUnits.first(where: { $0.id == product?.quIDStock })
    }

    private func householdRow(for item: DueItem, destination: DueDestination) -> some View {
        NavigationLink(value: destination) {
            DueItemRowView(item: item, user: user(for: item), color: dueColors[item.kind])
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                Task { await markDone(item) }
            } label: {
                Label("OK", systemImage: doneIcon(for: item))
            }
            .tint(.green)
            // A swipe action is a VoiceOver action, which reads only its name: the short visible title gets a full one.
            .accessibilityLabel(Text(doneTitle(for: item)))
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if case .chore(let chore) = item.source {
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
        .contextMenu {
            Button {
                Task { await markDone(item) }
            } label: {
                Label(doneTitle(for: item), systemImage: doneIcon(for: item))
            }
            switch item.source {
            case .chore(let chore):
                Button {
                    Task { await trackChore(chore, skipped: true) }
                } label: {
                    Label("Reschedule next execution", systemImage: MySymbols.choreSkipNext)
                }
                Divider()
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
                    batteryInteractionRouter.present(.trackChargeCycle(batteryID: battery.batteryID))
                } label: {
                    Label("Track charge cycle at…", systemImage: MySymbols.date)
                }
                Divider()
                Button {
                    batteryInteractionRouter.present(.batteryJournal(batteryID: battery.batteryID))
                } label: {
                    Label("Battery journal", systemImage: MySymbols.stockJournal)
                }
            case .task, .product, .belowMinStock:
                EmptyView()
            }
        }
    }

    // MARK: - Actions

    private func markDone(_ item: DueItem) async {
        switch item.source {
        case .product, .belowMinStock:
            // Products use the stock overview's actions (see `productRow` and `belowMinStockRow`).
            break
        case .chore(let chore):
            await trackChore(chore)
        case .task(let task):
            await completeTask(task)
        case .battery(let battery):
            await chargeBattery(battery)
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
