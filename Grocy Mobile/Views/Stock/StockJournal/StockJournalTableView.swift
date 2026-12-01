//
//  StockJournalTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// One transaction of the stock journal table, with the values its columns show and sort by (values, not the model,
/// which a sync can delete while the table still shows it).
nonisolated struct StockJournalTableItem: Identifiable, Sendable {
    /// The journal entry's ID, which undoing the transaction needs.
    var id: Int
    var productName: String
    var amount: Double
    var quantityUnit: String
    var transactionTime: Date
    var transactionTypeRaw: String
    var locationName: String
    var userName: String
    var note: String
    var undone: Bool
    var undoneTime: Date?

    @MainActor
    init(entry: StockJournalEntry, product: MDProduct?, location: MDLocation?, quantityUnit: MDQuantityUnit?, user: GrocyUser?) {
        id = entry.id
        productName = product?.name ?? ""
        amount = entry.amount
        self.quantityUnit = quantityUnit?.getName(amount: entry.amount) ?? ""
        transactionTime = entry.rowCreatedTimestamp
        transactionTypeRaw = entry.transactionTypeRaw
        locationName = location?.name ?? ""
        userName = user?.displayName ?? ""
        note = entry.note ?? ""
        undone = entry.undone
        undoneTime = entry.undoneTimestamp.flatMap { getDateFromTimestamp($0) }
    }
}

#if os(macOS)
    /// The stock journal as a table on the Mac, with the filters and search of the list. The visible columns and the
    /// sorted column are shared with the table of Grocy web's stock journal (`views/stockjournal.blade.php`); the
    /// order and the widths stay on this Mac.
    struct StockJournalTableView: View {
        var items: [StockJournalTableItem]
        /// The journal's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: StockJournalSortOption
        @Binding var sortOrder: SortOrder
        var onUndo: (_ entryIDs: [Int]) async -> Void

        @Environment(\.grocyFeatures) private var features
        @State private var selection: Set<StockJournalTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<StockJournalTableItem>] = []
        @SceneStorage("StockJournalTableView.columns") private var columnCustomization: TableColumnCustomization<StockJournalTableItem>

        var body: some View {
            Table(items.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Product", value: \.productName) { item in
                    JournalTableNameText(name: item.productName, undone: item.undone, undoneTime: item.undoneTime)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("product")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Amount", value: \.amount) { item in
                    Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                }
                .alignment(.numeric)
                .customizationID("amount")

                TableColumn("Transaction time", value: \.transactionTime) { item in
                    TableDateText(date: item.transactionTime, dateOnly: false)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("transactionTime")

                TableColumn("Transaction type", value: \.transactionTypeRaw) { item in
                    if let transactionType = TransactionType(rawValue: item.transactionTypeRaw) {
                        Text(transactionType.localizedName)
                    }
                }
                .customizationID("transactionType")

                if features.locationTracking {
                    TableColumn("Location", value: \.locationName) { item in
                        Text(item.locationName)
                    }
                    .customizationID("location")
                }

                TableColumn("Done by", value: \.userName) { item in
                    Text(item.userName)
                }
                .customizationID("doneBy")

                TableColumn("Note", value: \.note) { item in
                    Text(item.note)
                        .lineLimit(1)
                        .help(item.note)
                }
                .customizationID("note")
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: StockJournalTableItem.ID.self) { ids in
                let undoable = items.filter { ids.contains($0.id) && !$0.undone }.map(\.id)
                if !undoable.isEmpty {
                    Button {
                        Task { await onUndo(undoable) }
                    } label: {
                        Label("Undo transaction", systemImage: MySymbols.undo)
                    }
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .grocyWebTableLayout(
                .stockJournal,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "product", sortedBy: \.productName)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the journal's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: StockJournalSortOption? =
                    switch first.keyPath {
                    case \StockJournalTableItem.productName: .byProductName
                    case \StockJournalTableItem.amount: .byAmount
                    case \StockJournalTableItem.transactionTime: .byTransactionTime
                    case \StockJournalTableItem.transactionTypeRaw: .byTransactionType
                    case \StockJournalTableItem.locationName: .byLocationName
                    case \StockJournalTableItem.userName: .byUserName
                    default: nil
                    }
                if let option {
                    sortOption = option
                    sortOrder = first.order
                }
            }
            .onChange(of: sortOption) { _, newValue in
                if tableSortOrder != comparators(option: newValue, order: sortOrder) {
                    tableSortOrder = comparators(option: newValue, order: sortOrder)
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                if tableSortOrder != comparators(option: sortOption, order: newValue) {
                    tableSortOrder = comparators(option: sortOption, order: newValue)
                }
            }
        }

        /// The columns Grocy web's stock journal has too, without the product column, which is always shown here.
        private var webColumns: [GrocyWebTableColumn<StockJournalTableItem>] {
            var columns: [GrocyWebTableColumn<StockJournalTableItem>] = [
                GrocyWebTableColumn(2, "amount", sortedBy: \.amount),
                GrocyWebTableColumn(3, "transactionTime", sortedBy: \.transactionTime),
                GrocyWebTableColumn(4, "transactionType", sortedBy: \.transactionTypeRaw),
                GrocyWebTableColumn(6, "doneBy", sortedBy: \.userName),
                GrocyWebTableColumn(7, "note", sortedBy: \.note),
            ]
            if features.locationTracking {
                columns.append(GrocyWebTableColumn(5, "location", sortedBy: \.locationName))
            }
            return columns
        }

        private func comparators(option: StockJournalSortOption, order: SortOrder) -> [KeyPathComparator<StockJournalTableItem>] {
            switch option {
            case .byProductName: [KeyPathComparator(\StockJournalTableItem.productName, order: order)]
            case .byAmount: [KeyPathComparator(\StockJournalTableItem.amount, order: order)]
            case .byTransactionTime: [KeyPathComparator(\StockJournalTableItem.transactionTime, order: order)]
            case .byTransactionType: [KeyPathComparator(\StockJournalTableItem.transactionTypeRaw, order: order)]
            case .byLocationName: [KeyPathComparator(\StockJournalTableItem.locationName, order: order)]
            case .byUserName: [KeyPathComparator(\StockJournalTableItem.userName, order: order)]
            }
        }
    }

    /// The first column of a journal table: the name, struck through when the entry is undone, like the journal's
    /// list rows. Hovering an undone entry shows when it was undone.
    struct JournalTableNameText: View {
        @AppStorage("localizationKey") private var localizationKey: String = "en"

        var name: String
        var undone: Bool
        var undoneTime: Date?

        var body: some View {
            Text(name)
                .fontWeight(.semibold)
                .strikethrough(undone)
                .foregroundStyle(undone ? .secondary : .primary)
                .help(undoneHelp)
        }

        private var undoneHelp: Text {
            guard undone else { return Text(verbatim: name) }
            let date = formatDateTimeAsString(undoneTime, localizationKey: localizationKey) ?? ""
            return Text("\(Text("Undone on")): \(date)")
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = StockJournalSortOption.byTransactionTime
        @Previewable @State var sortOrder = SortOrder.reverse
        NavigationStack {
            StockJournalTableView(items: [], sortOption: $sortOption, sortOrder: $sortOrder, onUndo: { _ in })
        }
    }
#endif
