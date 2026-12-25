//
//  StockJournalView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 20.11.20.
//

import SwiftData
import SwiftUI

enum StockJournalSortOption: Hashable, Sendable {
    case byProductName
    case byAmount
    case byTransactionTime
    case byTransactionType
    case byLocationName
    case byUserName
}

struct StockJournalView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) var dismiss
    @Environment(\.grocyFeatures) private var features

    @Query var mdProducts: MDProducts
    @Query var mdLocations: MDLocations
    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var grocyUsers: GrocyUsers
    /// Tells an empty journal from a search or filters without results.
    @Query(FetchDescriptor<StockJournalEntry>.any) private var anyEntry: StockJournal

    @State private var searchString: String = ""

    @State private var filteredProductID: Int?
    @State private var filteredLocationID: Int?
    @State private var filteredTransactionType: TransactionType?
    @State private var filteredUserID: Int?
    @State private var filteredDateRangeMonths: Int? = 12
    @State private var showingFilterSheet = false
    @State private var isFirstShown: Bool = true
    @State private var sortOption: StockJournalSortOption = .byTransactionTime
    @State private var sortOrder: SortOrder = .reverse
    #if os(macOS)
        @AppStorage("StockJournalView.macLayout") private var layout: TableLayout = .table
    #endif

    var stockElement: StockElement? = nil
    /// Filters the journal by this product, like `stockElement` (for a journal window, which can't take a model).
    var productID: Int? = nil
    var isPopup: Bool = false

    private var numFilters: Int {
        var filterCount = 0
        if filteredProductID != nil { filterCount += 1 }
        if filteredLocationID != nil { filterCount += 1 }
        if filteredTransactionType != nil { filterCount += 1 }
        if filteredUserID != nil { filterCount += 1 }
        if filteredDateRangeMonths != 12 { filterCount += 1 }
        return filterCount
    }

    /// The entries that match the search and the filters.
    private var journalDescriptor: FetchDescriptor<StockJournalEntry> {
        let sortDescriptor = SortDescriptor<StockJournalEntry>(\.rowCreatedTimestamp, order: .reverse)

        var predicates: [Predicate<StockJournalEntry>] = []

        // Date range predicate
        if let filteredDateRangeMonths = filteredDateRangeMonths {
            let cutoffDate = Calendar.current.date(
                byAdding: .month,
                value: -filteredDateRangeMonths,
                to: Date.now
            )!
            let stockJournalPredicate = #Predicate<StockJournalEntry> { entry in
                return entry.rowCreatedTimestamp >= cutoffDate
            }
            predicates.append(stockJournalPredicate)
        }

        // Find matching product IDs for search string
        var matchingProductIDs: [Int]? {
            let productPredicate =
                searchString.isEmpty
                ? nil
                : #Predicate<MDProduct> { product in
                    product.name.localizedStandardContains(searchString)
                }
            let productDescriptor = FetchDescriptor<MDProduct>(predicate: productPredicate)
            let matchingProducts = try? modelContext.fetch(productDescriptor)
            return matchingProducts?.map(\.id) ?? []
        }

        // Product search predicate
        if !searchString.isEmpty, let productIDs = matchingProductIDs {
            let searchPredicate = #Predicate<StockJournalEntry> { entry in
                productIDs.contains(entry.productID)
            }
            predicates.append(searchPredicate)
        }

        // Filtered product predicate
        if let productID: Int = filteredProductID {
            let productPredicate = #Predicate<StockJournalEntry> { entry in
                entry.productID == productID
            }
            predicates.append(productPredicate)
        }

        // Location predicate
        if let locationID: Int = filteredLocationID {
            let locationPredicate = #Predicate<StockJournalEntry> { entry in
                entry.locationID == locationID
            }
            predicates.append(locationPredicate)
        }

        // Transaction type predicate
        if let transactionType: TransactionType = filteredTransactionType {
            let typePredicate = #Predicate<StockJournalEntry> { entry in
                entry.transactionTypeRaw == transactionType.rawValue
            }
            predicates.append(typePredicate)
        }

        // User predicate
        if let userID: Int = filteredUserID {
            let userPredicate = #Predicate<StockJournalEntry> { entry in
                entry.userID == userID
            }
            predicates.append(userPredicate)
        }

        // Combine predicates
        let finalPredicate = predicates.reduce(nil as Predicate<StockJournalEntry>?) {
            (result: Predicate<StockJournalEntry>?, predicate: Predicate<StockJournalEntry>) in
            if let existing = result {
                return #Predicate<StockJournalEntry> {
                    existing.evaluate($0) && predicate.evaluate($0)
                }
            }
            return predicate
        }

        return FetchDescriptor<StockJournalEntry>(predicate: finalPredicate, sortBy: [sortDescriptor])
    }

    private func sorted(_ stockJournal: StockJournal) -> StockJournal {
        switch sortOption {
        case .byProductName:
            let names = Dictionary(mdProducts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            return stockJournal.sorted { fir, sec in
                let firstName = names[fir.productID] ?? ""
                let secName = names[sec.productID] ?? ""
                return sortOrder == .forward
                    ? firstName < secName
                    : firstName > secName
            }
        case .byAmount:
            return stockJournal.sorted {
                sortOrder == .forward ? $0.amount < $1.amount : $0.amount > $1.amount
            }
        case .byTransactionTime:
            return stockJournal.sorted {
                sortOrder == .forward ? $0.rowCreatedTimestamp < $1.rowCreatedTimestamp : $0.rowCreatedTimestamp > $1.rowCreatedTimestamp
            }
        case .byTransactionType:
            return stockJournal.sorted {
                sortOrder == .forward ? $0.transactionTypeRaw < $1.transactionTypeRaw : $0.transactionTypeRaw > $1.transactionTypeRaw
            }
        case .byLocationName:
            let names = Dictionary(mdLocations.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            return stockJournal.sorted { fir, sec in
                let firstName = names[fir.locationID] ?? ""
                let secName = names[sec.locationID] ?? ""
                return sortOrder == .forward
                    ? firstName < secName
                    : firstName > secName
            }
        case .byUserName:
            let names = Dictionary(grocyUsers.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
            return stockJournal.sorted { fir, sec in
                let firstName = names[fir.userID] ?? ""
                let secName = names[sec.userID] ?? ""
                return sortOrder == .forward
                    ? firstName < secName
                    : firstName > secName
            }
        }
    }

    private let dataToUpdate: [ObjectEntities] = [.stock_log, .products, .locations, .quantity_units]
    private let additionalDataToUpdate: [AdditionalEntities] = [.users]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    private func undoTransaction(stockJournalEntry: StockJournalEntry) async {
        do {
            try await grocyVM.undoBookingWithID(id: stockJournalEntry.id)
            GrocyLogger.info("Undo transaction \(stockJournalEntry.id) successful.")
            await grocyVM.requestData(objects: [.stock_log], additionalObjects: [.stock, .volatileStock])
        } catch {
            GrocyLogger.error("Undo transaction failed. \(error)")
            reportActionFailure("Couldn't undo", error)
        }
    }

    private func journalList(_ stockJournal: StockJournal) -> some View {
        let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let usersByID = Dictionary(grocyUsers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(sorted(stockJournal), id: \.id) { (journalEntry: StockJournalEntry) in
                StockJournalRowView(
                    journalEntry: journalEntry,
                    product: productsByID[journalEntry.productID],
                    location: locationsByID[journalEntry.locationID],
                    quantityUnit: productsByID[journalEntry.productID].flatMap { quantityUnitsByID[$0.quIDStock] },
                    grocyUser: usersByID[journalEntry.userID]
                )
                .swipeActions(
                    edge: .leading,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            action: {
                                Task {
                                    await undoTransaction(stockJournalEntry: journalEntry)
                                }
                            },
                            label: {
                                Label("Undo transaction", systemImage: MySymbols.undo)
                            }
                        )
                        .disabled(journalEntry.undone)
                    }
                )
            }
        }
    }

    #if os(macOS)
        /// The journal as a table, with the same filters, search and sort as the list.
        private func journalTable(_ stockJournal: StockJournal) -> some View {
            let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let usersByID = Dictionary(grocyUsers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return StockJournalTableView(
                items: sorted(stockJournal).map { entry in
                    let product = productsByID[entry.productID]
                    return StockJournalTableItem(
                        entry: entry,
                        product: product,
                        location: locationsByID[entry.locationID],
                        quantityUnit: product.flatMap { quantityUnitsByID[$0.quIDStock] },
                        user: usersByID[entry.userID]
                    )
                },
                sortOption: $sortOption,
                sortOrder: $sortOrder,
                onUndo: { entryIDs in
                    for entryID in entryIDs {
                        if let entry = stockJournal.first(where: { $0.id == entryID }) {
                            await undoTransaction(stockJournalEntry: entry)
                        }
                    }
                }
            )
            .overlay {
                if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                    ServerProblemView()
                }
            }
        }
    #endif

    @ViewBuilder
    private func journalContent(_ stockJournal: StockJournal) -> some View {
        #if os(macOS)
            if layout == .table {
                journalTable(stockJournal)
            } else {
                journalList(stockJournal)
            }
        #else
            journalList(stockJournal)
        #endif
    }

    var body: some View {
        // Queried with the current search and filters, so the journal follows every sync.
        QueryResults(journalDescriptor) { entries in
            // A group, so the list or the table gets the overlay.
            Group {
                journalContent(entries)
            }
            .overlay {
                if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                    if anyEntry.isEmpty {
                        EmptyDataView(objects: [.stock_log]) {
                            ContentUnavailableView("No transactions found.", systemImage: MySymbols.stockJournal)
                        }
                    } else if entries.isEmpty {
                        ContentUnavailableView.search
                    }
                }
            }
        }
        .navigationTitle("Stock journal")
        .actionFailureAlert()
        .toolbar {
            if isPopup {
                JournalCloseToolbarItems(dismiss: dismiss)
            }
            ToolbarItemGroup(placement: .listOptions) {
                Button(action: { showingFilterSheet = true }) {
                    Label("Filter", systemImage: MySymbols.filter)
                        .macHelp("Filter")
                }
                .badge(numFilters)
                sortGroupMenu
            }
            #if os(macOS)
                ToolbarItem(placement: .listOptions) {
                    TableLayoutPicker(layout: $layout)
                }
            #endif
            #if os(macOS)
                MacReloadToolbarItems(isShown: layout == .table) { await updateData() }
            #endif
            ToolbarItem(placement: .primaryAction) {
                // Destination-based: the journal is a sheet, a window on the Mac or pushed from the product overview.
                NavigationLink {
                    StockJournalSummaryView(productID: filteredProductID)
                } label: {
                    Label("Journal summary", systemImage: MySymbols.stockJournalSummary)
                        .macHelp("Journal summary")
                }
            }
            #if os(iOS)
                ToolbarSpacer(.flexible, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            #endif
        }
        .searchable(
            text: $searchString,
            placement: .toolbar,
        )
        .filterSheet(isPresented: $showingFilterSheet, activeFilters: numFilters) {
            StockJournalFilterView(
                filteredProductID: $filteredProductID,
                filteredTransactionType: $filteredTransactionType,
                filteredLocationID: $filteredLocationID,
                filteredUserID: $filteredUserID,
                filteredDateRangeMonths: $filteredDateRangeMonths,
            )
        } onClear: {
            filteredProductID = nil
            filteredTransactionType = nil
            filteredLocationID = nil
            filteredUserID = nil
            filteredDateRangeMonths = 12
        }
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .task {
            await updateData()
            if isFirstShown {
                filteredProductID = productID ?? stockElement?.productID
                isFirstShown = false
            }
        }
    }

    var sortGroupMenu: some View {
        Menu(
            content: {
                Picker(
                    "Sort category",
                    systemImage: MySymbols.sortCategory,
                    selection: $sortOption,
                    content: {
                        Label("Product", systemImage: MySymbols.product)
                            .labelStyle(.titleAndIcon)
                            .tag(StockJournalSortOption.byProductName)

                        Label("Amount", systemImage: MySymbols.amount)
                            .labelStyle(.titleAndIcon)
                            .tag(StockJournalSortOption.byAmount)

                        Label("Transaction time", systemImage: MySymbols.date)
                            .labelStyle(.titleAndIcon)
                            .tag(StockJournalSortOption.byTransactionTime)

                        Label("Transaction type", systemImage: MySymbols.stockJournal)
                            .labelStyle(.titleAndIcon)
                            .tag(StockJournalSortOption.byTransactionType)

                        if features.locationTracking {
                            Label("Location", systemImage: MySymbols.location)
                                .labelStyle(.titleAndIcon)
                                .tag(StockJournalSortOption.byLocationName)
                        }

                        Label("Done by", systemImage: MySymbols.user)
                            .labelStyle(.titleAndIcon)
                            .tag(StockJournalSortOption.byUserName)
                    }
                )
                #if os(iOS)
                    .pickerStyle(.menu)
                #else
                    .pickerStyle(.inline)
                #endif
                Picker(
                    "Sort order",
                    systemImage: MySymbols.sortOrder,
                    selection: $sortOrder,
                    content: {
                        Label("Ascending", systemImage: MySymbols.sortForward)
                            .labelStyle(.titleAndIcon)
                            .tag(SortOrder.forward)

                        Label("Descending", systemImage: MySymbols.sortReverse)
                            .labelStyle(.titleAndIcon)
                            .tag(SortOrder.reverse)
                    }
                )
                #if os(iOS)
                    .pickerStyle(.menu)
                #else
                    .pickerStyle(.inline)
                #endif
            },
            label: {
                Label("Sort", systemImage: MySymbols.sort)
                    .macHelp("Sort")
            }
        )
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockJournalView()
    }
}
