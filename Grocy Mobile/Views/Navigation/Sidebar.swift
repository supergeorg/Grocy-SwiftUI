//
//  Sidebar.swift
//  Grocy Mobile (iOS)
//
//  Created by Georg Meissner on 19.09.23.
//

import SwiftData
import SwiftUI

struct Sidebar: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @Binding var selection: NavigationItem?

    @State private var isMasterDataSectionExpanded: Bool = false
    #if os(iOS)
        /// Whether the sidebar is the whole screen (compact width) instead of a column next to the detail.
        var isCollapsed: Bool = false

        @ScaledMetric(relativeTo: .largeTitle) private var logoHeight: CGFloat = Sizes.sidebarLogoHeight
    #endif

    @Environment(\.grocyFeatures) private var features
    @Query var systemConfigList: [SystemConfig]
    var systemConfig: SystemConfig? {
        systemConfigList.first
    }

    var body: some View {
        List(selection: $selection) {
            Section {
                #if os(iOS)
                    NavigationLink(value: NavigationItem.quickScan) {
                        Label("Quick Scan", systemImage: MySymbols.barcodeScan)
                    }
                #endif
                if !(systemConfig?.featureFlagStock == false) {
                    NavigationLink(value: NavigationItem.stockOverview) {
                        Label("Stock overview", systemImage: MySymbols.stockOverview)
                    }
                }
                if !(systemConfig?.featureFlagShoppinglist == false) {
                    NavigationLink(value: NavigationItem.shoppingList) {
                        Label("Shopping list", systemImage: MySymbols.shoppingList)
                    }
                }
            }

            Section {
                if !(systemConfig?.featureFlagRecipes == false) {
                    NavigationLink(value: NavigationItem.recipes) {
                        Label("Recipes", systemImage: MySymbols.recipe)
                    }

                    if systemConfig?.featureFlagRecipesMealplan != false {
                        NavigationLink(value: NavigationItem.mealPlan) {
                            Label("Meal plan", systemImage: MySymbols.mealPlan)
                        }
                    }
                }
            }

            Section {
                if !(systemConfig?.featureFlagChores == false) {
                    NavigationLink(value: NavigationItem.choresOverview) {
                        Label("Chores overview", systemImage: MySymbols.chores)
                    }
                }
                if !(systemConfig?.featureFlagTasks == false) {
                    NavigationLink(value: NavigationItem.tasks) {
                        Label("Tasks", systemImage: MySymbols.tasks)
                    }
                }
                if !(systemConfig?.featureFlagBatteries == false) {
                    NavigationLink(value: NavigationItem.batteriesOverview) {
                        Label("Batteries overview", systemImage: MySymbols.batteries)
                    }
                }
                if !(systemConfig?.featureFlagEquipment == false) {
                    NavigationLink(value: NavigationItem.equipment) {
                        Label("Equipment", systemImage: MySymbols.equipment)
                    }
                }
            }

            // The calendar, with everything due next up: its own section after equipment, as in the Grocy web app.
            if PhonePlace.calendar.isEnabled(in: systemConfig) {
                Section {
                    NavigationLink(value: NavigationItem.calendar) {
                        Label("Calendar", systemImage: MySymbols.calendar)
                    }
                }
            }

            Section {
                if !(systemConfig?.featureFlagStock == false) {
                    NavigationLink(value: NavigationItem.purchase) {
                        Label("Purchase", systemImage: MySymbols.purchase)
                    }
                    NavigationLink(value: NavigationItem.consume) {
                        Label("Consume", systemImage: MySymbols.consume)
                    }
                    if features.locationTracking {
                        NavigationLink(value: NavigationItem.transfer) {
                            Label("Transfer", systemImage: MySymbols.transfer)
                        }
                    }
                    NavigationLink(value: NavigationItem.inventory) {
                        Label("Inventory", systemImage: MySymbols.inventory)
                    }
                }
                if !(systemConfig?.featureFlagChores == false) {
                    NavigationLink(value: NavigationItem.choreTracking) {
                        Label("Chore tracking", systemImage: MySymbols.chores)
                    }
                }
                if !(systemConfig?.featureFlagBatteries == false) {
                    NavigationLink(value: NavigationItem.batteryTracking) {
                        Label("Battery tracking", systemImage: MySymbols.batteryCharge)
                    }
                }
            }

            Section(
                isExpanded: $isMasterDataSectionExpanded,
                content: {
                    NavigationLink(value: NavigationItem.mdProducts) {
                        MDCategoryRowView(categoryName: "Products", iconName: MySymbols.product, mdType: MDProduct.self)
                    }
                    if !(systemConfig?.featureFlagStock == false) {
                        NavigationLink(value: NavigationItem.mdLocations) {
                            MDCategoryRowView(categoryName: "Locations", iconName: MySymbols.location, mdType: MDLocation.self)
                        }
                        NavigationLink(value: NavigationItem.mdStores) {
                            MDCategoryRowView(categoryName: "Stores", iconName: MySymbols.store, mdType: MDStore.self)
                        }
                    }
                    NavigationLink(value: NavigationItem.mdQuantityUnits) {
                        MDCategoryRowView(categoryName: "Quantity units", iconName: MySymbols.quantityUnit, mdType: MDQuantityUnit.self)
                    }
                    NavigationLink(value: NavigationItem.mdProductGroups) {
                        MDCategoryRowView(categoryName: "Product groups", iconName: MySymbols.productGroup, mdType: MDProductGroup.self)
                    }
                    if !(systemConfig?.featureFlagChores == false) {
                        NavigationLink(value: NavigationItem.mdChores) {
                            MDCategoryRowView(categoryName: "Chores", iconName: MySymbols.chores, mdType: MDChore.self)
                        }
                    }
                    if !(systemConfig?.featureFlagBatteries == false) {
                        NavigationLink(value: NavigationItem.mdBatteries) {
                            MDCategoryRowView(categoryName: "Batteries", iconName: MySymbols.batteries, mdType: MDBattery.self)
                        }
                    }
                    if !(systemConfig?.featureFlagTasks == false) {
                        NavigationLink(value: NavigationItem.mdTaskCategories) {
                            MDCategoryRowView(categoryName: "Task categories", iconName: MySymbols.tasks, mdType: MDTaskCategory.self)
                        }
                    }
                    NavigationLink(value: NavigationItem.mdUserFields) {
                        ListRowLabel("Userfields", systemImage: MySymbols.userfields, count: grocyVM.mdUserFields.count)
                    }
                    // Userfields and user entities are only kept in memory, so they are loaded for their counts.
                    .task {
                        await grocyVM.requestData(objects: [.userfields, .userentities])
                    }
                    NavigationLink(value: NavigationItem.mdUserEntities) {
                        ListRowLabel("User entities", systemImage: MySymbols.userEntities, count: grocyVM.mdUserEntities.count)
                    }
                },
                header: {
                    Label("Master data", systemImage: MySymbols.masterData)
                }
            )

            NavigationLink(
                value: NavigationItem.userManagement,
                label: {
                    Label("User management", systemImage: MySymbols.userManagement)
                }
            )

            #if os(iOS)
                NavigationLink(value: NavigationItem.settings) {
                    Label("Settings", systemImage: MySymbols.settings)
                }
            #endif
        }
        #if os(iOS)
            .toolbar(content: {
                // Collapsed, in place of the large title, so it scrolls away with the list and the bar then shows the title.
                // A sidebar column only has an inline title, which never shows a large title item.
                ToolbarItem(
                    placement: isCollapsed ? .largeTitle : .principal,
                    content: {
                        Image("grocy-logo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: isCollapsed ? logoHeight : Sizes.navigationLogoHeight)
                            .frame(maxWidth: isCollapsed ? .infinity : nil)
                            // The large title area ends right above the list, which is too tight for a logo.
                            .padding(.bottom, isCollapsed ? Spacing.large : 0)
                            .accessibilityLabel(Text(verbatim: "Grocy"))
                            .accessibilityAddTraits(.isHeader)
                    }
                )
            })
        #endif
        #if os(macOS)
            .navigationSplitViewColumnWidth(min: 200, ideal: 200)
        #endif
        .navigationTitle("Grocy Mobile")
        #if os(iOS)
            .navigationBarTitleDisplayMode(isCollapsed ? .large : .inline)
        #endif
        .focusedSceneValue(\.sidebarSelection, $selection)
        .focusedSceneValue(\.sidebarSystemConfig, systemConfig)
        .focusedSceneValue(\.sidebarFeatures, features)
    }
}

#Preview {
    Sidebar(selection: Binding.constant(.stockOverview))
}
