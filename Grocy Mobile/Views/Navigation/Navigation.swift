//
//  Navigation.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 20.09.23.
//

import SwiftUI

/// A String raw value, so the sidebar selection can be stored for the scene.
enum NavigationItem: String, Hashable {
    case quickScan
    case stockOverview
    case shoppingList
    case calendar
    case recipes
    case mealPlan
    case choresOverview
    case tasks
    case batteriesOverview
    case equipment
    case purchase
    case consume
    case transfer
    case inventory
    case choreTracking
    case batteryTracking
    case userEntity
    case masterData
    case mdProducts
    case mdLocations
    case mdStores
    case mdQuantityUnits
    case mdProductGroups
    case mdChores
    case mdBatteries
    case mdTaskCategories
    case mdUserFields
    case mdUserEntities
    case settings
    case userManagement
}

extension NavigationItem {
    /// The sidebar item a link opens.
    init(_ destination: DeepLinkDestination) {
        switch destination {
        case .stock: self = .stockOverview
        case .shoppingList: self = .shoppingList
        case .chores: self = .choresOverview
        case .tasks: self = .tasks
        case .calendar: self = .calendar
        case .batteries: self = .batteriesOverview
        case .mealPlan: self = .mealPlan
        }
    }
}

struct Navigation: View {
    @Binding var selection: NavigationItem?

    var body: some View {
        switch selection ?? .stockOverview {
        case .quickScan:
            QuickScanModeView()
        case .stockOverview:
            StockView()
        case .shoppingList:
            ShoppingListView()
        case .calendar:
            CalendarView()
        case .recipes:
            RecipesView()
        case .mealPlan:
            MealPlanView()
        case .choresOverview:
            ChoresView()
        case .tasks:
            TasksView()
        case .batteriesOverview:
            BatteriesView()
        case .equipment:
            EquipmentView()
        case .purchase:
            PurchaseProductView()
        case .consume:
            ConsumeProductView()
        case .transfer:
            TransferProductView()
        case .inventory:
            InventoryProductView()
        case .choreTracking:
            ChoreTrackingView()
        case .batteryTracking:
            BatteryTrackingView()
        case .userEntity:
            EmptyView()
        case .masterData:
            MasterDataView()
        case .mdProducts:
            MDProductsView()
        case .mdLocations:
            MDLocationsView()
        case .mdStores:
            MDStoresView()
        case .mdQuantityUnits:
            MDQuantityUnitsView()
        case .mdProductGroups:
            MDProductGroupsView()
        case .mdChores:
            MDChoresView()
        case .mdBatteries:
            MDBatteriesView()
        case .mdTaskCategories:
            MDTaskCategoriesView()
        case .settings:
            SettingsView()
        case .userManagement:
            UserManagementView()
        case .mdUserFields:
            MDUserFieldsView()
        case .mdUserEntities:
            MDUserEntitiesView()
        }
    }
}

#Preview {
    NavigationStack {
        Navigation(selection: Binding.constant(.settings))
    }
}
