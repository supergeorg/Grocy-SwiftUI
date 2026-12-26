//
//  StockEntriesView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 01.10.21.
//

import SwiftData
import SwiftUI

struct StockEntriesView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.grocyFeatures) private var features

    /// Presents the forms and pages of the entries' menus. The page has its own, as it's pushed from many places and
    /// also shown in a sheet of the stock overview's interactions.
    @State private var stockInteractionRouter = StockInteractionNavigationRouter()

    var stockElement: StockElement

    @Query var stockEntries: StockEntries
    /// Only the shown product: all entries here are of it.
    @Query var mdProducts: MDProducts
    var product: MDProduct? {
        mdProducts.first
    }
    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var mdStores: MDStores
    @Query var mdLocations: MDLocations
    /// For the prices, which are shown per price quantity unit like on Grocy web.
    @Query var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query var userSettingsList: GrocyUserSettingsList
    var userSettings: GrocyUserSettings? {
        userSettingsList.first
    }

    /// The entries' userfields that are set to be shown in tables.
    @State private var rowUserfields = TableUserfieldColumns(.stockEntries)

    init(stockElement: StockElement) {
        self.stockElement = stockElement
        let predicate = #Predicate<StockEntry> { item in
            item.productID == stockElement.productID
        }
        let productID = stockElement.productID
        _mdProducts = Query(filter: #Predicate<MDProduct> { $0.id == productID })
        _stockEntries = Query(
            filter: predicate,
            sort: [SortDescriptor(\StockEntry.bestBeforeDate, order: .forward), SortDescriptor(\StockEntry.purchasedDate, order: .forward)]
        )
    }

    /// With the master data the rows show, as the page can be the first one that needs it (opened from the calendar).
    private let dataToUpdate: [ObjectEntities] = [.stock, .products, .quantity_units, .quantity_unit_conversions, .locations, .shopping_locations]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func consumeEntry(stockEntry: StockEntry) async {
        do {
            let consume = ProductConsume(
                amount: product?.quickConsumeAmount ?? stockEntry.amount,
                transactionType: .consume,
                spoiled: false,
                stockEntryID: stockEntry.stockID
            )
            if let shoppingListError = try await grocyVM.consumeProduct(id: stockEntry.productID, consume) {
                reportActionFailure("Consumed, but the products below min. stock couldn't be added to the shopping list", shoppingListError)
            }
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
            await updateData()
        } catch {
            GrocyLogger.error("Consume stock entry failed. \(error)")
            reportActionFailure("Couldn't consume", error)
        }
    }

    private func openEntry(stockEntry: StockEntry) async {
        do {
            try await grocyVM.postStockObject(
                id: stockEntry.productID,
                stockModePost: .open,
                content: ProductOpen(
                    amount: product?.quickOpenAmount ?? stockEntry.amount,
                    stockEntryID: stockEntry.stockID,
                )
            )
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
            await updateData()
        } catch {
            GrocyLogger.error("Open stock entry failed. \(error)")
            reportActionFailure("Couldn't open", error)
        }
    }

    var body: some View {
        // Looked up once for all entries, not per entry.
        let product = self.product
        let quantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDStock }) }
        let priceQuantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDPrice }) }
        let priceFactor = product.map { QuantityUnitConversionResolver.priceFactor(product: $0, conversions: mdQuantityUnitConversions) } ?? 1
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let storesByID = Dictionary(mdStores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(stockEntries, id: \.id) { stockEntry in
                StockEntryRowView(
                    stockEntry: stockEntry,
                    stockElement: stockElement,
                    quantityUnit: quantityUnit,
                    priceQuantityUnit: priceQuantityUnit,
                    priceFactor: priceFactor,
                    location: stockEntry.locationID.flatMap { locationsByID[$0] },
                    store: stockEntry.storeID.flatMap { storesByID[$0] },
                    userSettings: userSettings,
                    userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: stockEntry.id)
                )
                .contextMenu {
                    StockEntryMenuEntriesView(stockEntry: stockEntry, stockElement: stockElement, product: product)
                }
                .swipeActions(
                    edge: .leading,
                    allowsFullSwipe: true,
                    content: {
                        if features.openedTracking {
                            Button(
                                action: {
                                    Task {
                                        await openEntry(stockEntry: stockEntry)
                                    }
                                },
                                label: {
                                    Label("Open", systemImage: MySymbols.open)
                                }
                            )
                            .tint(Color(.GrocyColors.grocyBlue))
                            .help("Mark this stock entry as open")
                            .disabled(stockEntry.stockEntryOpen || product?.disableOpen == true)
                        }
                    }
                )
                // No full swipe: consuming needs a deliberate tap, as in the stock overview (#225).
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: false,
                    content: {
                        Button(
                            action: {
                                Task {
                                    await consumeEntry(stockEntry: stockEntry)
                                }
                            },
                            label: {
                                Label("Consume", systemImage: MySymbols.consume)
                            }
                        )
                        .tint(Color(.GrocyColors.grocyDelete))
                        .help("Consume this stock entry")
                    }
                )
            }
        }
        #if os(macOS)
            .frame(minWidth: Constants.macOSStockEntriesMinWidth)
        #endif
        .overlay {
            if stockEntries.isEmpty && grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).isEmpty {
                EmptyDataView(objects: [.stock]) {
                    ContentUnavailableView("No matching records found", systemImage: MySymbols.stockOverview)
                }
            }
        }
        .navigationTitle("Stock entries")
        .navigationSubtitle(stockElement.product?.name ?? product?.name ?? "")
        .actionFailureAlert()
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .animation(.default, value: stockEntries.count)
        .tableUserfieldValues($rowUserfields, objectIDs: stockEntries.map(\.id))
        .task {
            await updateData()
        }
        .stockInteractionSheet(router: stockInteractionRouter)
        // The forms change the stock, so the entries are reloaded when one closes.
        .onChange(of: stockInteractionRouter.presentedInteraction == nil) { _, isClosed in
            if isClosed {
                Task {
                    await updateData()
                }
            }
        }
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockEntriesView(stockElement: StockElement(product: MDProduct(id: 4)))
    }
}
