//
//  GlobalSearchView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.11.26.
//

import SwiftData
import SwiftUI

/// One search across stock, products, recipes and master data: the search tab on iPhone and iPad, and the sidebar search on the Mac.
/// Matches names, and products by an exact barcode (typed in or scanned).
struct GlobalSearchView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.grocyFeatures) private var features

    @Query private var stock: [StockElement]
    @Query(sort: \MDProduct.name) private var products: MDProducts
    @Query private var barcodes: MDProductBarcodes
    @Query(sort: \Recipe.name) private var recipes: Recipes
    @Query(sort: \MDQuantityUnit.name) private var quantityUnits: MDQuantityUnits
    @Query(sort: \MDLocation.name) private var locations: MDLocations
    @Query(sort: \MDStore.name) private var stores: MDStores
    @Query(sort: \MDProductGroup.name) private var productGroups: MDProductGroups
    @Query(sort: \MDChore.name) private var chores: MDChores
    @Query(sort: \MDTaskCategory.name) private var taskCategories: MDTaskCategories
    @Query(sort: \MDBattery.name) private var batteries: MDBatteries
    @Query(sort: \MDEquipment.name) private var equipment: MDEquipments
    // For the stock rows, which are the stock overview's.
    @Query private var shoppingList: [ShoppingListItem]
    @Query private var volatileStockList: [VolatileStock]
    @Query private var userSettingsList: GrocyUserSettingsList
    @Query private var recipeFulfilments: RecipeFulfilments

    // The rows' actions are the overviews' ones.
    @State private var stockInteractionRouter = StockInteractionNavigationRouter()
    @State private var recipeActionsRouter = RecipeActionsRouter()

    /// Owned by the search tab, which puts `.searchable` on its navigation stack (needed for the search tab's field).
    @Binding var searchText: String

    private let dataToUpdate: [ObjectEntities] = [
        .products, .product_barcodes, .recipes, .quantity_units,
        .locations, .shopping_locations, .product_groups, .chores, .task_categories,
        .batteries, .equipment, .shopping_list,
    ]
    private let additionalDataToUpdate: [AdditionalEntities] = [.stock, .volatileStock, .user_settings, .recipeFulfillments]

    private var query: String { searchText.trimmingCharacters(in: .whitespaces) }

    private func matches(_ name: String) -> Bool {
        name.localizedStandardContains(query)
    }

    private var stockResults: [StockElement] {
        stock
            .filter { matches($0.product?.name ?? "") }
            .sorted { ($0.product?.name ?? "") < ($1.product?.name ?? "") }
    }

    private var recipeResults: [Recipe] {
        recipes.filter { $0.type == .normal && matches($0.name) }
    }

    // MARK: - Master data

    /// All matching products, by name or exact barcode, also those in stock: the stock result opens the stock entries,
    /// this one the product itself.
    private var productResults: [MDProduct] {
        let barcodeProductIDs = Set(barcodes.filter { $0.barcode == query }.map(\.productID))
        return products.filter { matches($0.name) || barcodeProductIDs.contains($0.id) }
    }

    private var locationResults: MDLocations { locations.filter { matches($0.name) } }
    private var storeResults: MDStores { stores.filter { matches($0.name) } }
    private var quantityUnitResults: MDQuantityUnits { quantityUnits.filter { matches($0.name) || matches($0.namePlural) } }
    private var productGroupResults: MDProductGroups { productGroups.filter { matches($0.name) } }
    private var choreResults: MDChores { chores.filter { matches($0.name) } }
    private var taskCategoryResults: MDTaskCategories { taskCategories.filter { matches($0.name) } }
    private var batteryResults: MDBatteries { batteries.filter { matches($0.name) || matches($0.usedIn) } }
    private var equipmentResults: MDEquipments { equipment.filter { matches($0.name) } }

    /// Every result, worked out once for each update (the body checks and lists them).
    private struct Results {
        var stock: [StockElement]
        var recipes: [Recipe]
        var products: [MDProduct]
        var locations: MDLocations
        var stores: MDStores
        var quantityUnits: MDQuantityUnits
        var productGroups: MDProductGroups
        var chores: MDChores
        var taskCategories: MDTaskCategories
        var batteries: MDBatteries
        var equipment: MDEquipments

        var hasMasterData: Bool {
            !products.isEmpty || !locations.isEmpty || !stores.isEmpty || !quantityUnits.isEmpty || !productGroups.isEmpty
                || !chores.isEmpty || !taskCategories.isEmpty || !batteries.isEmpty
        }

        var isEmpty: Bool {
            stock.isEmpty && recipes.isEmpty && equipment.isEmpty && !hasMasterData
        }
    }

    private var results: Results {
        Results(
            stock: stockResults,
            recipes: recipeResults,
            products: productResults,
            locations: locationResults,
            stores: storeResults,
            quantityUnits: quantityUnitResults,
            productGroups: productGroupResults,
            chores: choreResults,
            taskCategories: taskCategoryResults,
            batteries: batteryResults,
            equipment: equipmentResults
        )
    }

    var body: some View {
        let results = query.isEmpty ? nil : self.results
        let quantityUnitsByID = Dictionary(quantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stockByProductID = Dictionary(stock.map { ($0.productID, $0) }, uniquingKeysWith: { first, _ in first })
        let fulfilmentsByRecipeID = Dictionary(recipeFulfilments.map { ($0.recipeID, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            if let results {
                if !results.stock.isEmpty {
                    // The stock overview's rows, with its context menu and swipe actions.
                    Section("Stock overview") {
                        let rowLookups = StockRowLookups(
                            quantityUnits: quantityUnits,
                            productGroups: productGroups,
                            products: products,
                            shoppingList: shoppingList,
                            volatileStock: volatileStockList.first,
                            dueDateTracking: features.dueDateTracking
                        )
                        ForEach(results.stock) { stockElement in
                            StockTableRow(stockElement: stockElement, lookups: rowLookups, userSettings: userSettingsList.first)
                        }
                    }
                }
                if !results.recipes.isEmpty {
                    Section("Recipes") {
                        ForEach(results.recipes) { recipe in
                            NavigationLink(value: RecipeInteraction.showRecipe(recipe: recipe)) {
                                RecipeRowView(recipe: recipe, fulfillment: fulfilmentsByRecipeID[recipe.id])
                            }
                            .recipeRowActions(recipe)
                        }
                    }
                }
                if !results.equipment.isEmpty {
                    Section("Equipment") {
                        ForEach(results.equipment) { item in
                            NavigationLink(value: item) {
                                ListRowLabel(item.name, systemImage: MySymbols.equipment)
                            }
                        }
                    }
                }
                if results.hasMasterData {
                    // Each entry says which kind of master data it is, since names can repeat across kinds.
                    Section("Master data") {
                        ForEach(results.products) { product in
                            NavigationLink(value: product) {
                                ListRowLabel(product.name, subtitle: "Product", systemImage: MySymbols.product)
                            }
                            // The stock overview's menu, also for a product that isn't in stock (as its "below min. stock" filter shows them).
                            .contextMenu {
                                StockTableMenuEntriesView(
                                    stockElement: stockByProductID[product.id] ?? StockElement(notInStock: product),
                                    quantityUnit: quantityUnitsByID[product.quIDStock]
                                )
                            }
                        }
                        ForEach(results.locations) { location in
                            NavigationLink(value: location) {
                                ListRowLabel(location.name, subtitle: "Location", systemImage: MySymbols.location)
                            }
                        }
                        ForEach(results.stores) { store in
                            NavigationLink(value: store) {
                                ListRowLabel(store.name, subtitle: "Store", systemImage: MySymbols.store)
                            }
                        }
                        ForEach(results.quantityUnits) { quantityUnit in
                            NavigationLink(value: quantityUnit) {
                                ListRowLabel(quantityUnit.name, subtitle: "Quantity unit", systemImage: MySymbols.quantityUnit)
                            }
                        }
                        ForEach(results.productGroups) { productGroup in
                            NavigationLink(value: productGroup) {
                                ListRowLabel(productGroup.name, subtitle: "Product group", systemImage: MySymbols.productGroup)
                            }
                        }
                        ForEach(results.chores) { chore in
                            NavigationLink(value: chore) {
                                ListRowLabel(chore.name, subtitle: "Chore", systemImage: MySymbols.chores)
                            }
                        }
                        ForEach(results.taskCategories) { taskCategory in
                            NavigationLink(value: taskCategory) {
                                ListRowLabel(taskCategory.name, subtitle: "Task category", systemImage: MySymbols.tasks)
                            }
                        }
                        ForEach(results.batteries) { battery in
                            NavigationLink(value: battery) {
                                ListRowLabel(battery.name, subtitle: "Battery", systemImage: MySymbols.batteries)
                            }
                        }
                    }
                }
            }
        }
        // Centered in the list on every platform; as list rows they'd sit at the top (on macOS also at the leading edge).
        .overlay {
            if query.isEmpty {
                ContentUnavailableView(
                    "Search",
                    systemImage: MySymbols.search,
                    description: Text("Find stock, products, recipes, equipment and master data by name or barcode.")
                )
            } else if results?.isEmpty == true {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .actionFailureAlert()
        .stockInteractionSheet(router: stockInteractionRouter)
        .recipeActions(router: recipeActionsRouter)
        .stockEntriesDestination()
        .navigationDestination(for: MDProduct.self) { product in
            MDProductFormView(existingProduct: product)
        }
        .navigationDestination(for: MDLocation.self) { MDLocationFormView(existingLocation: $0) }
        .navigationDestination(for: MDStore.self) { MDStoreFormView(existingStore: $0) }
        .navigationDestination(for: MDQuantityUnit.self) { MDQuantityUnitFormView(existingQuantityUnit: $0) }
        .navigationDestination(for: MDProductGroup.self) { MDProductGroupFormView(existingProductGroup: $0) }
        .navigationDestination(for: MDChore.self) { MDChoreFormView(existingChore: $0) }
        .navigationDestination(for: MDTaskCategory.self) { MDTaskCategoryFormView(existingTaskCategory: $0) }
        .navigationDestination(for: MDBattery.self) { MDBatteryFormView(existingBattery: $0) }
        .navigationDestination(for: MDEquipment.self) { EquipmentDetailsView(equipment: $0) }
        .task {
            await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
        }
        .refreshable {
            await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
        }
    }
}

#Preview(traits: .previewData) {
    @Previewable @State var searchText: String = ""
    NavigationStack {
        GlobalSearchView(searchText: $searchText)
    }
    .searchable(text: $searchText)
}
