//
//  Grocy_SwiftUIApp.swift
//  Shared
//
//  Created by Georg Meissner on 13.11.20.
//

import AppIntents
import SwiftData
import SwiftUI

// MARK: - Deep Link State

/// The screens a deep link can open.
enum DeepLinkDestination: Equatable {
    case stock
    case shoppingList
    case chores
    case tasks
    case calendar
    case batteries
    case mealPlan
}

extension DeepLinkDestination {
    /// The place the link opens, to check that the server hasn't turned it off.
    var place: PhonePlace {
        switch self {
        case .stock: .stock
        case .shoppingList: .shoppingList
        case .chores: .chores
        case .tasks: .tasks
        case .calendar: .calendar
        case .batteries: .batteries
        case .mealPlan: .mealPlan
        }
    }
}

/// Holds what a widget or URL link asked for until the screen it's for takes it.
/// Each value is taken once, so a link isn't applied again when the screen appears the next time.
@Observable
final class DeepLinkManager {
    /// The screen the navigation should show.
    private(set) var pendingDestination: DeepLinkDestination?
    private(set) var pendingStockFilter: ProductStatus?
    private(set) var pendingShoppingListID: Int?
    private(set) var pendingChoreFilter: ChoreStatus?
    private(set) var pendingTaskFilter: TaskStatus?
    /// Quick Scan isn't a place on every navigation (on iPhone it's a sheet), so it has its own flag.
    private(set) var pendingQuickScan = false

    func apply(deepLink: GrocyDeepLink) {
        switch deepLink {
        case .stock(let filter):
            pendingStockFilter = filter
            pendingDestination = .stock
        case .shoppingList(let id):
            pendingShoppingListID = id
            pendingDestination = .shoppingList
        case .chores(let filter):
            pendingChoreFilter = filter
            pendingDestination = .chores
        case .tasks(let filter):
            pendingTaskFilter = filter
            pendingDestination = .tasks
        case .calendar:
            pendingDestination = .calendar
        case .batteries:
            pendingDestination = .batteries
        case .mealPlan:
            pendingDestination = .mealPlan
        case .quickScan:
            pendingQuickScan = true
        }
    }

    func takeDestination() -> DeepLinkDestination? {
        defer { pendingDestination = nil }
        return pendingDestination
    }

    func takeStockFilter() -> ProductStatus? {
        defer { pendingStockFilter = nil }
        return pendingStockFilter
    }

    func takeShoppingListID() -> Int? {
        defer { pendingShoppingListID = nil }
        return pendingShoppingListID
    }

    func takeChoreFilter() -> ChoreStatus? {
        defer { pendingChoreFilter = nil }
        return pendingChoreFilter
    }

    func takeTaskFilter() -> TaskStatus? {
        defer { pendingTaskFilter = nil }
        return pendingTaskFilter
    }

    func takeQuickScan() -> Bool {
        defer { pendingQuickScan = false }
        return pendingQuickScan
    }
}

extension ModelContainer {
    static func deleteStore(at url: URL) throws {
        let fileManager = FileManager.default

        // Delete main store file
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }

        // Delete SQLite WAL and SHM files
        let walURL = url.deletingPathExtension().appendingPathExtension("store-wal")
        let shmURL = url.deletingPathExtension().appendingPathExtension("store-shm")

        if fileManager.fileExists(atPath: walURL.path) {
            try fileManager.removeItem(at: walURL)
        }
        if fileManager.fileExists(atPath: shmURL.path) {
            try fileManager.removeItem(at: shmURL)
        }

        // What was loaded into the store is gone with it.
        try? fileManager.removeItem(at: RememberedLoads.fileURL(forStore: url))
    }

    static func ensureStorePath() throws {
        let storeDirectory = sharedModelContainerURL().deletingLastPathComponent()
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: storeDirectory.path) {
            try fileManager.createDirectory(
                at: storeDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        }
    }
}

@main
struct Grocy_MobileApp: App {
    @State private var grocyVM: GrocyViewModel
    @State private var deepLinkManager: DeepLinkManager
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("localizationKey") var localizationKey: String = "en"
    @AppStorage("onboardingNeeded") var onboardingNeeded: Bool = true
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @AppStorage("isDemoModus") var isDemoModus: Bool = false
    @AppStorage("selectedServerProfileID") private var selectedServerProfileID: UUID?

    // For legacy migration reasons
    @AppStorage("grocyServerURL") var grocyServerURL: String = ""
    @AppStorage("grocyAPIKey") var grocyAPIKey: String = ""
    @AppStorage("useHassIngress") var useHassIngress: Bool = false
    @AppStorage("hassToken") var hassToken: String = ""

    /// All types stored in the main (cache) store. `GrocyViewModel.deleteAllCachedData()` clears exactly these.
    static let mainModelTypes: [any PersistentModel.Type] = [
        StockElement.self,
        ShoppingListItem.self,
        ShoppingListDescription.self,
        MDLocation.self,
        MDStore.self,
        MDQuantityUnit.self,
        MDQuantityUnitConversion.self,
        MDProductGroup.self,
        MDProduct.self,
        MDProductBarcode.self,
        MDTaskCategory.self,
        StockJournalEntry.self,
        GrocyUser.self,
        StockEntry.self,
        GrocyUserSettings.self,
        StockProductDetails.self,
        VolatileStock.self,
        Recipe.self,
        StockLocation.self,
        SystemConfig.self,
        RecipePos.self,
        RecipePosResolvedElement.self,
        RecipeFulfilment.self,
        MDChore.self,
        Chore.self,
        ChoreLogEntry.self,
        ChoreDetails.self,
        MDBattery.self,
        Battery.self,
        BatteryChargeCycle.self,
        MDEquipment.self,
        GrocyTask.self,
        RecipeNesting.self,
        VolatileStockElement.self,
        VolatileStockProductMissing.self,
        MealPlanEntry.self,
        MDMealPlanSection.self,
    ]

    var modelContainer: ModelContainer
    let profileModelContainer: ModelContainer

    init() {
        // Made here instead of read from the `@State` later, which isn't installed on a view yet in `init`.
        let deepLinkManager = DeepLinkManager()
        _deepLinkManager = State(initialValue: deepLinkManager)

        #if os(iOS)
            // The cooking mode's Live Activity: its buttons turn the page, and one left over from before ends.
            CookingLiveActivityController.setUp()
        #endif

        // Main container schema (all data except ServerProfile and LoginCustomHeader)
        let mainSchema = Schema(Grocy_MobileApp.mainModelTypes)

        // Profile container schema (ServerProfile and LoginCustomHeader with iCloud sync)
        let profileSchema = Schema([
            ServerProfile.self,
            LoginCustomHeader.self,
        ])

        #if DEBUG
            if UITestConfiguration.isActive {
                // UI tests run on in-memory stores, so the user's cache, login and iCloud profiles stay untouched.
                let mainContainer: ModelContainer
                do {
                    mainContainer = try ModelContainer(
                        for: mainSchema,
                        configurations: ModelConfiguration(schema: mainSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                    )
                    profileModelContainer = try ModelContainer(
                        for: profileSchema,
                        configurations: ModelConfiguration(schema: profileSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                    )
                } catch {
                    fatalError("Failed to create in-memory ModelContainers for UI tests: \(error)")
                }
                modelContainer = mainContainer
                let vm = GrocyViewModel(modelContext: mainContainer.mainContext, profileModelContext: profileModelContainer.mainContext)
                _grocyVM = State(initialValue: vm)
                if let serverURL = UITestConfiguration.serverURL {
                    // Set the login data synchronously, so the first requests of the views are already authenticated.
                    // (checkServer would replace the API client asynchronously, and requests started before that fail.)
                    vm.grocyApi.setLoginData(baseURL: serverURL, apiKey: UITestConfiguration.apiKey, customHeaders: [:])
                    Task {
                        do {
                            vm.systemInfo = try await vm.grocyApi.getSystemInfo()
                        } catch {
                            GrocyLogger.error("UI test login failed. \(error)")
                        }
                    }
                }
                // AppDependencyManager.shared is declared unsafe for strict memory safety; it's only used here, at launch.
                unsafe AppDependencyManager.shared.add(dependency: vm)
                return
            }
        #endif

        let mainConfig = ModelConfiguration(
            schema: mainSchema,
            url: sharedModelContainerURL(),
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let profileConfig = ModelConfiguration(
            schema: profileSchema,
            url: URL.applicationSupportDirectory.appending(component: "profiles.store"),
            allowsSave: true,
            cloudKitDatabase: isRunningOnSimulator() ? .none : .private("iCloud.georgappdev.Grocy")
        )

        // Initialize profile container
        do {
            profileModelContainer = try ModelContainer(for: profileSchema, migrationPlan: .none, configurations: profileConfig)
        } catch {
            // Reset profile store if there's a migration error
            ModelContainer.resetProfileStore()

            // Try creating the container again
            do {
                profileModelContainer = try ModelContainer(for: profileSchema, configurations: profileConfig)
            } catch {
                fatalError("Failed to create profile ModelContainer after reset: \(error)")
            }
            isLoggedIn = false
        }

        func initializeMainContainer(profileContainer: ModelContainer) throws -> (ModelContainer, GrocyViewModel) {
            try ModelContainer.ensureStorePath()
            let container = try ModelContainer(for: mainSchema, configurations: mainConfig)
            // The view model writes through the same main context the views read from, so @Query and
            // modelContext.fetch in views see its saves immediately.
            let vm = GrocyViewModel(modelContext: container.mainContext, profileModelContext: profileContainer.mainContext)
            ReminderStore.shared.observeChanges(grocyVM: vm)
            #if os(iOS)
                WatchSync.shared.start(grocyVM: vm)
            #endif
            return (container, vm)
        }

        do {
            let (container, vm) = try initializeMainContainer(profileContainer: profileModelContainer)
            self.modelContainer = container
            self._grocyVM = State(initialValue: vm)
        } catch {
            // First attempt failed, try recovery
            let storeURL = sharedModelContainerURL()
            let nsError = error as NSError
            let isMigrationError = nsError.code == 134140 && nsError.domain == NSCocoaErrorDomain

            if isMigrationError {
                GrocyLogger.error(
                    "Data model migration error detected. The data model has changed and the store is incompatible. Deleting store at \(storeURL.path)"
                )
            } else {
                GrocyLogger.error("Failed to create main ModelContainer: \(error). Attempting to delete store at \(storeURL.path)")
            }

            // Delete corrupted/incompatible store files
            try? ModelContainer.deleteStore(at: storeURL)

            // Retry after cleanup with fresh directory creation
            do {
                let (container, vm) = try initializeMainContainer(profileContainer: profileModelContainer)
                self.modelContainer = container
                self._grocyVM = State(initialValue: vm)
                GrocyLogger.info("Successfully recovered main ModelContainer after store deletion")
            } catch {
                // Last resort: try once more after deleting the store again. The profile store is left alone,
                // because it's already open and holds the user's server profiles.
                GrocyLogger.error("Failed to recover main ModelContainer, retrying once more: \(error)")
                try? ModelContainer.deleteStore(at: storeURL)

                do {
                    // Try one more time with clean slate
                    let (container, vm) = try initializeMainContainer(profileContainer: profileModelContainer)
                    self.modelContainer = container
                    self._grocyVM = State(initialValue: vm)
                    GrocyLogger.info("Successfully recovered main ModelContainer on the second retry")
                } catch {
                    // Complete failure - this should not happen if the code is correct
                    fatalError("Failed to create main ModelContainer after all recovery attempts: \(error)")
                }
            }
        }

        // Siri and Shortcuts can launch the app without UI, so the intents' dependency is registered here, on every launch.
        let intentGrocyVM = _grocyVM.wrappedValue
        // AppDependencyManager.shared is declared unsafe for strict memory safety; it's only used here, at launch.
        unsafe AppDependencyManager.shared.add(dependency: intentGrocyVM)
        // The widgets' buttons and the controls run their intents in the app, maybe launched without UI.
        WidgetActionHandler.setUp(grocyVM: intentGrocyVM, deepLinkManager: deepLinkManager)

        // Do migration for old AppStorage based to profile
        let profileModelContext = profileModelContainer.mainContext
        var descriptor = FetchDescriptor<ServerProfile>()
        descriptor.fetchLimit = 0

        let numProfiles: Int = (try? profileModelContext.fetchCount(descriptor)) ?? 0
        if isLoggedIn && !isDemoModus && numProfiles == 0 && !grocyServerURL.isEmpty && !grocyAPIKey.isEmpty {
            let profile = ServerProfile(
                name: "",
                grocyServerURL: grocyServerURL,
                grocyAPIKey: grocyAPIKey,
                useHassIngress: useHassIngress,
                hassToken: hassToken
            )
            selectedServerProfileID = profile.id
            profileModelContext.insert(profile)
            do {
                try profileModelContext.save()
            } catch {
                GrocyLogger.error("Saving the migrated server profile failed. \(error)")
            }
            let vm = grocyVM
            Task {
                await vm.setLoginModus()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if onboardingNeeded {
                    OnboardingView()
                } else {
                    if !isLoggedIn {
                        NavigationStack {
                            LoginView()
                        }
                    } else {
                        ContentView()
                            .grocyFeatures()
                            .environment(deepLinkManager)
                    }
                }
            }
            // On every screen: a link opened during the login waits in the manager until the app shows its places.
            .onOpenURL { url in
                if let deepLink = GrocyDeepLink(url: url) {
                    deepLinkManager.apply(deepLink: deepLink)
                }
            }
            #if os(macOS)
                // Widget links go to the open main window instead of opening a new one.
                .handlesExternalEvents(preferring: ["grocy"], allowing: ["*"])
            #endif
        }
        .modelContainer(modelContainer)
        .modelContainer(profileModelContainer)
        .environment(grocyVM)
        .environment(\.profileModelContext, profileModelContainer.mainContext)
        .environment(\.profileModelContainer, profileModelContainer)
        .environment(\.locale, Locale(identifier: localizationKey))
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                grocyVM.applySystemLanguage()
                // Carries out what was checked off in a widget while the app couldn't take it.
                WidgetActionHandler.runQueuedActions(grocyVM: grocyVM)
                ReminderStore.shared.startPeriodicSync()
                // Finds out whether the server can be used, so an outage shows before the next list loads.
                Task {
                    await grocyVM.checkServerConnection()
                }
            case .background:
                ReminderStore.shared.stopPeriodicSync()
                #if os(iOS)
                    ReminderStore.shared.scheduleBackgroundSync()
                #endif
            default:
                break
            }
        }
        #if os(iOS)
            .backgroundTask(.appRefresh(ReminderStore.backgroundTaskIdentifier)) {
                await ReminderStore.shared.syncInBackground()
            }
        #endif
        .commands {
            SidebarCommands()
            AppCommands()
            PrintCommands()
            #if os(macOS)
                AboutCommands()
            #endif
        }
        #if os(macOS)
            Settings {
                if !onboardingNeeded, isLoggedIn {
                    withAppEnvironment(MacSettingsView())
                }
            }

            // Mac apps show their log and their information in windows of their own, not in the settings.
            // The log is in the Window menu, the information replaces the app menu's standard "About" panel (AboutCommands).
            // None of these windows come back after a restart: if macOS restores one of them, it opens only that window
            // and the main window stays hidden until it's closed.
            Window("App log", id: AppWindow.appLog) {
                withAppEnvironment(NavigationStack { LogView() })
            }
            .defaultSize(width: Sizes.macOSAuxiliaryWindowWidth, height: Sizes.macOSAuxiliaryWindowHeight)
            .restorationBehavior(.disabled)

            Window("About this app", id: AppWindow.about) {
                withAppEnvironment(NavigationStack { AboutView() })
            }
            .defaultSize(width: Sizes.macOSAuxiliaryWindowWidth, height: Sizes.macOSAuxiliaryWindowHeight)
            .windowResizability(.contentMinSize)
            .commandsRemoved()
            .restorationBehavior(.disabled)

            // Cooking runs next to the recipe and the stock, so it's a window of its own, one per recipe.
            // Only opened from a recipe, so not in the File menu.
            WindowGroup("Cooking", id: AppWindow.cooking, for: Int.self) { $recipeID in
                withAppEnvironment(RecipeCookingWindow(recipeID: recipeID))
            }
            .defaultSize(width: Constants.macOSCookingWidth, height: Constants.macOSCookingHeight)
            .windowResizability(.contentMinSize)
            .commandsRemoved()
            .restorationBehavior(.disabled)

            // The journals are looked up next to the overviews, so they're windows of their own too.
            // Only opened from an overview, product, chore or battery, so not in the File menu.
            WindowGroup("Journal", id: AppWindow.journal, for: JournalWindow.self) { $journal in
                withAppEnvironment(JournalWindowView(journal: journal ?? .stock(productID: nil)))
            }
            .defaultSize(width: Sizes.macOSJournalWindowWidth, height: Sizes.macOSJournalWindowHeight)
            .windowResizability(.contentMinSize)
            .commandsRemoved()
            .restorationBehavior(.disabled)

            // A product's overview and stock entries too: in a sheet, the entries' table would miss its toolbar.
            // Only opened from a product's menu, so not in the File menu.
            WindowGroup("Product overview", id: AppWindow.product, for: ProductWindow.self) { $page in
                if let page {
                    withAppEnvironment(ProductWindowView(page: page))
                }
            }
            .defaultSize(width: Sizes.macOSProductWindowWidth, height: Sizes.macOSProductWindowHeight)
            .windowResizability(.contentMinSize)
            .commandsRemoved()
            .restorationBehavior(.disabled)
        #endif
    }

    #if os(macOS)
        /// The data and settings every window needs, like the main window gets them from the scene.
        private func withAppEnvironment(_ content: some View) -> some View {
            content
                .grocyFeatures()
                .modelContainer(modelContainer)
                .modelContainer(profileModelContainer)
                .environment(grocyVM)
                .environment(\.profileModelContext, profileModelContainer.mainContext)
                .environment(\.profileModelContainer, profileModelContainer)
                .environment(\.locale, Locale(identifier: localizationKey))
        }
    #endif
}

extension ModelContainer {
    static func resetProfileStore() {
        let storePath = URL.applicationSupportDirectory.appending(component: "profiles.store")
        try? ModelContainer.deleteStore(at: storePath)
    }
}

func sharedModelContainerURL() -> URL {
    let appGroupID = "group.georgappdev.Grocy"
    guard let sharedContainerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
        let errorMsg =
            "Could not access shared app group container. App Groups entitlement might not be configured correctly. Expected identifier: \(appGroupID)"
        GrocyLogger.error(errorMsg)
        fatalError(errorMsg)
    }

    let appSupportDir = sharedContainerURL.appending(component: "Library/Application Support")
    let fileManager = FileManager.default

    // Ensure Application Support directory exists
    if !fileManager.fileExists(atPath: appSupportDir.path) {
        do {
            try fileManager.createDirectory(at: appSupportDir, withIntermediateDirectories: true, attributes: nil)
            GrocyLogger.info("Created Application Support directory at \(appSupportDir.path)")
        } catch {
            GrocyLogger.error("Failed to create Application Support directory: \(error)")
        }
    }

    return appSupportDir.appending(component: "default.store")
}
