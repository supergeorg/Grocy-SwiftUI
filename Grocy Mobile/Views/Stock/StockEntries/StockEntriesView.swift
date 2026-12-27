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
    @Environment(\.dismiss) private var dismiss
    @AppStorage("localizationKey") private var localizationKey: String = "en"

    /// Presents the forms and pages of the entries' menus. The page has its own, as it's pushed from many places and
    /// also shown in a sheet of the stock overview's interactions.
    @State private var stockInteractionRouter = StockInteractionNavigationRouter()

    var stockElement: StockElement
    /// Shown as a sheet, with a Close button.
    var isPopup: Bool = false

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

    @AppStorage("StockEntriesView.grouping") private var storedGrouping: StockEntriesGrouping = .none
    @AppStorage("StockEntriesView.sortCategory") private var storedSortCategory: StockEntriesSortCategory = .dueDate
    @AppStorage("StockEntriesView.sortOrder") private var storageSortOrder: StockSortOrderStorage = .forward
    /// Not saved, like Grocy web's: the next product shows all its entries.
    @State private var filteredLocationID: Int?
    @State private var showingFilterSheet = false
    #if os(macOS)
        @AppStorage("StockEntriesView.macLayout") private var layout: TableLayout = .table
    #endif

    init(stockElement: StockElement, isPopup: Bool = false) {
        self.stockElement = stockElement
        self.isPopup = isPopup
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

    private var hasFailedToLoad: Bool {
        !grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).isEmpty
    }

    // MARK: - Filter and groups

    private var numFilters: Int {
        features.locationTracking && filteredLocationID != nil ? 1 : 0
    }

    private var filteredEntries: StockEntries {
        guard features.locationTracking, let filteredLocationID else { return stockEntries }
        return stockEntries.filter { $0.locationID == filteredLocationID }
    }

    /// The saved grouping, or none while the server doesn't have what it groups by.
    private var grouping: StockEntriesGrouping {
        switch storedGrouping {
        case .dueDate where !features.dueDateTracking: .none
        case .location where !features.locationTracking: .none
        case .store where !features.stockPriceTracking: .none
        case .userfield(let name) where !rowUserfields.fields(grocyVM: grocyVM).contains(where: { $0.field.name == name }): .none
        default: storedGrouping
        }
    }

    /// The saved sort category, or the purchased date while the server doesn't have what it sorts by.
    private var sortCategory: StockEntriesSortCategory {
        switch storedSortCategory {
        case .dueDate where !features.dueDateTracking: .purchasedDate
        case .location where !features.locationTracking: .purchasedDate
        case .price where !features.stockPriceTracking, .store where !features.stockPriceTracking: .purchasedDate
        default: storedSortCategory
        }
    }

    private var sortCategoryBinding: Binding<StockEntriesSortCategory> {
        Binding(get: { sortCategory }, set: { storedSortCategory = $0 })
    }

    private var sortOrderBinding: Binding<SortOrder> {
        Binding(get: { storageSortOrder.sortOrder }, set: { storageSortOrder = StockSortOrderStorage(from: $0) })
    }

    /// The filtered entries in their groups, sorted within each, one without a header when they aren't grouped.
    private var entryGroups: [StockEntriesGroup] {
        let locationNames = Dictionary(mdLocations.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let storeNames = Dictionary(mdStores.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let entries = filteredEntries.sorted(
            by: sortCategory,
            order: storageSortOrder.sortOrder,
            locationNames: locationNames,
            storeNames: storeNames
        )
        switch grouping {
        case .none:
            return [StockEntriesGroup(id: .all, entries: entries)]
        case .dueDate:
            return StockEntriesGroup.groups(of: entries) { .init(day: $0.bestBeforeDate) }
        case .purchasedDate:
            return StockEntriesGroup.groups(of: entries) { .init(day: $0.purchasedDate) }
        case .location:
            return StockEntriesGroup.groups(of: entries) { .init(name: $0.locationID.flatMap { locationNames[$0] }) }
        case .store:
            return StockEntriesGroup.groups(of: entries) { .init(name: $0.storeID.flatMap { storeNames[$0] }) }
        case .userfield(let name):
            let fields = rowUserfields.fields(grocyVM: grocyVM).filter { $0.field.name == name }
            return StockEntriesGroup.groups(of: entries) { entry in
                .init(name: rowUserfields.rowValues(fields: fields, objectID: entry.id).first?.value)
            }
        }
    }

    private func header(of group: StockEntriesGroup) -> Text? {
        switch group.id {
        case .all: nil
        case .date(Date.neverOverdue): Text("Never overdue").bold()
        case .date(let date): Text(formatDateAsString(date, localizationKey: localizationKey) ?? "").bold()
        case .name(let name): Text(verbatim: name).bold()
        case .ungrouped: Text("Ungrouped").italic()
        }
    }

    private var filterButton: some View {
        Button(action: { showingFilterSheet = true }) {
            Label("Filter", systemImage: MySymbols.filter)
                .macHelp("Filter")
                #if os(macOS)
                    // The size of the icon and the circle of the other toolbar buttons, in the glass button style.
                    .imageScale(.large)
                    .padding(-Spacing.hairline)
                #endif
        }
        .badge(numFilters)
    }

    /// What the entries are grouped and sorted by, one menu like in the stock overview.
    private var sortMenu: some View {
        Menu {
            // Shows "None" while the saved grouping isn't available, instead of no selection.
            Picker("Group by", systemImage: MySymbols.groupBy, selection: Binding(get: { grouping }, set: { storedGrouping = $0 })) {
                Label("None", systemImage: MySymbols.stockEntries)
                    .labelStyle(.titleAndIcon)
                    .tag(StockEntriesGrouping.none)
                if features.dueDateTracking {
                    Label("Due date", systemImage: MySymbols.date)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesGrouping.dueDate)
                }
                if features.locationTracking {
                    Label("Location", systemImage: MySymbols.location)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesGrouping.location)
                }
                if features.stockPriceTracking {
                    Label("Store", systemImage: MySymbols.store)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesGrouping.store)
                }
                Label("Purchased date", systemImage: MySymbols.purchase)
                    .labelStyle(.titleAndIcon)
                    .tag(StockEntriesGrouping.purchasedDate)
                ForEach(rowUserfields.columns(grocyVM: grocyVM)) { column in
                    Label {
                        Text(verbatim: column.caption)
                    } icon: {
                        Image(systemName: MySymbols.userfields)
                    }
                    .labelStyle(.titleAndIcon)
                    .tag(StockEntriesGrouping.userfield(column.name))
                }
            }
            #if os(iOS)
                .pickerStyle(.menu)
            #else
                .pickerStyle(.inline)
            #endif

            Picker("Sort category", systemImage: MySymbols.sortCategory, selection: sortCategoryBinding) {
                if features.dueDateTracking {
                    Label("Due date", systemImage: MySymbols.date)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesSortCategory.dueDate)
                }
                Label("Purchased date", systemImage: MySymbols.purchase)
                    .labelStyle(.titleAndIcon)
                    .tag(StockEntriesSortCategory.purchasedDate)
                Label("Amount", systemImage: MySymbols.amount)
                    .labelStyle(.titleAndIcon)
                    .tag(StockEntriesSortCategory.amount)
                if features.stockPriceTracking {
                    Label("Price", systemImage: MySymbols.price)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesSortCategory.price)
                }
                if features.locationTracking {
                    Label("Location", systemImage: MySymbols.location)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesSortCategory.location)
                }
                if features.stockPriceTracking {
                    Label("Store", systemImage: MySymbols.store)
                        .labelStyle(.titleAndIcon)
                        .tag(StockEntriesSortCategory.store)
                }
            }
            #if os(iOS)
                .pickerStyle(.menu)
            #else
                .pickerStyle(.inline)
            #endif

            Picker("Sort order", systemImage: MySymbols.sortOrder, selection: sortOrderBinding) {
                Label("Ascending", systemImage: MySymbols.sortForward)
                    .labelStyle(.titleAndIcon)
                    .tag(SortOrder.forward)
                Label("Descending", systemImage: MySymbols.sortReverse)
                    .labelStyle(.titleAndIcon)
                    .tag(SortOrder.reverse)
            }
            #if os(iOS)
                .pickerStyle(.menu)
            #else
                .pickerStyle(.inline)
            #endif
        } label: {
            Label("Sort", systemImage: MySymbols.sort)
                .macHelp("Sort")
        }
    }

    // MARK: - Content

    private var entriesList: some View {
        // Looked up once for all entries, not per entry.
        let product = self.product
        let quantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDStock }) }
        let priceQuantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDPrice }) }
        let priceFactor = product.map { QuantityUnitConversionResolver.priceFactor(product: $0, conversions: mdQuantityUnitConversions) } ?? 1
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let storesByID = Dictionary(mdStores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            if hasFailedToLoad {
                ServerProblemView()
            }
            ForEach(entryGroups) { group in
                Section {
                    ForEach(group.entries, id: \.id) { stockEntry in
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
                } header: {
                    if let header = header(of: group) {
                        header
                    }
                }
            }
        }
    }

    #if os(macOS)
        /// The entries as a table, with the same groups, filter and actions as the list.
        private var entriesTable: some View {
            // Looked up once for all entries, not per entry.
            let product = self.product
            let quantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDStock }) }
            let priceQuantityUnit = product.flatMap { product in mdQuantityUnits.first(where: { $0.id == product.quIDPrice }) }
            let priceFactor = product.map { QuantityUnitConversionResolver.priceFactor(product: $0, conversions: mdQuantityUnitConversions) } ?? 1
            let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let storesByID = Dictionary(mdStores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return StockEntriesTableView(
                groups: entryGroups.map { group in
                    TableItemGroup(
                        id: group.id,
                        header: header(of: group),
                        items: group.entries.map { entry in
                            StockEntriesTableItem(
                                entry: entry,
                                status: features.dueDateTracking
                                    ? entry.dueStatus(dueType: stockElement.dueType, dueSoonDays: userSettings?.stockDueSoonDays) : nil,
                                quantityUnit: quantityUnit,
                                priceQuantityUnit: priceQuantityUnit,
                                priceFactor: priceFactor,
                                location: entry.locationID.flatMap { locationsByID[$0] },
                                store: entry.storeID.flatMap { storesByID[$0] }
                            )
                        }
                    )
                },
                stockEntriesByID: Dictionary(stockEntries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                stockElement: stockElement,
                product: product,
                userfields: rowUserfields,
                sortCategory: sortCategoryBinding,
                sortOrder: sortOrderBinding
            )
            .overlay {
                if hasFailedToLoad {
                    ServerProblemView()
                }
            }
        }
    #endif

    @ViewBuilder
    private var entriesContent: some View {
        #if os(macOS)
            if layout == .table {
                entriesTable
            } else {
                entriesList
            }
        #else
            entriesList
        #endif
    }

    var body: some View {
        // A group, so the list or the table gets the overlay.
        Group {
            entriesContent
        }
        #if os(macOS)
            .frame(minWidth: Constants.macOSStockEntriesMinWidth)
        #endif
        .overlay {
            if stockEntries.isEmpty && !hasFailedToLoad {
                EmptyDataView(objects: [.stock]) {
                    ContentUnavailableView("No matching records found", systemImage: MySymbols.stockOverview)
                }
            } else if filteredEntries.isEmpty && !hasFailedToLoad {
                // Say that the filter hides the entries, so they aren't taken for missing.
                ContentUnavailableView {
                    Label("No matching records found", systemImage: MySymbols.filter)
                } actions: {
                    Button("Clear filter") {
                        filteredLocationID = nil
                    }
                }
            }
        }
        .navigationTitle("Stock entries")
        .navigationSubtitle(stockElement.product?.name ?? product?.name ?? "")
        .actionFailureAlert()
        .toolbar {
            if isPopup {
                JournalCloseToolbarItems(dismiss: dismiss)
            }
            #if os(macOS)
                // In glass of its own: a plain button shares the Back button's, even with a `ToolbarSpacer` between them.
                if features.locationTracking {
                    ToolbarItem(placement: .listOptions) {
                        filterButton
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.extraLarge)
                            .padding(.horizontal, Spacing.xxSmall)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                ToolbarItem(placement: .listOptions) {
                    sortMenu
                }
                ToolbarItem(placement: .listOptions) {
                    TableLayoutPicker(layout: $layout)
                }
                MacReloadToolbarItems(isShown: layout == .table, separated: false) { await updateData() }
            #else
                ToolbarItemGroup(placement: .listOptions) {
                    if features.locationTracking {
                        filterButton
                    }
                    sortMenu
                }
            #endif
        }
        .filterSheet(isPresented: $showingFilterSheet, activeFilters: numFilters) {
            StockEntriesFilterView(filteredLocationID: $filteredLocationID)
        } onClear: {
            filteredLocationID = nil
        }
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
