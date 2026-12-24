//
//  ConsumeProductView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 23.11.20.
//

import SwiftData
import SwiftUI

struct ConsumeProductView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \MDProduct.name, order: .forward) var mdProducts: MDProducts
    @Query(sort: \MDQuantityUnit.id, order: .forward) var mdQuantityUnits: MDQuantityUnits
    @Query(sort: \MDQuantityUnitConversion.id, order: .forward) var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query(sort: \MDLocation.name, order: .forward) var mdLocations: MDLocations
    @Query var allStockProductEntries: StockEntries
    var stockProductEntries: StockEntries {
        allStockProductEntries.filter({ $0.productID == productID })
    }
    @Query var userSettingsList: GrocyUserSettingsList
    var userSettings: GrocyUserSettings? {
        userSettingsList.first
    }
    @Query(sort: \Recipe.name) var allRecipes: Recipes
    var recipes: Recipes {
        allRecipes.filter { $0.type == .normal }
    }

    // Child products of the selected product
    var childProducts: MDProducts {
        guard let productID else { return [] }
        return mdProducts.filter { $0.parentProductID == productID }
    }

    // All consumable products: the parent product and its children
    var consumableProducts: MDProducts {
        var products = [product].compactMap { $0 }
        products.append(contentsOf: childProducts)
        return products
    }

    // Stock entries for all consumable products
    var stockEntriesForConsumableProducts: StockEntries {
        guard let productID else { return [] }
        return allStockProductEntries.filter { entry in
            entry.productID == productID || childProducts.contains { $0.id == entry.productID }
        }
    }

    @Environment(\.dismiss) var dismiss
    @Environment(\.grocyFeatures) private var features

    @AppStorage("localizationKey") var localizationKey: String = "en"

    @State private var firstAppear: Bool = true
    @State private var actionPending: Bool = true
    @State private var isProcessingAction: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil

    var stockElement: StockElement? = nil
    var directProductToConsumeID: Int? = nil
    var productToConsumeID: Int? {
        return directProductToConsumeID ?? stockElement?.productID
    }
    var directStockEntryID: String? = nil

    var barcode: MDProductBarcode? = nil

    enum ConsumeType: Identifiable {
        case both, consume, open

        var id: Int {
            self.hashValue
        }
    }
    var consumeType: ConsumeType = .both
    var quickScan: Bool = false
    /// The choices of the earlier Quick Scan consumes, used as defaults and updated after a consume.
    var quickScanSession: QuickScanSession? = nil
    var isPopup: Bool = false

    @State private var productID: Int?
    @State private var amount: Double = 1.0
    @State private var quantityUnitID: Int?
    @State private var locationID: Int = -1
    @State private var spoiled: Bool = false
    @State private var useSpecificStockEntry: Bool = false
    @State private var stockEntryID: String?
    /// The stock entry to select (`directStockEntryID`), selected once the product's entries are loaded.
    @State private var stockEntryToSelectID: String?
    @State private var recipeID: Int?

    @State private var searchProductTerm: String = ""

    private let dataToUpdate: [ObjectEntities] = [.products, .quantity_units, .quantity_unit_conversions, .locations]
    private let additionalDataToUpdate: [AdditionalEntities] = [.user_settings, .stock]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    private func finishForm() {
        self.dismiss()
    }

    private var product: MDProduct? {
        mdProducts.first(where: { $0.id == productID })
    }
    private var currentQuantityUnit: MDQuantityUnit? {
        return mdQuantityUnits.first(where: { $0.id == quantityUnitID })
    }
    private var stockQuantityUnit: MDQuantityUnit? {
        return mdQuantityUnits.first(where: { $0.id == product?.quIDStock })
    }

    private var productName: String {
        product?.name ?? ""
    }

    /// The amount in the product's stock unit, which is what Grocy books. Conversions chain and work both ways.
    private var factoredAmount: Double {
        guard let product else { return amount }
        return QuantityUnitConversionResolver(product: product, conversions: mdQuantityUnitConversions).stockAmount(amount, in: quantityUnitID)
    }

    private var maxAmount: Double? {
        var totalAmount: Double = 0
        let childProductIDs = childProducts.map { $0.id }
        let filtEntries = allStockProductEntries.filter { entry in
            (entry.productID == productID || childProductIDs.contains(entry.productID)) && (!features.locationTracking || entry.locationID == locationID)
        }
        for filtEntry in filtEntries {
            totalAmount += filtEntry.amount
        }
        return totalAmount
    }

    private var isFormValid: Bool {
        return (productID != nil) && (amount > 0) && (quantityUnitID != nil) && (!features.locationTracking || locationID != -1)
            && !(useSpecificStockEntry && stockEntryID == nil)
            && !(useSpecificStockEntry && amount != 1.0) && !(factoredAmount > maxAmount ?? 0)
    }

    /// Determines the actual product ID for the transaction
    /// When a specific stock entry is selected from a child product, returns the child product ID
    /// Otherwise returns the selected product ID
    private var transactionProductID: Int? {
        if useSpecificStockEntry, let stockEntryID = stockEntryID {
            // Find which product owns this stock entry
            if let stockEntry = allStockProductEntries.first(where: { $0.stockID == stockEntryID }) {
                return stockEntry.productID
            }
        }
        return productID
    }

    private var stockEntriesForLocation: StockEntries {
        let entries =
            features.locationTracking && locationID != -1
            ? stockEntriesForConsumableProducts.filter { $0.locationID == locationID }
            : stockEntriesForConsumableProducts
        return entries
    }

    private func getAmountForLocation(lID: Int) -> Double {
        var maxAmount: Double = 0
        let childProductIDs = childProducts.map { $0.id }
        let filtEntries = allStockProductEntries.filter { entry in
            (entry.productID == productID || childProductIDs.contains(entry.productID)) && entry.locationID == lID
        }
        for filtEntry in filtEntries {
            maxAmount += filtEntry.amount
        }
        return maxAmount
    }

    /// The scanned barcode while it belongs to the selected product: its amount and unit are the defaults then (#257).
    private var productBarcode: MDProductBarcode? {
        guard actionPending, let barcode, barcode.productID == productID else { return nil }
        return barcode
    }

    private func resetForm() {
        productID = actionPending ? productToConsumeID : nil
        amount = productBarcode?.amount ?? userSettings?.stockDefaultConsumeAmount ?? 1.0
        quantityUnitID = actionPending ? productBarcode?.quID ?? product?.quIDStock : nil
        locationID = actionPending ? product?.defaultConsumeLocationID ?? -1 : -1
        spoiled = false
        useSpecificStockEntry = actionPending ? directStockEntryID != nil : false
        stockEntryID = actionPending ? directStockEntryID ?? nil : nil
        stockEntryToSelectID = actionPending ? directStockEntryID : nil
        recipeID = nil
        searchProductTerm = ""
    }

    /// Selects the stock entry the form was opened for (a stock entry's menu, a scanned stock entry Grocycode) and its location.
    /// Selecting the product clears the stock entry, so this runs after the product's entries are loaded.
    private func applyStockEntryToSelect() {
        guard let stockID = stockEntryToSelectID else { return }
        stockEntryToSelectID = nil
        let descriptor = FetchDescriptor<StockEntry>(predicate: #Predicate<StockEntry> { $0.stockID == stockID })
        guard let entry = try? modelContext.fetch(descriptor).first else { return }
        useSpecificStockEntry = true
        stockEntryID = stockID
        if features.locationTracking, let entryLocationID = entry.locationID {
            locationID = entryLocationID
        }
    }

    /// Uses the location of the last Quick Scan consume, when the product is in stock there.
    private func applyQuickScanSession() {
        guard features.locationTracking, consumeType != .open, !useSpecificStockEntry,
            let remembered = quickScanSession?.consumeLocationID, remembered != locationID
        else { return }
        let productIDs = Set(consumableProducts.map(\.id))
        let entries = (try? modelContext.fetch(FetchDescriptor<StockEntry>())) ?? []
        if entries.contains(where: { productIDs.contains($0.productID) && $0.locationID == remembered && $0.amount > 0 }) {
            locationID = remembered
        }
    }

    /// Grocy 4.8.0 opens only stock at the chosen location, like consuming does. Older versions ignore the location,
    /// so the app opens the location's stock entries one by one there (`OpenAtLocationPlan`).
    private var opensAtLocationEntryByEntry: Bool {
        features.locationTracking && locationID != -1 && stockEntryID == nil && !grocyVM.serverSupports(.openProductAtLocation)
    }

    /// The stock entries at the chosen location, with their amounts in the selected product's stock unit.
    private var openCandidatesAtLocation: [OpenAtLocationPlan.Candidate] {
        guard let product else { return [] }
        return stockEntriesForConsumableProducts.filter { $0.locationID == locationID }
            .map { entry in
                var amount = entry.amount
                if entry.productID != product.id, let childProduct = mdProducts.first(where: { $0.id == entry.productID }) {
                    // Grocy converts the amount to the child product's stock unit; this converts back.
                    let childAmountPerUnit = QuantityUnitConversionResolver(product: childProduct, conversions: mdQuantityUnitConversions)
                        .stockAmount(1, in: product.quIDStock)
                    if childAmountPerUnit > 0 {
                        amount = entry.amount / childAmountPerUnit
                    }
                }
                return OpenAtLocationPlan.Candidate(
                    stockEntryID: entry.stockID,
                    amount: amount,
                    bestBeforeDate: entry.bestBeforeDate,
                    purchasedDate: entry.purchasedDate,
                    isOpen: entry.stockEntryOpen
                )
            }
    }

    /// The open requests: one, or on servers before 4.8.0 with a chosen location, one per stock entry at that location.
    private func openRequests() -> [ProductOpen]? {
        guard opensAtLocationEntryByEntry else {
            return [
                ProductOpen(
                    amount: factoredAmount,
                    stockEntryID: stockEntryID,
                    allowSubproductSubstitution: true,
                    locationID: features.locationTracking && locationID != -1 ? locationID : nil
                )
            ]
        }
        let candidates = openCandidatesAtLocation
        // A small tolerance, as the amounts may have been converted between units.
        guard OpenAtLocationPlan.unopenedAmount(of: candidates) + 0.000_001 >= factoredAmount else { return nil }
        return OpenAtLocationPlan.steps(opening: factoredAmount, from: candidates)
            .map { ProductOpen(amount: $0.amount, stockEntryID: $0.stockEntryID, allowSubproductSubstitution: true) }
    }

    private func openProduct() async {
        if let transactionProductID = transactionProductID {
            guard let requests = openRequests() else {
                isSuccessful = false
                errorMessage = String(localized: "There isn't enough unopened stock at this location.")
                return
            }
            isProcessingAction = true
            isSuccessful = nil
            do {
                for openInfo in requests {
                    try await grocyVM.postStockObject(id: transactionProductID, stockModePost: .open, content: openInfo)
                }
                GrocyLogger.info("Opening successful.")
                await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
                isSuccessful = true
                if quickScan || productToConsumeID != nil {
                    finishForm()
                }
                actionPending = false
                resetForm()
            } catch {
                GrocyLogger.error("Opening failed: \(error)")
                if requests.count > 1 {
                    // Some entries may have been opened before the failure.
                    await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
                }
                isSuccessful = false
                if let apiError = error as? APIError {
                    errorMessage = apiError.displayMessage
                } else {
                    errorMessage = error.localizedDescription
                }
            }
            isProcessingAction = false
        }
    }

    private func consumeProduct() async {
        if let transactionProductID = transactionProductID {
            let consumeInfo = ProductConsume(
                amount: factoredAmount,
                transactionType: .consume,
                spoiled: spoiled,
                stockEntryID: stockEntryID,
                recipeID: recipeID,
                // Without location tracking, Grocy consumes from any location.
                locationID: features.locationTracking ? locationID : nil,
                exactAmount: nil,
                allowSubproductSubstitution: true
            )
            isProcessingAction = true
            isSuccessful = nil
            do {
                let shoppingListError = try await grocyVM.consumeProduct(id: transactionProductID, consumeInfo)
                GrocyLogger.info("Consume \(amount.formattedAmount) \(productName) successful.")
                if let shoppingListError {
                    // The consume is booked; only adding the products below min. stock failed.
                    errorMessage = (shoppingListError as? APIError)?.displayMessage ?? shoppingListError.localizedDescription
                }
                isSuccessful = shoppingListError == nil
                if features.locationTracking, locationID != -1 {
                    quickScanSession?.rememberConsume(locationID: locationID)
                }
                if quickScan || productToConsumeID != nil {
                    self.dismiss()
                }
                actionPending = false
                resetForm()
                // Last, so the form closes right away.
                await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
            } catch {
                GrocyLogger.error("Consume failed: \(error)")
                isSuccessful = false
                if let apiError = error as? APIError {
                    errorMessage = apiError.displayMessage
                } else {
                    errorMessage = error.localizedDescription
                }
            }
            isProcessingAction = false
        }
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage = errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                Section {
                    ServerProblemView(isCompact: true)
                }
            }

            ProductField(productID: $productID, description: "Product")
                .disabled(quickScan)
                .onChange(of: productID) {
                    if let productID = productID {
                        Task {
                            await grocyVM.requestStockInfo(stockModeGet: .entries, productID: productID, queries: ["include_sub_products=true"])
                            applyStockEntryToSelect()
                            applyQuickScanSession()
                        }
                        if let product = product {
                            locationID = product.defaultConsumeLocationID ?? product.locationID
                            // A scanned barcode with an amount wins over the default consume amount (#257).
                            quantityUnitID = productBarcode?.quID ?? product.quIDStock
                            amount =
                                productBarcode?.amount
                                ?? (userSettings?.stockDefaultConsumeAmountUseQuickConsumeAmount ?? false
                                    ? (product.quickConsumeAmount ?? 1.0) : Double(userSettings?.stockDefaultConsumeAmount ?? 1))
                        }
                    }
                    // Clear specific stock entry when product changes
                    stockEntryID = nil
                    useSpecificStockEntry = false
                }

            if productID != nil {

                AmountSelectionView(productID: $productID, amount: $amount, quantityUnitID: $quantityUnitID)

                // Says why "Mark as opened" stays disabled.
                if features.openedTracking, consumeType != .consume, product?.disableOpen == true {
                    Text("Can't be opened")
                        .font(.caption)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                }

                if features.locationTracking {
                    Picker(
                        selection: $locationID,
                        label: HStack {
                            Image(systemName: MySymbols.location)
                                .foregroundStyle(.primary)
                            Text("Location")
                        },
                        content: {
                            Text("")
                                .tag(-1 as Int)
                            ForEach(mdLocations, id: \.id) { location in
                                let isDisabled =
                                    useSpecificStockEntry
                                    && productID != nil
                                    && !stockEntriesForConsumableProducts.contains(where: {
                                        $0.locationID == location.id
                                    })

                                if location.id == product?.defaultConsumeLocationID {
                                    Text("\(location.name) (\(getAmountForLocation(lID: location.id).formattedAmount)) (\(Text("Default consume location")))")
                                        .tag(location.id as Int)
                                        .disabled(isDisabled)
                                } else {
                                    Text("\(location.name) (\(getAmountForLocation(lID: location.id).formattedAmount))")
                                        .tag(location.id as Int)
                                        .disabled(isDisabled)
                                }
                            }
                        }
                    )
                }

                Section("Details") {
                    if (consumeType == .consume) || (consumeType == .both) {
                        MyToggle(isOn: $spoiled, description: "Spoiled", icon: MySymbols.spoiled)
                    }

                    Picker(
                        selection: $recipeID,
                        label: Label {
                            HStack {
                                Text("Recipe")
                                FieldDescription(description: "This is for statistical purposes only")
                            }
                        } icon: {
                            Image(systemName: MySymbols.recipe)
                                .foregroundStyle(.primary)
                        },
                        content: {
                            Text("").tag(nil as Int?)
                            ForEach(recipes, id: \.id) { recipe in
                                Text(recipe.name).tag(recipe.id as Int?)
                            }
                        }
                    )

                    if productID != nil {
                        MyToggle(
                            isOn: $useSpecificStockEntry,
                            description: "Use a specific stock item",
                            descriptionInfo:
                                "The first item in this list would be picked by the default rule which is \"Opened first, then first due first, then first in first out\"",
                            icon: MySymbols.stockEntry
                        )
                        .onChange(of: useSpecificStockEntry) {
                            // Clear stockEntryID when toggling off
                            if !useSpecificStockEntry {
                                stockEntryID = nil
                            }
                        }
                    }
                }

                if useSpecificStockEntry {
                    Section("Stock entry") {
                        Picker(
                            selection: $stockEntryID,
                            label: Text("Stock entry"),
                            content: {
                                Text("").tag(nil as String?)
                                ForEach(stockEntriesForLocation, id: \.stockID) { stockProduct in
                                    VStack(alignment: .leading, spacing: Spacing.hairline) {
                                        // Show product name if entry is from a child product
                                        if childProducts.contains(where: { $0.id == stockProduct.productID }) {
                                            if let childProductName = mdProducts.first(where: { $0.id == stockProduct.productID })?.name {
                                                Text(childProductName)
                                                    .font(.title2)
                                                    .foregroundStyle(.primary)
                                            }
                                        }
                                        Text("\(Text("Amount")): \(stockProduct.amount.formattedAmount)")
                                        if !features.dueDateTracking {
                                            EmptyView()
                                        } else if stockProduct.bestBeforeDate == Date.neverOverdue {
                                            Text("Never overdue")
                                        } else {
                                            Text("Due on \(formatDateAsString(stockProduct.bestBeforeDate, localizationKey: localizationKey) ?? "?")")
                                        }
                                        if features.openedTracking {
                                            Text(stockProduct.stockEntryOpen == true ? "Opened" : "Not opened")
                                        }
                                        if !stockProduct.note.isEmpty {
                                            Text("\(Text("Note")): \(stockProduct.note)")
                                        }
                                    }
                                    .tag(stockProduct.stockID as String?)
                                }
                            }
                        )
                        .pickerStyle(.inline)
                    }
                }
            }
        }
        .navigationTitle(consumeType == .open ? "Open" : "Consume")
        .formStyle(.grouped)
        .task {
            if firstAppear {
                await updateData()
                resetForm()
                firstAppear = false
            }
        }
        .toolbar(content: {
            if isPopup {
                ToolbarItem(
                    placement: .cancellationAction,
                    content: {
                        Button(
                            role: .cancel,
                            action: {
                                finishForm()
                            }
                        )
                        .keyboardShortcut(.cancelAction)
                    }
                )
            }
            if productToConsumeID == nil {
                ToolbarItem(id: "clear", placement: .clearFormAction(inSheet: isPopup)) {
                    if !quickScan {
                        Button(
                            action: {
                                actionPending = false
                                resetForm()
                            },
                            label: {
                                Label("Clear", systemImage: MySymbols.cancel)
                                    .macHelp("Clear")
                            }
                        )
                        .keyboardShortcut("r", modifiers: [.command])
                        // Stays in place while the action runs (the confirm button shows the progress), so the bar doesn't change.
                        .disabled(isProcessingAction)
                    }
                }
            }
            #if os(macOS)
                // Apart from the actions, so clearing the form isn't clicked by mistake.
                if productToConsumeID == nil {
                    ToolbarSpacer(.fixed, placement: .formCommitAction(inSheet: isPopup))
                }
            #endif
            if features.openedTracking && ((consumeType == .open) || (consumeType == .both)) {
                ToolbarItem(id: "open", placement: .formCommitAction(inSheet: isPopup)) {
                    Button(
                        role: .confirm,
                        action: {
                            Task {
                                await openProduct()
                            }
                        },
                        label: {
                            // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                            // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                            Label("Mark as opened", systemImage: isProcessingAction ? MySymbols.progress : MySymbols.open)
                                .macHelp("Mark as opened")
                                .symbolEffect(.variableColor.iterative, isActive: isProcessingAction)
                                .labelStyle(.titleAndIcon)
                        }
                    )
                    // Grocy refuses to open products marked "Can't be opened".
                    .disabled(!isFormValid || isProcessingAction || product?.disableOpen == true)
                    .keyboardShortcut("o", modifiers: [.command])
                }
            }
            #if os(macOS)
                // Opening and consuming are separate actions, so they don't share a button group.
                if features.openedTracking && consumeType == .both {
                    ToolbarSpacer(.fixed, placement: .formCommitAction(inSheet: isPopup))
                }
            #endif
            if (consumeType == .consume) || (consumeType == .both) {
                ToolbarItem(id: "consume", placement: .formCommitAction(inSheet: isPopup)) {
                    Button(
                        role: .confirm,
                        action: {
                            Task {
                                await consumeProduct()
                            }
                        },
                        label: {
                            // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                            // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                            Label("Consume product", systemImage: isProcessingAction ? MySymbols.progress : MySymbols.consume)
                                .macHelp("Consume product")
                                .symbolEffect(.variableColor.iterative, isActive: isProcessingAction)
                                .labelStyle(.titleAndIcon)
                        }
                    )
                    .disabled(!isFormValid || isProcessingAction)
                    .keyboardShortcut("s", modifiers: [.command])
                }
            }
        })
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        ConsumeProductView()
    }
}
