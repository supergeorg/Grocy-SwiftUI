//
//  StockEntriesTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 27.12.26.
//

import SwiftUI

/// One entry of the stock entries table, with the values its columns show and sort by (values, not the model, which a
/// sync can delete while the table still shows it).
nonisolated struct StockEntriesTableItem: UserfieldTableRow {
    /// The entry's ID (`StockEntry.id`).
    var id: Int
    var amount: Double
    var quantityUnit: String
    var isOpened: Bool
    var openedDate: Date?
    var status: ProductStatus?
    /// Orders the status column: the most urgent first.
    var statusRank: Int
    /// `Date.neverOverdue` for entries that never expire.
    var dueDate: Date
    var locationName: String
    var storeName: String
    /// The price per price quantity unit (`priceQuantityUnit`), like Grocy web shows it.
    var price: Double?
    var priceQuantityUnit: String
    var purchasedDate: Date?
    /// When the entry was created.
    var timestamp: Date?
    var note: String
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "stock" ? id : nil
    }

    @MainActor
    init(
        entry: StockEntry,
        status: ProductStatus?,
        quantityUnit: MDQuantityUnit?,
        priceQuantityUnit: MDQuantityUnit?,
        priceFactor: Double,
        location: MDLocation?,
        store: MDStore?
    ) {
        id = entry.id
        amount = entry.amount
        self.quantityUnit = quantityUnit?.getName(amount: entry.amount) ?? ""
        isOpened = entry.stockEntryOpen
        openedDate = entry.openedDate
        self.status = status
        statusRank = status.tableRank
        dueDate = entry.bestBeforeDate
        locationName = location?.name ?? ""
        storeName = store?.name ?? ""
        price = entry.price.flatMap { $0 > 0 ? $0 * priceFactor : nil }
        self.priceQuantityUnit = priceQuantityUnit?.name ?? ""
        purchasedDate = entry.purchasedDate
        // The model's stand-in for a missing timestamp.
        timestamp = entry.rowCreatedTimestamp == .distantPast ? nil : entry.rowCreatedTimestamp
        note = entry.note
    }
}

#if os(macOS)
    /// The stock entries of a product as a table on the Mac. The visible columns and the sorted column are shared with the
    /// table of Grocy web's stock entries (`views/stockentries.blade.php`); the status column, the order and the widths stay
    /// on this Mac. The web table's product column is left out, as the page is always of one product.
    struct StockEntriesTableView: View {
        @Environment(\.grocyFeatures) private var features
        @Environment(GrocyViewModel.self) private var grocyVM
        @AppStorage("localizationKey") private var localizationKey: String = "en"

        /// Each group's entries in the order of the page's sort setting: the order as long as no column is sorted.
        var groups: [TableItemGroup<StockEntriesTableItem>]
        /// For the context menu of a row, like `stockElement` and `product`.
        var stockEntriesByID: [Int: StockEntry]
        var stockElement: StockElement
        var product: MDProduct?
        /// The entries' userfields, whose values the page loads.
        var userfields: TableUserfieldColumns
        /// The page's sort setting, which the columns the sort menu also knows share with it.
        @Binding var sortCategory: StockEntriesSortCategory
        @Binding var sortOrder: SortOrder

        @State private var selection: Set<StockEntriesTableItem.ID> = []
        /// Empty while the sort setting is untouched: Grocy web sorts by the product at first, a column this table doesn't
        /// have. A sort that's set here would replace the web's with the next change of the columns.
        @State private var tableSortOrder: [KeyPathComparator<StockEntriesTableItem>] = []
        @State private var openedEntryID: Int?
        @SceneStorage("StockEntriesTableView.columns") private var columnCustomization: TableColumnCustomization<StockEntriesTableItem>

        /// The groups with their items sorted and the values of the userfield columns.
        private var sortedGroups: [TableItemGroup<StockEntriesTableItem>] {
            let hasUserfields = !userfields.fields(grocyVM: grocyVM).isEmpty
            return groups.map { group in
                var group = group
                if hasUserfields {
                    group.items = group.items.map { userfields.filled($0, grocyVM: grocyVM) }
                }
                group.items.sort(using: tableSortOrder)
                return group
            }
        }

        var body: some View {
            Table(selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                // Two parts, because one large table is too slow to type-check.
                mainColumns
                moreColumns
                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            } rows: {
                tableRows
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: StockEntriesTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first, let stockEntry = stockEntriesByID[id] {
                    Button {
                        openedEntryID = id
                    } label: {
                        Label("Edit entry", systemImage: MySymbols.edit)
                            .labelStyle(.titleAndIcon)
                    }
                    Divider()
                    StockEntryMenuEntriesView(stockEntry: stockEntry, stockElement: stockElement, product: product)
                }
            } primaryAction: { ids in
                // A double click or Return opens the entry's form, like a click on a row of the list.
                if ids.count == 1, let id = ids.first {
                    openedEntryID = id
                }
            }
            .navigationDestination(item: $openedEntryID) { entryID in
                StockEntryFormDestinationView(entryID: entryID)
            }
            .grocyWebTableLayout(
                .stockEntries,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(3, "amount", sortedBy: \.amount)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onAppear {
                if sortCategory != .dueDate || sortOrder != .forward {
                    tableSortOrder = comparators(category: sortCategory, order: sortOrder)
                }
            }
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the page's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let category: StockEntriesSortCategory? =
                    switch first.keyPath {
                    case \StockEntriesTableItem.dueDate: .dueDate
                    case \StockEntriesTableItem.purchasedDate: .purchasedDate
                    case \StockEntriesTableItem.amount: .amount
                    case \StockEntriesTableItem.price: .price
                    case \StockEntriesTableItem.locationName: .location
                    case \StockEntriesTableItem.storeName: .store
                    default: nil
                    }
                if let category {
                    sortCategory = category
                    sortOrder = first.order
                }
            }
            .onChange(of: sortCategory) { _, newValue in
                if tableSortOrder != comparators(category: newValue, order: sortOrder) {
                    tableSortOrder = comparators(category: newValue, order: sortOrder)
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                if tableSortOrder != comparators(category: sortCategory, order: newValue) {
                    tableSortOrder = comparators(category: sortCategory, order: newValue)
                }
            }
        }

        private func comparators(category: StockEntriesSortCategory, order: SortOrder) -> [KeyPathComparator<StockEntriesTableItem>] {
            switch category {
            case .dueDate: [KeyPathComparator(\.dueDate, order: order)]
            case .purchasedDate: [KeyPathComparator(\.purchasedDate, order: order)]
            case .amount: [KeyPathComparator(\.amount, order: order)]
            case .price: [KeyPathComparator(\.price, order: order)]
            case .location: [KeyPathComparator(\.locationName, order: order)]
            case .store: [KeyPathComparator(\.storeName, order: order)]
            }
        }

        // MARK: - Rows and columns

        @TableRowBuilder<StockEntriesTableItem>
        private var tableRows: some TableRowContent<StockEntriesTableItem> {
            ForEach(sortedGroups) { group in
                if let header = group.header {
                    Section {
                        ForEach(group.items)
                    } header: {
                        header
                    }
                } else {
                    ForEach(group.items)
                }
            }
        }

        @TableColumnBuilder<StockEntriesTableItem, KeyPathComparator<StockEntriesTableItem>>
        private var mainColumns: some TableColumnContent<StockEntriesTableItem, KeyPathComparator<StockEntriesTableItem>> {
            TableColumn("Amount", value: \.amount) { item in
                amountText(item)
            }
            .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSStockTableAmountColumnIdealWidth)
            .customizationID("amount")
            .disabledCustomizationBehavior(.visibility)

            if features.dueDateTracking {
                TableColumn("Status", value: \.statusRank) { item in
                    if let status = item.status {
                        TableProductStatusCapsule(status: status)
                    }
                }
                .customizationID("status")

                TableColumn("Due date", value: \.dueDate) { item in
                    if item.dueDate == Date.neverOverdue {
                        Text("Never overdue")
                    } else {
                        TableDateText(date: item.dueDate)
                    }
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("dueDate")
            }

            if features.locationTracking {
                TableColumn("Location", value: \.locationName) { item in
                    Text(item.locationName)
                }
                .customizationID("location")
            }
        }

        @TableColumnBuilder<StockEntriesTableItem, KeyPathComparator<StockEntriesTableItem>>
        private var moreColumns: some TableColumnContent<StockEntriesTableItem, KeyPathComparator<StockEntriesTableItem>> {
            // Like Grocy web: the store belongs to the price tracking.
            if features.stockPriceTracking {
                TableColumn("Store", value: \.storeName) { item in
                    Text(item.storeName)
                }
                .customizationID("store")

                TableColumn("Price", sortUsing: KeyPathComparator(\StockEntriesTableItem.price)) { item in
                    priceText(item)
                }
                .customizationID("price")
                .alignment(.numeric)
            }

            TableColumn("Purchased date", sortUsing: KeyPathComparator(\StockEntriesTableItem.purchasedDate)) { item in
                TableDateText(date: item.purchasedDate)
            }
            .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
            .customizationID("purchasedDate")

            // Hidden at first, like in Grocy web.
            TableColumn("Timestamp", sortUsing: KeyPathComparator(\StockEntriesTableItem.timestamp)) { item in
                TableDateText(date: item.timestamp, dateOnly: false)
            }
            .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
            .customizationID("timestamp")
            .defaultVisibility(.hidden)

            TableColumn("Note", value: \.note) { item in
                Text(item.note)
                    .lineLimit(1)
                    .help(item.note)
            }
            .customizationID("note")
        }

        /// The amount and whether the entry is opened, like Grocy web's amount column, with the date like the list's rows.
        private func amountText(_ item: StockEntriesTableItem) -> some View {
            HStack(spacing: Spacing.small) {
                Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                    .fontWeight(.semibold)
                    // The amount itself is cut last when the column is narrow.
                    .layoutPriority(1)
                if features.openedTracking, item.isOpened {
                    Group {
                        if let openedDate = item.openedDate {
                            Text("\(Text("Opened")): \(formatDateAsString(openedDate, localizationKey: localizationKey) ?? "")")
                        } else {
                            Text("Opened")
                        }
                    }
                    .font(.caption)
                    .italic()
                }
            }
            .lineLimit(1)
        }

        @ViewBuilder
        private func priceText(_ item: StockEntriesTableItem) -> some View {
            if let price = item.price {
                let formattedPrice = grocyVM.getFormattedCurrency(amount: price)
                if item.priceQuantityUnit.isEmpty {
                    Text(verbatim: formattedPrice)
                } else {
                    Text("\(formattedPrice) per \(item.priceQuantityUnit)")
                }
            }
        }

        // MARK: - Grocy web's table layout

        /// The columns Grocy web's stock entries have too, without the amount column, which is always shown here. Some
        /// depend on the server's features.
        private var webColumns: [GrocyWebTableColumn<StockEntriesTableItem>] {
            var columns: [GrocyWebTableColumn<StockEntriesTableItem>] = [
                GrocyWebTableColumn(8, "purchasedDate", sortedBy: \.purchasedDate),
                GrocyWebTableColumn(10, "timestamp", sortedBy: \.timestamp),
                GrocyWebTableColumn(11, "note", sortedBy: \.note),
            ]
            columns += userfields.webColumns(grocyVM: grocyVM)
            if features.dueDateTracking {
                columns.append(GrocyWebTableColumn(4, "dueDate", sortedBy: \.dueDate))
            }
            if features.locationTracking {
                columns.append(GrocyWebTableColumn(5, "location", sortedBy: \.locationName))
            }
            if features.stockPriceTracking {
                columns.append(GrocyWebTableColumn(6, "store", sortedBy: \.storeName))
                columns.append(GrocyWebTableColumn(7, "price", sortedBy: \.price))
            }
            return columns
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortCategory = StockEntriesSortCategory.dueDate
        @Previewable @State var sortOrder = SortOrder.forward
        let quantityUnit = MDQuantityUnit(id: 1, name: "Pack", namePlural: "Packs")
        let entry = StockEntry(id: 1, productID: 1, amount: 2, purchasedDate: Date(), price: 1.49, stockEntryOpen: true, note: "From the farmers market")
        NavigationStack {
            StockEntriesTableView(
                groups: [
                    TableItemGroup(
                        id: "Pantry",
                        header: Text("Pantry"),
                        items: [
                            StockEntriesTableItem(
                                entry: entry,
                                status: .expiringSoon,
                                quantityUnit: quantityUnit,
                                priceQuantityUnit: quantityUnit,
                                priceFactor: 1,
                                location: MDLocation(id: 1, name: "Pantry"),
                                store: MDStore(id: 1, name: "Supermarket")
                            )
                        ]
                    )
                ],
                stockEntriesByID: [:],
                stockElement: StockElement(productID: 1, product: MDProduct(id: 1, name: "Cookies")),
                userfields: TableUserfieldColumns(.stockEntries),
                sortCategory: $sortCategory,
                sortOrder: $sortOrder
            )
        }
        .environment(StockInteractionNavigationRouter())
    }
#endif
