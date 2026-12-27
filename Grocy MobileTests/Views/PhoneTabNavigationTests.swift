//
//  PhoneTabNavigationTests.swift
//  Grocy Mobile
//

#if os(iOS)
    import SwiftData
    import SwiftUI
    import Testing
    import UIKit

    @testable import Grocy_Mobile

    /// Opens the iPhone tab navigation in a window with a store on disk, like after a login and at the next launch.
    /// These tests have no other expectation than that the app doesn't crash, which ends the whole test run (#251).
    @MainActor
    @Suite("iPhone tab navigation", .serialized)
    struct PhoneTabNavigationTests {
        /// A feature flag the server turned off, each of which hides a tab or a part of one.
        enum DisabledFeature: String, CaseIterable, CustomTestStringConvertible {
            case none = ""
            case stock = "FEATURE_FLAG_STOCK"
            case shoppingList = "FEATURE_FLAG_SHOPPINGLIST"
            case recipes = "FEATURE_FLAG_RECIPES"
            case chores = "FEATURE_FLAG_CHORES"
            case calendar = "FEATURE_FLAG_CALENDAR"
            case dueDates = "FEATURE_FLAG_STOCK_BEST_BEFORE_DATE_TRACKING"
            case prices = "FEATURE_FLAG_STOCK_PRICE_TRACKING"

            var testDescription: String { self == .none ? "all features on" : rawValue }
        }

        private let container: ModelContainer
        private let grocyVM: GrocyViewModel
        private let sync: SwiftDataSynchronizer

        init() throws {
            let schema = Schema(Grocy_MobileApp.mainModelTypes)
            let url = URL.temporaryDirectory.appending(path: "PhoneTabNavigationTests-\(UUID().uuidString).store")
            container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let profiles = try ModelContainer(
                for: Schema([ServerProfile.self, LoginCustomHeader.self]),
                configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            )
            grocyVM = GrocyViewModel(modelContext: container.mainContext, profileModelContext: profiles.mainContext)
            sync = SwiftDataSynchronizer(modelContext: container.mainContext)
        }

        private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            let url = try #require(Bundle.main.url(forResource: name, withExtension: "json"), "Missing fixture \(name).json")
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        }

        private func syncConfig(disabling feature: DisabledFeature) throws {
            let url = try #require(Bundle.main.url(forResource: "system__config", withExtension: "json"))
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            if feature != .none { json[feature.rawValue] = false }
            let config = try JSONDecoder().decode(SystemConfig.self, from: JSONSerialization.data(withJSONObject: json))
            try sync.syncSingletonModel(SystemConfig.self, with: config)
        }

        /// In the order the stock tab loads them, with the updates of the views in between.
        private func syncData() async throws {
            try sync.syncPersistentCollection(decode([MDProduct].self, "objects__products"))
            try sync.linkStockElementsToProducts()
            await update()
            try sync.syncPersistentCollection(decode([MDLocation].self, "objects__locations"))
            try sync.syncPersistentCollection(decode([MDQuantityUnit].self, "objects__quantity_units"))
            try sync.syncPersistentCollection(decode([ShoppingListDescription].self, "objects__shopping_lists"))
            try sync.syncPersistentCollection(decode([ShoppingListItem].self, "objects__shopping_list"))
            try sync.syncPersistentCollection(decode([StockEntry].self, "objects__stock"))
            try sync.syncPersistentCollection(decode([StockLocation].self, "objects__stock_current_locations"))
            await update()
            try sync.syncStockElements(decode([StockElement].self, "stock"))
            await update()
            try sync.syncSingletonModel(VolatileStock.self, with: decode(VolatileStock.self, "stock__volatile"))
            await update()
            try sync.syncSingletonModel(GrocyUserSettings.self, with: decode(GrocyUserSettings.self, "user__settings"))
            await update()
            try sync.syncPersistentCollection(decode([Chore].self, "chores"))
            try sync.syncPersistentCollection(decode([Battery].self, "batteries"))
            try sync.syncPersistentCollection(decode([GrocyTask].self, "tasks"))
            await update()
        }

        /// Gives the main run loop time to update and lay out the views.
        private func update() async {
            try? await Task.sleep(for: .milliseconds(200))
        }

        private func openWindow(_ navigation: some View = PhoneTabNavigation(places: PhonePlace.smartTabs)) async throws -> UIWindow {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(
                rootView:
                    navigation
                    .grocyFeatures()
                    .environment(DeepLinkManager())
                    .environment(grocyVM)
                    .modelContainer(container)
                    .environment(\.locale, Locale(identifier: "de"))
            )
            window.makeKeyAndVisible()
            await update()
            return window
        }

        private func close(_ window: UIWindow) async {
            window.isHidden = true
            window.rootViewController = nil
            window.windowScene = nil
            await update()
        }

        @Test("Loads the data after the login and opens with it at the next launch", arguments: DisabledFeature.allCases)
        func opens(disabling feature: DisabledFeature) async throws {
            // Names the case in the log, because a crash ends the run before the test can report it.
            print("Opening the tab navigation with \(feature.testDescription)")
            let login = try await openWindow()
            try await syncData()
            try syncConfig(disabling: feature)
            await update()
            // The same data again, like at every reload.
            try await syncData()
            try syncConfig(disabling: feature)
            await update()
            await close(login)

            let nextLaunch = try await openWindow()
            #expect(nextLaunch.rootViewController?.view.window != nil)
            try await syncData()
            try syncConfig(disabling: feature)
            await update()
            await close(nextLaunch)
        }

        @Test("The iPad's tabs open when the server hides the selected one")
        func iPadTabs() async throws {
            let login = try await openWindow(AppTabNavigation())
            try syncConfig(disabling: .stock)
            await update()
            await close(login)

            let nextLaunch = try await openWindow(AppTabNavigation())
            #expect(nextLaunch.rootViewController?.view.window != nil)
            await close(nextLaunch)
        }

        @Test("Shows and hides the server status above the tab bar")
        func serverStatus() async throws {
            try await syncData()
            let window = try await openWindow()
            for problem in [ConnectionProblem.offline, nil, .serverUnreachable, nil] {
                grocyVM.connectionProblem = problem
                await update()
            }
            #expect(window.rootViewController?.view.window != nil)
            await close(window)
        }
    }

    /// The iPhone tabs store their navigation paths, which only works when every value in a path is Codable.
    @MainActor
    @Suite("Restoring the iPhone tabs' paths")
    struct PhoneTabPathTests {
        @Test("A path with a settings page can be stored and restored")
        func settingsPage() throws {
            var path = NavigationPath()
            path.append(AccountView.Route.account)
            path.append(AccountView.Route.settings)
            path.append(SettingsNavigationItem.appSettings)

            let representation = try #require(path.codable)
            let data = try JSONEncoder().encode(representation)
            let restored = NavigationPath(try JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: data))
            #expect(restored.count == path.count)
        }
    }
#endif
