//
//  AppTabNavigation.swift
//  Grocy-SwiftUI (iOS)
//
//  Created by Georg Meissner on 13.11.20.
//

import SwiftData
import SwiftUI

private enum TabNavigationItem: String, Codable {
    /// The tab a link opens.
    init(_ destination: DeepLinkDestination) {
        switch destination {
        case .stock: self = .stockOverview
        case .shoppingList: self = .shoppingList
        case .chores: self = .chores
        case .tasks: self = .tasks
        case .calendar: self = .calendar
        case .batteries: self = .batteries
        case .mealPlan: self = .mealPlan
        }
    }

    case quickScanMode = "quickScanMode"
    case stockOverview = "stockOverview"
    case stockJournal = "stockJournal"
    case shoppingList = "shoppingList"
    case calendar = "due"
    case masterData = "masterData"
    case activities = "activities"
    case settings = "settings"
    case openFoodFacts = "openFoodFacts"
    case recipes = "recipes"
    case mealPlan = "mealPlan"
    case chores = "chores"
    case tasks = "tasks"
    case batteries = "batteries"
    case equipment = "equipment"
    case stockInteraction = "stockInteraction"
    case purchaseProduct = "purchaseProduct"
    case consumeProduct = "consumeProduct"
    case transferProduct = "transferProduct"
    case inventoryProduct = "inventoryProduct"
    case mdProducts = "mdProducts"
    case mdLocations = "mdLocations"
    case mdStores = "mdStores"
    case mdQuantityUnits = "mdQuantityUnits"
    case mdProductGroups = "mdProductGroups"
    case mdChores = "mdChores"
    case mdTaskCategories = "mdTaskCategories"
    case mdBatteries = "mdBatteries"
    case mdUserFields = "mdUserFields"
    case mdUserEntities = "mdUserEntities"
    case search = "search"
}

struct AppTabNavigation: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.horizontalSizeClass) var horizontalSizeClass

    /// Per window (scene): on iPad, each window keeps its own tab.
    @SceneStorage("tabSelection") private var tabSelection: TabNavigationItem = .stockOverview
    /// The paths of the tabs a deep link opens, so the link shows the place itself, not a page pushed on it.
    @State private var paths: [TabNavigationItem: NavigationPath] = [:]
    @AppStorage("appTabCustomization") private var appTabCustomization: TabViewCustomization
    @State private var searchText: String = ""

    @AppStorage("enableQuickScan") var enableQuickScan: Bool = true
    @AppStorage("enableStockOverview") var enableStockOverview: Bool = true
    @AppStorage("enableShoppingList") var enableShoppingList: Bool = true
    @AppStorage("enableRecipes") var enableRecipes: Bool = true
    @AppStorage("enableChores") var enableChores: Bool = true
    @AppStorage("enableTasks") var enableTasks: Bool = true
    @AppStorage("enableMasterData") var enableMasterData: Bool = true

    @Environment(DeepLinkManager.self) var deepLinkManager
    @Environment(\.grocyFeatures) private var features

    @Query var systemConfigList: [SystemConfig]
    var systemConfig: SystemConfig? {
        systemConfigList.first
    }

    var body: some View {
        TabView(selection: visibleSelection) {
            Tab("Quick Scan", systemImage: MySymbols.barcodeScan, value: TabNavigationItem.quickScanMode) {
                NavigationStack {
                    QuickScanModeView()
                }
            }
            .customizationID("georgappdev.Grocy.quickScanMode")
            .hidden(isHidden(.quickScanMode))

            Tab("Stock overview", systemImage: MySymbols.stockOverview, value: TabNavigationItem.stockOverview) {
                NavigationStack(path: path(for: .stockOverview)) {
                    StockView()
                }
            }
            .customizationID("georgappdev.Grocy.stockOverview")
            .hidden(isHidden(.stockOverview))

            Tab("Shopping list", systemImage: MySymbols.shoppingList, value: TabNavigationItem.shoppingList) {
                NavigationStack(path: path(for: .shoppingList)) {
                    ShoppingListView()
                }
            }
            .customizationID("georgappdev.Grocy.shoppingList")
            .hidden(isHidden(.shoppingList))

            Tab("Recipes", systemImage: MySymbols.recipe, value: TabNavigationItem.recipes) {
                NavigationStack {
                    RecipesView()
                }
            }
            .customizationID("georgappdev.Grocy.recipes")
            .hidden(isHidden(.recipes))

            // Grouped, because a tab builder takes at most 10 items.
            Group {
                Tab("Meal plan", systemImage: MySymbols.mealPlan, value: TabNavigationItem.mealPlan) {
                    NavigationStack {
                        MealPlanView()
                    }
                }
                .customizationID("georgappdev.Grocy.mealPlan")
                .hidden(isHidden(.mealPlan))
                // New tabs start in the sidebar, so the tab bar of existing users doesn't change.
                #if os(iOS)
                    .defaultVisibility(.hidden, for: .tabBar)
                #endif

                Tab("Chores overview", systemImage: MySymbols.chores, value: TabNavigationItem.chores) {
                    NavigationStack(path: path(for: .chores)) {
                        ChoresView()
                    }
                }
                .customizationID("georgappdev.Grocy.chores")
                .hidden(isHidden(.chores))

                Tab("Tasks", systemImage: MySymbols.tasks, value: TabNavigationItem.tasks) {
                    NavigationStack(path: path(for: .tasks)) {
                        TasksView()
                    }
                }
                .customizationID("georgappdev.Grocy.tasks")
                .hidden(isHidden(.tasks))

                Tab("Batteries overview", systemImage: MySymbols.batteries, value: TabNavigationItem.batteries) {
                    NavigationStack {
                        BatteriesView()
                    }
                }
                .customizationID("georgappdev.Grocy.batteries")
                .hidden(isHidden(.batteries))
                // New tabs start in the sidebar, so the tab bar of existing users doesn't change.
                #if os(iOS)
                    .defaultVisibility(.hidden, for: .tabBar)
                #endif

                Tab("Equipment", systemImage: MySymbols.equipment, value: TabNavigationItem.equipment) {
                    NavigationStack {
                        EquipmentView()
                    }
                }
                .customizationID("georgappdev.Grocy.equipment")
                .hidden(isHidden(.equipment))
                #if os(iOS)
                    .defaultVisibility(.hidden, for: .tabBar)
                #endif

                // The calendar, with everything due next up, after equipment as in the Grocy web app.
                // Its customization ID is kept from when it was the due tab, so the tab stays where people put it.
                Tab("Calendar", systemImage: MySymbols.calendar, value: TabNavigationItem.calendar) {
                    NavigationStack(path: path(for: .calendar)) {
                        CalendarView()
                    }
                }
                .customizationID("georgappdev.Grocy.due")
                .hidden(isHidden(.calendar))
                // New tabs start in the sidebar, so the tab bar of existing users doesn't change.
                #if os(iOS)
                    .defaultVisibility(.hidden, for: .tabBar)
                #endif
            }

            if horizontalSizeClass != .compact {
                TabSection(
                    "Stock interaction",
                    content: {
                        Tab("Purchase", systemImage: MySymbols.purchase, value: TabNavigationItem.purchaseProduct) {
                            NavigationStack {
                                PurchaseProductView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.purchaseProduct")

                        Tab("Consume", systemImage: MySymbols.consume, value: TabNavigationItem.consumeProduct) {
                            NavigationStack {
                                ConsumeProductView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.consumeProduct")

                        Tab("Transfer", systemImage: MySymbols.transfer, value: TabNavigationItem.transferProduct) {
                            NavigationStack {
                                TransferProductView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.transferProduct")
                        .hidden(isHidden(.transferProduct))

                        Tab("Inventory", systemImage: MySymbols.inventory, value: TabNavigationItem.inventoryProduct) {
                            NavigationStack {
                                InventoryProductView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.inventoryProduct")
                    }
                )
                .tabPlacement(.sidebarOnly)
                .customizationID("georgappdev.Grocy.stockInteraction")
                .hidden(systemConfig?.featureFlagStock == false)
            }

            if horizontalSizeClass != .compact {
                TabSection(
                    "Master data",
                    content: {
                        Tab("Products", systemImage: MySymbols.product, value: TabNavigationItem.mdProducts) {
                            NavigationStack {
                                MDProductsView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdProducts")

                        Tab("Locations", systemImage: MySymbols.location, value: TabNavigationItem.mdLocations) {
                            NavigationStack {
                                MDLocationsView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdLocations")
                        .hidden(isHidden(.mdLocations))

                        Tab("Stores", systemImage: MySymbols.store, value: TabNavigationItem.mdStores) {
                            NavigationStack {
                                MDStoresView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdStores")
                        .hidden(isHidden(.mdStores))

                        Tab("Quantity units", systemImage: MySymbols.quantityUnit, value: TabNavigationItem.mdQuantityUnits) {
                            NavigationStack {
                                MDQuantityUnitsView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdQuantityUnits")

                        Tab("Product groups", systemImage: MySymbols.productGroup, value: TabNavigationItem.mdProductGroups) {
                            NavigationStack {
                                MDProductGroupsView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdProductGroups")

                        Tab("Chores", systemImage: MySymbols.chores, value: TabNavigationItem.mdChores) {
                            NavigationStack {
                                MDChoresView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdChores")
                        .hidden(isHidden(.mdChores))

                        Tab("Task categories", systemImage: MySymbols.tasks, value: TabNavigationItem.mdTaskCategories) {
                            NavigationStack {
                                MDTaskCategoriesView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdTaskCategories")
                        .hidden(isHidden(.mdTaskCategories))

                        Tab("Batteries", systemImage: MySymbols.batteries, value: TabNavigationItem.mdBatteries) {
                            NavigationStack {
                                MDBatteriesView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdBatteries")
                        .hidden(isHidden(.mdBatteries))

                        Tab("Userfields", systemImage: MySymbols.userfields, value: TabNavigationItem.mdUserFields) {
                            NavigationStack {
                                MDUserFieldsView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdUserFields")

                        Tab("User entities", systemImage: MySymbols.userEntities, value: TabNavigationItem.mdUserEntities) {
                            NavigationStack {
                                MDUserEntitiesView()
                            }
                        }
                        .customizationID("georgappdev.Grocy.mdUserEntities")
                    }
                )
                .tabPlacement(.sidebarOnly)
                .customizationID("georgappdev.Grocy.masterDataSection")
            }

            Tab("Master data", systemImage: MySymbols.masterData, value: TabNavigationItem.masterData) {
                NavigationStack {
                    MasterDataView()
                }
            }
            .hidden(isHidden(.masterData))
            #if os(iOS)
                .defaultVisibility(.hidden, for: .sidebar)
            #endif
            .customizationID("georgappdev.Grocy.masterData")

            // Gets its own place in the tab bar and the sidebar, and turns into the search field when selected, as on iPhone.
            Tab(value: TabNavigationItem.search, role: .search) {
                NavigationStack(path: path(for: .search)) {
                    GlobalSearchView(searchText: $searchText)
                }
                .searchable(text: $searchText, prompt: "Products, recipes and more")
            }
            .customizationID("georgappdev.Grocy.search")

            #if os(iOS)
                Tab("Settings", systemImage: MySymbols.settings, value: TabNavigationItem.settings) {
                    NavigationStack {
                        SettingsView()
                    }
                }
                .customizationID("georgappdev.Grocy.settings")
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($appTabCustomization)
        .tabViewSidebarHeader(content: {
            Image("grocy-logo")
                .resizable()
                .scaledToFit()
                .accessibilityLabel(Text(verbatim: "Grocy"))
        })
        #if os(iOS)
            .tabBarMinimizeBehavior(.onScrollDown)
            // Only while the server can't be used: says so on every tab, without covering anything.
            .serverStatusAccessory(isShown: grocyVM.connectionProblem != nil)
        #endif
        .onAppear {
            Task {
                await grocyVM.requestData(additionalObjects: [.system_config])
            }
            openPendingDestination()
            openPendingQuickScan()
        }
        .onChange(of: deepLinkManager.pendingDestination) { _, _ in
            openPendingDestination()
        }
        .onChange(of: deepLinkManager.pendingQuickScan) { _, _ in
            openPendingQuickScan()
        }
    }

    /// The selected tab, or the first shown one while the selected tab is hidden: selecting a hidden tab makes UIKit
    /// raise an exception, which ended the app at every launch (#251).
    private var visibleSelection: Binding<TabNavigationItem> {
        Binding(
            get: {
                guard isHidden(tabSelection) else { return tabSelection }
                let places: [TabNavigationItem] = [.stockOverview, .shoppingList, .recipes, .calendar]
                return places.first { !isHidden($0) } ?? .search
            },
            set: { tabSelection = $0 }
        )
    }

    /// Whether the server or the settings hide the tab.
    private func isHidden(_ tab: TabNavigationItem) -> Bool {
        let isStockDisabled = systemConfig?.featureFlagStock == false
        switch tab {
        case .quickScanMode: return !enableQuickScan
        case .stockOverview: return isStockDisabled || !enableStockOverview
        case .shoppingList: return systemConfig?.featureFlagShoppinglist == false || !enableShoppingList
        case .recipes: return systemConfig?.featureFlagRecipes == false || !enableRecipes
        case .mealPlan: return systemConfig?.featureFlagRecipes == false || systemConfig?.featureFlagRecipesMealplan == false
        case .chores: return systemConfig?.featureFlagChores == false || !enableChores
        case .tasks: return systemConfig?.featureFlagTasks == false || !enableTasks
        case .batteries, .mdBatteries: return systemConfig?.featureFlagBatteries == false
        case .equipment: return systemConfig?.featureFlagEquipment == false
        case .calendar: return !PhonePlace.calendar.isEnabled(in: systemConfig)
        case .purchaseProduct, .consumeProduct, .inventoryProduct, .mdStores: return isStockDisabled
        case .transferProduct, .mdLocations: return isStockDisabled || !features.locationTracking
        case .mdChores: return systemConfig?.featureFlagChores == false
        case .mdTaskCategories: return systemConfig?.featureFlagTasks == false
        case .masterData: return !enableMasterData
        case .stockJournal, .activities, .settings, .openFoodFacts, .stockInteraction, .mdProducts, .mdQuantityUnits, .mdProductGroups,
            .mdUserFields, .mdUserEntities, .search:
            return false
        }
    }

    private func path(for tab: TabNavigationItem) -> Binding<NavigationPath> {
        Binding(
            get: { paths[tab] ?? NavigationPath() },
            set: { paths[tab] = $0 }
        )
    }

    /// Whether the tab of a deep link is shown: the server or the settings can hide it.
    private func isVisible(_ destination: DeepLinkDestination) -> Bool {
        guard destination.place.isEnabled(in: systemConfig) else { return false }
        switch destination {
        case .stock: return enableStockOverview
        case .shoppingList: return enableShoppingList
        case .chores: return enableChores
        case .tasks: return enableTasks
        case .calendar, .batteries, .mealPlan: return true
        }
    }

    /// The Quick Scan control selects the Quick Scan tab, if it's shown.
    private func openPendingQuickScan() {
        guard deepLinkManager.takeQuickScan(), enableQuickScan else { return }
        tabSelection = .quickScanMode
    }

    private func openPendingDestination() {
        guard let destination = deepLinkManager.takeDestination() else { return }
        // A hidden tab can't be selected, so the link keeps the current tab.
        guard isVisible(destination) else { return }
        let tab = TabNavigationItem(destination)
        paths[tab] = NavigationPath()
        tabSelection = tab
    }
}

#Preview {
    AppTabNavigation()
}
