//
//  StockRowFieldsSettingsView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 02.12.26.
//

import SwiftData
import SwiftUI

/// Turns the facts of the stock overview's list rows on and off (`StockRowField`), with a preview of a row above the
/// switches that changes with them. The preview shows a product of the stock: the one with the most facts to show.
struct StockRowFieldsSettingsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.grocyFeatures) private var features

    @AppStorage(StockRowField.hiddenFieldsStorageKey) private var hiddenFieldsValue: String = ""

    @Query(filter: #Predicate<StockElement> { $0.amountAggregated > 0 }) private var stock: [StockElement]
    @Query private var mdProducts: MDProducts
    @Query private var mdProductGroups: MDProductGroups
    @Query private var mdLocations: MDLocations
    @Query private var mdStores: MDStores
    @Query private var mdQuantityUnits: MDQuantityUnits
    @Query private var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query private var shoppingList: [ShoppingListItem]
    @Query private var volatileStockList: [VolatileStock]
    @Query private var systemConfigList: [SystemConfig]
    @Query private var userSettingsList: GrocyUserSettingsList

    @State private var userfields = TableUserfieldColumns(.stockOverview)

    private let dataToUpdate: [ObjectEntities] = [
        .products, .product_groups, .locations, .shopping_locations, .quantity_units, .quantity_unit_conversions, .shopping_list,
        .products_last_purchased, .products_average_price,
    ]
    private let additionalDataToUpdate: [AdditionalEntities] = [.stock, .volatileStock, .system_config, .user_settings]

    private var fields: [StockRowField] {
        StockRowField.allCases.filter { $0.isAvailable(with: features) }
    }

    private func binding(for field: StockRowField) -> Binding<Bool> {
        Binding(
            get: { !StockRowField.hiddenFields(from: hiddenFieldsValue).contains(field) },
            set: { isShown in
                var hidden = StockRowField.hiddenFields(from: hiddenFieldsValue)
                if isShown { hidden.remove(field) } else { hidden.insert(field) }
                hiddenFieldsValue = StockRowField.encode(hiddenFields: hidden)
            }
        )
    }

    /// The same lookups as the stock overview's rows.
    private var lookups: StockRowLookups {
        var lookups = StockRowLookups(
            quantityUnits: mdQuantityUnits,
            productGroups: mdProductGroups,
            products: mdProducts,
            shoppingList: shoppingList,
            volatileStock: volatileStockList.first,
            dueDateTracking: features.dueDateTracking,
            locations: mdLocations,
            stores: mdStores
        )
        lookups.lastPurchasedByProductID = Dictionary(
            grocyVM.productsLastPurchased.map { ($0.productID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        lookups.averagePriceByProductID = Dictionary(
            grocyVM.productsAveragePrice.compactMap { average in average.price.map { (average.productID, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        lookups.quantityUnitConversions = mdQuantityUnitConversions
        return lookups
    }

    /// The product of the stock with the most facts, so each switch changes something in the preview.
    private func previewElement(lookups: StockRowLookups) -> StockElement? {
        stock.max { a, b in
            factCount(StockTableItem(stockElement: a, lookups: lookups)) < factCount(StockTableItem(stockElement: b, lookups: lookups))
        }
    }

    private func factCount(_ item: StockTableItem) -> Int {
        let facts: [Bool] = [
            item.pictureFileName != nil,
            item.dueDate != nil,
            !item.productGroup.isEmpty,
            !item.parentProduct.isEmpty,
            !item.defaultLocation.isEmpty,
            !item.defaultStore.isEmpty,
            item.minStockAmount > 0,
            item.lastPurchased != nil,
            item.value > 0,
            item.lastPrice != nil,
            item.averagePrice != nil,
            item.caloriesPerStockQU > 0,
            !item.productDescription.isEmpty,
        ]
        return facts.filter { $0 }.count
    }

    var body: some View {
        let lookups = self.lookups
        Form {
            Section("Preview") {
                if let stockElement = previewElement(lookups: lookups) {
                    StockTableRow(
                        stockElement: stockElement,
                        lookups: lookups,
                        userSettings: userSettingsList.first,
                        userfields: userfields.rowValues(fields: userfields.fields(grocyVM: grocyVM), objectID: stockElement.productID),
                        energyUnit: systemConfigList.first?.energyUnit ?? "kcal",
                        isPreview: true
                    )
                } else {
                    Text("Stock is empty.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(fields) { field in
                    // The shared toggle, so the icon has the text color like in every other settings row.
                    MyToggle(isOn: binding(for: field), description: field.title, icon: field.icon)
                }
            } footer: {
                Text("The name, the status and the amount are always shown. A fact without a value is left out.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("List row fields")
        .tableUserfieldValues($userfields, objectIDs: stock.map(\.productID))
        .task {
            await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
        }
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockRowFieldsSettingsView()
    }
}
