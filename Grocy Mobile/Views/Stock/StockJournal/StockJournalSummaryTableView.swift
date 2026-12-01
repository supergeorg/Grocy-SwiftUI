//
//  StockJournalSummaryTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// One row of the stock journal summary table, with the values its columns show and sort by.
nonisolated struct StockJournalSummaryTableItem: Identifiable, Sendable {
    var id: String
    var productName: String
    var transactionTypeRaw: String
    var userName: String
    var amount: Double
    var quantityUnit: String
}

#if os(macOS)
    /// The stock journal summary as a table on the Mac, with the filters and search of the list. The visible columns
    /// and the sorted column are shared with the table of Grocy web's journal summary
    /// (`views/stockjournalsummary.blade.php`); the order and the widths stay on this Mac.
    struct StockJournalSummaryTableView: View {
        var items: [StockJournalSummaryTableItem]

        @State private var selection: Set<StockJournalSummaryTableItem.ID> = []
        /// By product, like Grocy web.
        @State private var tableSortOrder = [KeyPathComparator(\StockJournalSummaryTableItem.productName)]
        @SceneStorage("StockJournalSummaryTableView.columns")
        private var columnCustomization: TableColumnCustomization<StockJournalSummaryTableItem>

        var body: some View {
            Table(items.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Product", value: \.productName) { item in
                    Text(item.productName)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("product")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Transaction type", value: \.transactionTypeRaw) { item in
                    if let transactionType = TransactionType(rawValue: item.transactionTypeRaw) {
                        Text(transactionType.localizedName)
                    }
                }
                .customizationID("transactionType")

                TableColumn("User", value: \.userName) { item in
                    Text(item.userName)
                }
                .customizationID("user")

                TableColumn("Amount", value: \.amount) { item in
                    Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                }
                .alignment(.numeric)
                .customizationID("amount")
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .grocyWebTableLayout(
                .stockJournalSummary,
                columns: [
                    GrocyWebTableColumn(2, "transactionType", sortedBy: \.transactionTypeRaw),
                    GrocyWebTableColumn(3, "user", sortedBy: \.userName),
                    GrocyWebTableColumn(4, "amount", sortedBy: \.amount),
                ],
                sortOnlyColumns: [GrocyWebTableColumn(1, "product", sortedBy: \.productName)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
        }
    }

    #Preview(traits: .previewData) {
        NavigationStack {
            StockJournalSummaryTableView(items: [])
        }
    }
#endif
