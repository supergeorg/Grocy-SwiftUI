//
//  PhoneTabNavigation.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.11.26.
//

import SwiftData
import SwiftUI

#if os(iOS)
    /// iPhone tab navigation: at most four places plus the search tab, so the system "More" list
    /// (with its second navigation bar) is never needed. Used by the smart style (`PhonePlace.smartTabs`)
    /// and by the own tabs style (the user's choice).
    ///
    /// - Places that aren't tabs open from the settings button (`AccountView`).
    /// - Actions aren't tabs: Quick Scan sits in the bottom accessory above the tab bar, while the search tab is selected
    ///   (scanning a barcode is a way of searching).
    /// - Setup isn't a tab either: Settings and master data open from the settings button, in its own toolbar group.
    struct PhoneTabNavigation: View {
        enum Selection: Hashable {
            case place(PhonePlace)
            case search
        }

        /// The tabs, in order. Places the server disabled are hidden.
        var places: [PhonePlace]

        @Environment(GrocyViewModel.self) private var grocyVM
        @Environment(DeepLinkManager.self) private var deepLinkManager

        /// The last tab is remembered, except search: selecting the search tab activates its field,
        /// so restoring it would open the app in search mode, with the keyboard up and the tab bar collapsed.
        @AppStorage("phoneTabSelection") private var storedSelection: String = PhonePlace.stock.rawValue
        @State private var selection: Selection = .place(.stock)
        /// One navigation path per tab, so deep links can push a place that isn't a tab.
        @State private var paths: [PhonePlace: NavigationPath] = [:]
        /// The pushed places, settings and master data lists of each tab, so they come back when the system ended
        /// the app. Only paths of Codable routes are kept: one with a SwiftData object (a product, …) isn't.
        @SceneStorage("phoneTabPaths") private var storedPaths: Data = Data()
        @State private var showQuickScan: Bool = false
        /// The search field has the keyboard: it then floats above the keyboard, and Quick Scan moves above it.
        @FocusState private var isSearchFieldFocused: Bool
        @Namespace private var quickScanTransition
        @State private var searchText: String = ""
        /// The search tab's own path, so Quick Scan shows only on the search itself, not on a result opened from it.
        @State private var searchPath = NavigationPath()

        @Query private var systemConfigList: [SystemConfig]
        private var systemConfig: SystemConfig? { systemConfigList.first }

        /// The calendar tab's badge, counted by `UrgentDueCounter`. The counter reads stock, chores, tasks and batteries
        /// itself, so a sync of those updates only the counter, and the tab view only when the count changes.
        @State private var urgentDueCount: Int = 0

        private var visiblePlaces: [PhonePlace] {
            places.filter { $0.isEnabled(in: systemConfig) }
        }

        /// The selected tab, or the first shown one while the server hides the selected one, for example the stock when
        /// `FEATURE_FLAG_STOCK` is off: selecting a hidden tab makes UIKit raise an exception, which ended the app at
        /// every launch (#251). Decided here and not in `onChange`, which runs after the tab is already hidden.
        private var visibleSelection: Binding<Selection> {
            Binding(
                get: {
                    guard case .place(let place) = selection, !visiblePlaces.contains(place) else { return selection }
                    return visiblePlaces.first.map(Selection.place) ?? .search
                },
                set: { selection = $0 }
            )
        }

        var body: some View {
            TabView(selection: visibleSelection) {
                ForEach(places) { place in
                    Tab(place.tabTitle, systemImage: place.icon, value: Selection.place(place)) {
                        NavigationStack(path: path(for: place)) {
                            place.view
                                .toolbar { accountButton }
                                .accountNavigationDestinations()
                                .phonePlaceDestinations()
                        }
                    }
                    .badge(place == .calendar ? urgentDueCount : 0)
                    .hidden(!place.isEnabled(in: systemConfig))
                }

                // Gets its own place in the tab bar and turns into the search field when selected (iOS 26).
                Tab(value: Selection.search, role: .search) {
                    NavigationStack(path: $searchPath) {
                        GlobalSearchView(searchText: $searchText)
                            // Only on the search tab: scanning a barcode is another way of searching
                            // (the stock tab's toolbar is already full, and a tab would be a place, not an action).
                            // Only on the search screen itself, not on a result opened from it (e.g. a product's
                            // form), where scanning isn't searching anymore.
                            // Hidden once something is typed, so it doesn't cover the results.
                            .safeAreaInset(edge: .bottom) {
                                if searchText.isEmpty {
                                    QuickScanSearchButton(
                                        // Opening the scanner hides the keyboard: the button stays up meanwhile, so it
                                        // doesn't slide under the field while the sheet zooms out of it.
                                        isSearchFieldFocused: isSearchFieldFocused || showQuickScan,
                                        transitionNamespace: quickScanTransition
                                    ) { showQuickScan = true }
                                    .transition(.opacity)
                                }
                            }
                            .animation(.smooth, value: searchText.isEmpty)
                    }
                    // On the search tab's navigation stack, so the tab turns into the search field.
                    .searchable(text: $searchText, prompt: "Products, recipes and more")
                    .searchFocused($isSearchFieldFocused)
                }
            }
            // Rebuilt when the chosen tabs change: otherwise the tab bar keeps an item's old symbol by position
            // (e.g. the Chores tab showed the Tasks symbol). Selection and paths are kept outside the TabView.
            .id(PhonePlace.encode(places))
            // A tab bar in compact width; in regular width (the inner display of iPhone Duo) it can also
            // become a sidebar, with the same places, so the hierarchy doesn't change when the device opens.
            .tabViewStyle(.sidebarAdaptable)
            .tabBarMinimizeBehavior(.onScrollDown)
            .background {
                if places.contains(.calendar) {
                    UrgentDueCounter(count: $urgentDueCount)
                }
            }
            // Selecting the search tab puts the cursor straight into the field.
            .tabViewSearchActivation(.searchTabSelection)
            // Only while the server can't be used: says so on every tab, without covering anything.
            .serverStatusAccessory(isShown: grocyVM.connectionProblem != nil)
            .quickScanSheet(isPresented: $showQuickScan, zoomSource: (QuickScanSearchButton.transitionID, quickScanTransition))
            .task {
                await grocyVM.requestData(additionalObjects: [.system_config])
            }
            .onAppear {
                if let place = PhonePlace(rawValue: storedSelection), visiblePlaces.contains(place) {
                    selection = .place(place)
                } else if let first = visiblePlaces.first {
                    selection = .place(first)
                }
                restorePaths()
                openPendingDestination()
                openPendingQuickScan()
            }
            .onChange(of: deepLinkManager.pendingDestination) { _, _ in
                openPendingDestination()
            }
            .onChange(of: deepLinkManager.pendingQuickScan) { _, _ in
                openPendingQuickScan()
            }
            .onChange(of: selection) { _, newSelection in
                if case .place(let place) = newSelection {
                    storedSelection = place.rawValue
                }
            }
            .onChange(of: paths) { _, newPaths in
                storePaths(newPaths)
            }
        }

        private func storePaths(_ paths: [PhonePlace: NavigationPath]) {
            let codable = paths.reduce(into: [String: NavigationPath.CodableRepresentation]()) { result, entry in
                if !entry.value.isEmpty, let representation = entry.value.codable {
                    result[entry.key.rawValue] = representation
                }
            }
            storedPaths = (try? JSONEncoder().encode(codable)) ?? Data()
        }

        /// Brings back the stored paths once, when the tab view first appears.
        private func restorePaths() {
            guard paths.isEmpty, !storedPaths.isEmpty,
                let codable = try? JSONDecoder().decode([String: NavigationPath.CodableRepresentation].self, from: storedPaths)
            else { return }
            for (rawPlace, representation) in codable {
                if let place = PhonePlace(rawValue: rawPlace), places.contains(place) {
                    paths[place] = NavigationPath(representation)
                }
            }
        }

        private func path(for place: PhonePlace) -> Binding<NavigationPath> {
            Binding(
                get: { paths[place] ?? NavigationPath() },
                set: { paths[place] = $0 }
            )
        }

        // MARK: - Toolbar actions

        /// In its own glass group, separated from the screen's own buttons (filter, sort, …), so it reads as
        /// app-wide setup rather than as an action of the current list.
        /// Tab-level items come before the screen's own leading items, so the spacer goes after the button.
        @ToolbarContentBuilder
        private var accountButton: some ToolbarContent {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: AccountView.Route.account) {
                    Label("Settings", systemImage: MySymbols.settings)
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }

        // MARK: - Deep links

        /// Widgets open stock, shopping list, chores and tasks. A place without a tab is pushed:
        /// onto the calendar tab for chores and tasks, if there is one, otherwise onto the first tab.
        private func openPendingDestination() {
            guard let destination = deepLinkManager.takeDestination() else { return }
            open(destination.place)
        }

        /// The Quick Scan control opens the scanner as a sheet, over the selected tab.
        private func openPendingQuickScan() {
            guard deepLinkManager.takeQuickScan() else { return }
            showQuickScan = true
        }

        private func open(_ place: PhonePlace) {
            if visiblePlaces.contains(place) {
                paths[place] = NavigationPath()
                selection = .place(place)
                return
            }
            let host = place.isInCalendarTab && visiblePlaces.contains(.calendar) ? PhonePlace.calendar : visiblePlaces.first
            guard let host else { return }
            var path = NavigationPath()
            path.append(place)
            paths[host] = path
            selection = .place(host)
        }
    }

    /// Quick Scan on the search screen, across the whole width, right above the search field.
    /// Only while the search text is empty: with results, it would be in their way.
    ///
    /// A tab view bottom accessory stays behind the keyboard, and the navigation bar is hidden while searching.
    /// The bottom safe area moves up with the keyboard, but while the field has the keyboard, it floats above the
    /// keyboard and covers the safe area's lower edge, so the button keeps that field's height free below it.
    /// Without the keyboard, the field is back in the tab bar, below the safe area.
    /// The scanner zooms out of the button (iOS 26 zoom transition).
    private struct QuickScanSearchButton: View {
        static let transitionID = "quickScan"

        let isSearchFieldFocused: Bool
        let transitionNamespace: Namespace.ID
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Label("Quick Scan", systemImage: MySymbols.barcodeScan)
                    .frame(maxWidth: .infinity, minHeight: Sizes.minimumHitTarget)
            }
            .buttonStyle(.glassProminent)
            .matchedTransitionSource(id: Self.transitionID, in: transitionNamespace)
            .padding(.horizontal, Spacing.large)
            .padding(.bottom, isSearchFieldFocused ? Sizes.floatingSearchFieldHeight + Spacing.medium : Spacing.small)
            .animation(.smooth, value: isSearchFieldFocused)
        }
    }

    #Preview("Smart", traits: .previewData) {
        PhoneTabNavigation(places: PhonePlace.smartTabs)
            .environment(DeepLinkManager())
    }

    #Preview("Own tabs", traits: .previewData) {
        PhoneTabNavigation(places: [.stock, .shoppingList, .chores, .tasks])
            .environment(DeepLinkManager())
    }
#endif

/// Counts what's due next up for the calendar tab's badge: expired, overdue and due today ("due soon" doesn't need
/// attention yet). Without the meal plan (planned meals aren't urgent) and without sorting.
private struct UrgentDueCounter: View {
    @Binding var count: Int

    @AppStorage(DueKind.hiddenKindsStorageKey) private var hiddenDueKinds: String = ""
    @Environment(\.modelContext) private var modelContext

    private static let countedTypes: [any PersistentModel.Type] = [
        StockElement.self, VolatileStock.self, Chore.self, GrocyTask.self, Battery.self, GrocyUserSettings.self, SystemConfig.self,
    ]

    private func updateCount() {
        func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T> = FetchDescriptor()) -> [T] {
            (try? modelContext.fetch(descriptor)) ?? []
        }
        let volatileStock = fetch(FetchDescriptor<VolatileStock>()).first
        // Only the products that are due: a household can have thousands in stock.
        let dueProductIDs =
            volatileStock.map { ($0.expiredProducts + $0.overdueProducts + $0.dueProducts).map(\.productID) } ?? []
        let newCount = DueItem.items(
            stock: fetch(FetchDescriptor<StockElement>(predicate: #Predicate { $0.amountAggregated > 0 && dueProductIDs.contains($0.productID) })),
            volatileStock: volatileStock,
            mdProducts: [],
            chores: fetch(),
            tasks: fetch(FetchDescriptor<GrocyTask>(predicate: #Predicate { !$0.done })),
            batteries: fetch(),
            userSettings: fetch().first,
            systemConfig: fetch().first,
            hiddenKinds: DueKind.hiddenKinds(from: hiddenDueKinds),
            sorted: false
        )
        .count(where: { $0.urgency.needsAttention })
        if count != newCount { count = newCount }
    }

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onAppear(perform: updateCount)
            .onChange(of: hiddenDueKinds, updateCount)
            .onStoreChange(of: Self.countedTypes, perform: updateCount)
    }
}
