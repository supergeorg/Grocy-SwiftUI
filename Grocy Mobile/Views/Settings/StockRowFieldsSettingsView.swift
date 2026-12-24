//
//  StockRowFieldsSettingsView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 02.12.26.
//

import SwiftData
import SwiftUI

/// Turns the facts of the stock overview's list rows on and off (`StockRowField`), with a preview of a row above the
/// switches that changes with them. The preview shows an example product with every fact and a placeholder picture,
/// so each switch changes something, whatever the household's stock holds.
struct StockRowFieldsSettingsView: View {
    @Environment(\.grocyFeatures) private var features
    @Environment(\.locale) private var locale

    @AppStorage(StockRowField.hiddenFieldsStorageKey) private var hiddenFieldsValue: String = ""

    @Query private var systemConfigList: [SystemConfig]
    @Query private var userSettingsList: GrocyUserSettingsList

    @Environment(GrocyViewModel.self) private var grocyVM

    private let additionalDataToUpdate: [AdditionalEntities] = [.system_config, .user_settings]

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

    var body: some View {
        Form {
            Section("Preview") {
                let example = StockRowExample(locale: locale)
                let row = StockTableRowContent(
                    stockElement: example.stockElement,
                    lookups: example.lookups,
                    userSettings: userSettingsList.first,
                    userfields: example.userfields,
                    energyUnit: systemConfigList.first?.energyUnit ?? "kcal",
                    isPreview: true
                )
                row.statusRowBackground(row.backgroundColor)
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
        .task {
            await grocyVM.requestData(additionalObjects: additionalDataToUpdate)
        }
    }
}

/// The example product of the preview: milk in the fridge, due soon, with every fact of a row set. Its objects are never
/// stored. The texts follow the app's language (`locale`), which can differ from the system's.
private struct StockRowExample {
    let stockElement: StockElement
    let lookups: StockRowLookups
    let userfields: [RowUserfieldValue]

    init(locale: Locale) {
        func text(_ resource: LocalizedStringResource) -> String {
            var resource = resource
            resource.locale = locale
            return String(localized: resource)
        }

        let productID = -1
        let parentProductID = -2
        let quantityUnit = MDQuantityUnit(id: -1, name: text("Pack"), namePlural: text("Packs"))
        let productGroup = MDProductGroup(id: -1, name: text("Refrigerated products"))
        let parentProduct = MDProduct(id: parentProductID, name: text("Dairy"))
        let product = MDProduct(
            id: productID,
            name: text("Milk"),
            mdProductDescription: text("Whole milk, \(0.035.formatted(.percent.locale(locale))) fat"),
            productGroupID: productGroup.id,
            locationID: -1,
            storeID: -1,
            quIDPurchase: quantityUnit.id,
            quIDStock: quantityUnit.id,
            quIDConsume: quantityUnit.id,
            quIDPrice: quantityUnit.id,
            minStockAmount: 2,
            parentProductID: parentProductID,
            calories: 640
        )

        let stockElement = StockElement(notInStock: product)
        stockElement.amount = 3
        stockElement.amountAggregated = 3
        stockElement.amountOpened = 1
        stockElement.value = 3.57
        stockElement.bestBeforeDate = Calendar.current.date(byAdding: .day, value: 3, to: .now)
        self.stockElement = stockElement

        let lookups = StockRowLookups()
        lookups.quantityUnitsByID = [quantityUnit.id: quantityUnit]
        lookups.productGroupsByID = [productGroup.id: productGroup]
        lookups.productsByID = [productID: product, parentProductID: parentProduct]
        lookups.productIDsOnShoppingList = [productID]
        lookups.locationNamesByID = [-1: text("Fridge")]
        lookups.storeNamesByID = [-1: text("Supermarket")]
        lookups.lastPurchasedByProductID = [
            productID: ProductLastPurchased(productID: productID, purchasedDate: Calendar.current.date(byAdding: .day, value: -4, to: .now), price: 1.19)
        ]
        lookups.averagePriceByProductID = [productID: 1.15]
        lookups.statusByProductID = [productID: .expiringSoon]
        self.lookups = lookups

        userfields = [RowUserfieldValue(id: "brand", caption: text("Brand"), value: "Grocy Farm")]
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockRowFieldsSettingsView()
    }
}
