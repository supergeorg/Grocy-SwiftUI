//
//  StockJournalSummaryView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftData
import SwiftUI

/// One row of the stock journal summary: the total amount a user booked of a product with one transaction type.
struct StockJournalSummaryEntry: Identifiable, Hashable {
    let productID: Int
    let transactionType: TransactionType
    let userID: Int
    let amount: Double

    var id: String {
        "\(productID)-\(transactionType.rawValue)-\(userID)"
    }

    /// Sums the journal entries that aren't undone per user, product and transaction type, like Grocy's
    /// `uihelper_stock_journal_summary` view.
    static func summary(of journal: StockJournal) -> [StockJournalSummaryEntry] {
        struct Key: Hashable {
            let productID: Int
            let transactionTypeRaw: String
            let userID: Int
        }
        var amounts: [Key: Double] = [:]
        for entry in journal where !entry.undone {
            amounts[Key(productID: entry.productID, transactionTypeRaw: entry.transactionTypeRaw, userID: entry.userID), default: 0] += entry.amount
        }
        return amounts.compactMap { key, amount in
            guard let transactionType = TransactionType(rawValue: key.transactionTypeRaw) else { return nil }
            return StockJournalSummaryEntry(productID: key.productID, transactionType: transactionType, userID: key.userID, amount: amount)
        }
    }
}

/// The stock journal summary, like Grocy's: the booked amounts per product, transaction type and user.
struct StockJournalSummaryView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<StockJournalEntry> { !$0.undone }) private var stockJournal: StockJournal
    @Query private var mdProducts: MDProducts
    @Query private var mdQuantityUnits: MDQuantityUnits
    @Query(sort: \GrocyUser.displayName) private var grocyUsers: GrocyUsers

    /// Only this product, like the summary opened from a product's menu in Grocy web.
    var productID: Int? = nil
    var isPopup: Bool = false

    @State private var searchString: String = ""
    @State private var filteredTransactionType: TransactionType?
    @State private var filteredUserID: Int?
    #if os(macOS)
        @AppStorage("StockJournalSummaryView.macLayout") private var layout: TableLayout = .table
    #endif

    private let dataToUpdate: [ObjectEntities] = [.stock_log, .products, .quantity_units]
    private let additionalDataToUpdate: [AdditionalEntities] = [.users]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    private var numFilters: Int {
        (filteredTransactionType != nil ? 1 : 0) + (filteredUserID != nil ? 1 : 0)
    }

    private struct Row: Identifiable {
        let entry: StockJournalSummaryEntry
        let productName: String
        let quantityUnit: MDQuantityUnit?
        let userName: String

        var id: String { entry.id }
    }

    /// The summary rows, sorted by product like Grocy web, then by transaction type and user.
    private var rows: [Row] {
        let productsByID = Dictionary(mdProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let userNamesByID = Dictionary(grocyUsers.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
        let journal = productID.map { productID in stockJournal.filter { $0.productID == productID } } ?? stockJournal
        return StockJournalSummaryEntry.summary(of: journal)
            .filter { entry in
                (filteredTransactionType == nil || entry.transactionType == filteredTransactionType)
                    && (filteredUserID == nil || entry.userID == filteredUserID)
            }
            .map { entry in
                let product = productsByID[entry.productID]
                return Row(
                    entry: entry,
                    productName: product?.name ?? "",
                    quantityUnit: product.flatMap { quantityUnitsByID[$0.quIDStock] },
                    userName: userNamesByID[entry.userID] ?? ""
                )
            }
            .filter { searchString.isEmpty || $0.productName.localizedStandardContains(searchString) }
            .sorted { first, second in
                if first.productName != second.productName {
                    return first.productName.localizedStandardCompare(second.productName) == .orderedAscending
                }
                if first.entry.transactionType != second.entry.transactionType {
                    return first.entry.transactionType.rawValue < second.entry.transactionType.rawValue
                }
                return first.userName.localizedStandardCompare(second.userName) == .orderedAscending
            }
    }

    private func summaryList(_ rows: [Row]) -> some View {
        List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(row.productName)
                        .font(.headline)
                    Text("\(row.entry.amount.formattedAmount) \(row.quantityUnit?.getName(amount: row.entry.amount) ?? "")")
                    HStack(spacing: Spacing.small) {
                        Label {
                            Text(row.entry.transactionType.localizedName)
                        } icon: {
                            Image(systemName: MySymbols.stockJournal)
                        }
                        Label(row.userName, systemImage: MySymbols.user)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    #if os(macOS)
        /// The summary as a table, with the same filters and search as the list.
        private func summaryTable(_ rows: [Row]) -> some View {
            StockJournalSummaryTableView(
                items: rows.map { row in
                    StockJournalSummaryTableItem(
                        id: row.id,
                        productName: row.productName,
                        transactionTypeRaw: row.entry.transactionType.rawValue,
                        userName: row.userName,
                        amount: row.entry.amount,
                        quantityUnit: row.quantityUnit?.getName(amount: row.entry.amount) ?? ""
                    )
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
    private func summaryContent(_ rows: [Row]) -> some View {
        #if os(macOS)
            if layout == .table {
                summaryTable(rows)
            } else {
                summaryList(rows)
            }
        #else
            summaryList(rows)
        #endif
    }

    var body: some View {
        let rows = self.rows
        // A group, so the list or the table gets the overlay, the toolbar and the search.
        Group {
            summaryContent(rows)
        }
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 && rows.isEmpty {
                if searchString.isEmpty && numFilters == 0 {
                    ContentUnavailableView("No transactions found.", systemImage: MySymbols.stockJournal)
                } else {
                    ContentUnavailableView.search
                }
            }
        }
        .navigationTitle("Stock journal summary")
        .toolbar {
            if isPopup {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                #if os(iOS)
                    // The Close button in a group of its own, apart from the filter button next to it.
                    ToolbarSpacer(.fixed, placement: .topBarLeading)
                #endif
            }
            ToolbarItem(placement: .listOptions) {
                filterMenu
            }
            #if os(macOS)
                ToolbarItem(placement: .listOptions) {
                    TableLayoutPicker(layout: $layout)
                }
                MacReloadToolbarItems(isShown: layout == .table, separated: false) { await updateData() }
            #endif
        }
        .searchable(text: $searchString, prompt: "Search")
        .refreshable {
            await updateData()
        }
        .task {
            await updateData()
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker(
                selection: $filteredTransactionType,
                content: {
                    Text("All").tag(nil as TransactionType?)
                    ForEach(TransactionType.allCases, id: \.rawValue) { transactionType in
                        Text(transactionType.localizedName).tag(transactionType as TransactionType?)
                    }
                },
                label: {
                    Label("Transaction type", systemImage: MySymbols.stockJournal)
                }
            )
            .pickerStyle(.menu)
            Picker(
                selection: $filteredUserID,
                content: {
                    Text("All").tag(nil as Int?)
                    ForEach(grocyUsers, id: \.id) { user in
                        Text(user.displayName).tag(user.id as Int?)
                    }
                },
                label: {
                    Label("User", systemImage: MySymbols.user)
                }
            )
            .pickerStyle(.menu)
            if numFilters > 0 {
                Divider()
                Button(role: .destructive) {
                    filteredTransactionType = nil
                    filteredUserID = nil
                } label: {
                    Label("Clear filter", systemImage: MySymbols.clear)
                }
            }
        } label: {
            Label("Filter", systemImage: MySymbols.filter)
                .macHelp("Filter")
        }
        .badge(numFilters)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockJournalSummaryView()
    }
}
