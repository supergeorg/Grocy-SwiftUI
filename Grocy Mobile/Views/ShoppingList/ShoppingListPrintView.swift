//
//  ShoppingListPrintView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import SwiftData
import SwiftUI

/// The print options of a shopping list, like Grocy's print dialog: the header, the grouping by product group and the
/// layout. They're Grocy user settings, so they're the same as in the web app. With the server's thermal printer,
/// the list can also be printed there.
struct ShoppingListPrintView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.grocyFeatures) private var features

    @Query private var mdProducts: MDProducts
    @Query private var mdProductGroups: MDProductGroups
    @Query private var mdQuantityUnits: MDQuantityUnits
    @Query private var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query private var userSettingsList: GrocyUserSettingsList

    let shoppingList: ShoppingListDescription
    let items: [ShoppingListItem]

    @State private var showsHeader: Bool = true
    @State private var groupsByProductGroup: Bool = true
    @State private var layout: ShoppingListPrintLayout = .table
    @State private var hasLoadedSettings: Bool = false

    @State private var isPrinting: Bool = false
    /// While the print is prepared (pages laid out) or sent to the thermal printer, before anything else appears.
    @State private var isPreparingPrint: Bool = false
    @State private var isSuccessful: Bool?
    @State private var errorMessage: String?

    private var userSettings: GrocyUserSettings? { userSettingsList.first }

    private func loadSettings() {
        guard !hasLoadedSettings else { return }
        showsHeader = userSettings?.shoppingListPrintShowHeader ?? true
        groupsByProductGroup = userSettings?.shoppingListPrintGroupByProductGroup ?? true
        layout = userSettings?.shoppingListPrintLayoutType.flatMap(ShoppingListPrintLayout.init(rawValue:)) ?? .table
        hasLoadedSettings = true
    }

    /// Saves a changed option as the Grocy user setting, like the web app's print dialog does.
    /// Loading the options changes them too, which isn't saved: only a value that differs from the stored one is.
    private func saveSetting<T: Codable>(_ settingKey: String, _ content: T, isChanged: Bool) {
        guard hasLoadedSettings, isChanged else { return }
        userSettings?.shoppingListPrintShowHeader = showsHeader
        userSettings?.shoppingListPrintGroupByProductGroup = groupsByProductGroup
        userSettings?.shoppingListPrintLayoutType = layout.rawValue
        Task {
            do {
                try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: content)
            } catch {
                GrocyLogger.error("Saving the print option \(settingKey) failed. \(error)")
            }
        }
    }

    private var document: ShoppingListPrintDocument {
        let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let productGroupsByID = Dictionary(mdProductGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let roundUp = userSettings?.shoppingListRoundUp ?? false
        let printItems = items.map { item in
            let product = item.productID.flatMap { productsByID[$0] }
            let amount = item.displayAmount(roundUp: roundUp, product: product, conversions: mdQuantityUnitConversions)
            let amountText: String
            if let quantityUnit = item.quID.flatMap({ quantityUnitsByID[$0] }) {
                amountText = "\(amount.formattedAmount) \(quantityUnit.getName(amount: amount))"
            } else {
                amountText = amount.formattedAmount
            }
            return ShoppingListPrintDocument.Item(
                productName: product?.name ?? "",
                note: item.note,
                amount: amountText,
                productGroup: product?.productGroupID.flatMap { productGroupsByID[$0]?.name } ?? "",
                isDone: item.done
            )
        }
        return ShoppingListPrintDocument(
            listName: shoppingList.name,
            items: printItems,
            notesHTML: shoppingList.notes ?? "",
            showsHeader: showsHeader,
            groupsByProductGroup: groupsByProductGroup,
            layout: layout,
            locale: Locale(identifier: grocyVM.localizationKey)
        )
    }

    private func printList() async {
        isPrinting = true
        isPreparingPrint = true
        defer {
            isPrinting = false
            isPreparingPrint = false
        }
        do {
            if try await HTMLPrinter.print(html: document.html(), jobName: shoppingList.name, willShowPanel: { isPreparingPrint = false }) {
                GrocyLogger.info("Printing shopping list \(shoppingList.name) was successful.")
                dismiss()
            }
        } catch {
            GrocyLogger.error("Printing shopping list \(shoppingList.name) failed. \(error)")
            errorMessage = error.localizedDescription
            isSuccessful = false
        }
    }

    private func printOnThermalPrinter() async {
        isPrinting = true
        isPreparingPrint = true
        defer {
            isPrinting = false
            isPreparingPrint = false
        }
        do {
            try await grocyVM.printShoppingListThermal(shoppingListID: shoppingList.id, printHeader: showsHeader)
            GrocyLogger.info("Printing shopping list \(shoppingList.name) on the thermal printer was successful.")
            isSuccessful = true
            dismiss()
        } catch {
            GrocyLogger.error("Printing shopping list \(shoppingList.name) on the thermal printer failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
            isSuccessful = false
        }
    }

    var body: some View {
        Form {
            if let errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }

            Section {
                MyToggle(isOn: $showsHeader, description: "Show header", icon: MySymbols.printHeader)
                MyToggle(isOn: $groupsByProductGroup, description: "Group by product group", icon: MySymbols.groupBy)
                Picker(selection: $layout) {
                    Text("Table").tag(ShoppingListPrintLayout.table)
                    Text("List").tag(ShoppingListPrintLayout.list)
                } label: {
                    // The icon in the text color, like the toggles' icons (`MyToggle`), not in the accent color.
                    Label {
                        Text("Layout")
                    } icon: {
                        Image(systemName: MySymbols.printLayout).foregroundStyle(.primary)
                    }
                }
            } footer: {
                Text("The print options are saved on the server, so they're also used when printing in the browser.")
            }

            if features.thermalPrinter {
                Section {
                    Button {
                        Task { await printOnThermalPrinter() }
                    } label: {
                        Label("Print with the thermal printer", systemImage: MySymbols.thermalPrinter)
                    }
                    .disabled(isPrinting)
                } footer: {
                    Text("Prints on the receipt printer that is connected to the Grocy server.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Print options")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                if isPreparingPrint {
                    // In place of the button, so the sheet doesn't seem frozen while the print is prepared.
                    ProgressView()
                        .accessibilityLabel("Preparing to print…")
                } else {
                    Button {
                        Task { await printList() }
                    } label: {
                        Label("Print", systemImage: MySymbols.print)
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isPrinting)
                }
            }
        }
        .onAppear(perform: loadSettings)
        .onChange(of: showsHeader) {
            saveSetting(
                "shopping_list_print_show_header",
                GrocyUserSettingsBool(value: showsHeader),
                isChanged: showsHeader != (userSettings?.shoppingListPrintShowHeader ?? true)
            )
        }
        .onChange(of: groupsByProductGroup) {
            saveSetting(
                "shopping_list_print_group_by_product_group",
                GrocyUserSettingsBool(value: groupsByProductGroup),
                isChanged: groupsByProductGroup != (userSettings?.shoppingListPrintGroupByProductGroup ?? true)
            )
        }
        .onChange(of: layout) {
            saveSetting(
                "shopping_list_print_layout_type",
                GrocyUserSettingsString(value: layout.rawValue),
                isChanged: layout.rawValue != (userSettings?.shoppingListPrintLayoutType ?? ShoppingListPrintLayout.table.rawValue)
            )
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        ShoppingListPrintView(shoppingList: ShoppingListDescription(id: 1, name: "Shopping list"), items: [])
    }
}
