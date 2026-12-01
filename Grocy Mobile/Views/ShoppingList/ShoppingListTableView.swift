//
//  ShoppingListTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// One item of the shopping list table, with the values its columns show and sort by. Values, not the model: a sync
/// can delete the item while the table still shows it, and reading a deleted model crashes SwiftData.
nonisolated struct ShoppingListTableItem: UserfieldTableRow {
    /// The shopping list item's ID.
    var id: Int
    /// The product's name, or the note of an item without a product.
    var name: String
    /// The note of an item with a product.
    var note: String
    var hasProduct: Bool
    var isDone: Bool
    /// Orders the done column: open items first.
    var doneRank: Int
    var isBelowStock: Bool
    var amount: Double
    var quantityUnit: String
    var productGroup: String
    var defaultStore: String
    var productID: Int?
    /// The product's last price per the item's quantity unit, and for the item's amount, like Grocy web.
    var lastPriceUnit: Double?
    var lastPriceTotal: Double?
    /// The product's barcodes, comma separated like Grocy web's `product_barcodes`.
    var barcodes: String
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        switch entity {
        case "shopping_list": id
        case "products": productID
        default: nil
        }
    }

    @MainActor
    init(
        item: ShoppingListItem,
        product: MDProduct?,
        amount: Double,
        quantityUnit: MDQuantityUnit?,
        isBelowStock: Bool,
        productGroup: String,
        defaultStore: String,
        lastPriceUnit: Double? = nil,
        barcodes: [String] = []
    ) {
        id = item.id
        productID = product?.id
        self.lastPriceUnit = lastPriceUnit
        lastPriceTotal = lastPriceUnit.map { $0 * amount }
        self.barcodes = barcodes.joined(separator: ", ")
        name = product?.name ?? item.note
        note = product != nil ? item.note : ""
        hasProduct = product != nil
        isDone = item.done
        doneRank = item.done ? 1 : 0
        self.isBelowStock = isBelowStock
        self.amount = amount
        self.quantityUnit = quantityUnit?.getName(amount: amount) ?? ""
        self.productGroup = productGroup
        self.defaultStore = defaultStore
    }
}

#if os(macOS)
    /// The shopping list as a table on the Mac (experimental), with the groups, filters and search of the list.
    /// The visible columns and the sorted column are shared with the table of Grocy web's shopping list
    /// (`views/shoppinglist.blade.php`); the done column, the order and the widths stay on this Mac.
    struct ShoppingListTableView: View {
        @Environment(ShoppingListInteractionNavigationRouter.self) private var shoppingListInteractionRouter

        var groups: [TableItemGroup<ShoppingListTableItem>]
        /// The shopping list items by ID, for the actions of a row.
        var itemsByID: [Int: ShoppingListItem]
        var userSettings: GrocyUserSettings?
        /// The shopping list's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: ShoppingListSortOption
        @Binding var sortOrder: SortOrder
        var onToggleDone: (ShoppingListItem) async -> Void
        var onDelete: (ShoppingListItem) -> Void

        @State private var selection: Set<ShoppingListTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<ShoppingListTableItem>] = []
        @State private var openedItem: ShoppingListItem?
        @Environment(GrocyViewModel.self) private var grocyVM
        @Environment(\.grocyFeatures) private var features
        @State private var userfields = TableUserfieldColumns(.shoppingList)
        @SceneStorage("ShoppingListTableView.columns") private var columnCustomization: TableColumnCustomization<ShoppingListTableItem>

        private var sortedGroups: [TableItemGroup<ShoppingListTableItem>] {
            let userfields = self.userfields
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
                TableColumn("Done", value: \.doneRank) { item in
                    Toggle(
                        "Done",
                        isOn: Binding(
                            get: { item.isDone },
                            set: { _ in
                                if let shoppingListItem = itemsByID[item.id] {
                                    toggleDone(shoppingListItem)
                                }
                            }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                }
                .width(Sizes.macOSTableCheckboxColumnWidth)
                .customizationID("done")

                TableColumn(Text("\(Text("Product")) / \(Text("Note").italic())"), value: \.name) { item in
                    nameText(item)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("product")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Amount", value: \.amount) { item in
                    Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                        .strikethrough(item.isDone)
                        .foregroundStyle(item.isDone ? .secondary : .primary)
                }
                .customizationID("amount")

                TableColumn("Product group", value: \.productGroup) { item in
                    Text(item.productGroup)
                }
                .customizationID("productGroup")
                .defaultVisibility(.hidden)

                moreColumns
                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            } rows: {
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
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: ShoppingListTableItem.ID.self) { itemIDs in
                if itemIDs.count == 1, let itemID = itemIDs.first, let item = itemsByID[itemID] {
                    contextMenu(item)
                }
            } primaryAction: { itemIDs in
                // A double click or Return edits the item, like a click on a row of the list.
                if itemIDs.count == 1, let itemID = itemIDs.first {
                    openedItem = itemsByID[itemID]
                }
            }
            .navigationDestination(item: $openedItem) { item in
                ShoppingListEntryFormView(existingShoppingListEntry: item)
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: groups.flatMap { $0.items.map(\.id) })
            .grocyWebTableLayout(
                .shoppingList,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "product", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the list's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: ShoppingListSortOption? =
                    switch first.keyPath {
                    case \ShoppingListTableItem.name: .byName
                    case \ShoppingListTableItem.amount: .byAmount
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

        /// Hidden at first, like in Grocy web.
        @TableColumnBuilder<ShoppingListTableItem, KeyPathComparator<ShoppingListTableItem>>
        private var moreColumns: some TableColumnContent<ShoppingListTableItem, KeyPathComparator<ShoppingListTableItem>> {
            if features.stockPriceTracking {
                TableColumn("Last price (Unit)", sortUsing: KeyPathComparator(\ShoppingListTableItem.lastPriceUnit)) { item in
                    if let lastPriceUnit = item.lastPriceUnit {
                        Text(grocyVM.getFormattedCurrency(amount: lastPriceUnit))
                    }
                }
                .customizationID("lastPriceUnit")
                .alignment(.numeric)
                .defaultVisibility(.hidden)

                TableColumn("Last price (Total)", sortUsing: KeyPathComparator(\ShoppingListTableItem.lastPriceTotal)) { item in
                    if let lastPriceTotal = item.lastPriceTotal {
                        Text(grocyVM.getFormattedCurrency(amount: lastPriceTotal))
                    }
                }
                .customizationID("lastPriceTotal")
                .alignment(.numeric)
                .defaultVisibility(.hidden)

                TableColumn("Default store", value: \.defaultStore) { item in
                    Text(item.defaultStore)
                }
                .customizationID("defaultStore")
                .defaultVisibility(.hidden)
            }

            TableColumn("Barcodes", value: \.barcodes) { item in
                Text(item.barcodes)
                    .monospaced()
                    .lineLimit(1)
                    .help(item.barcodes)
            }
            .customizationID("barcodes")
            .defaultVisibility(.hidden)
        }

        /// The columns Grocy web's shopping list has too, without the product column, which is always shown here.
        private var webColumns: [GrocyWebTableColumn<ShoppingListTableItem>] {
            var columns: [GrocyWebTableColumn<ShoppingListTableItem>] = [
                GrocyWebTableColumn(2, "amount", sortedBy: \.amount),
                GrocyWebTableColumn(3, "productGroup", sortedBy: \.productGroup),
                GrocyWebTableColumn(8, "barcodes", sortedBy: \.barcodes),
            ]
            if features.stockPriceTracking {
                columns += [
                    GrocyWebTableColumn(5, "lastPriceUnit", sortedBy: \.lastPriceUnit),
                    GrocyWebTableColumn(6, "lastPriceTotal", sortedBy: \.lastPriceTotal),
                    GrocyWebTableColumn(7, "defaultStore", sortedBy: \.defaultStore),
                ]
            }
            return columns + userfields.webColumns(grocyVM: grocyVM)
        }

        private func nameText(_ item: ShoppingListTableItem) -> some View {
            HStack(spacing: Spacing.small) {
                VStack(alignment: .leading, spacing: Spacing.hairline) {
                    Text(item.name)
                        .fontWeight(item.hasProduct ? .semibold : .regular)
                        .italic(!item.hasProduct)
                        .strikethrough(item.isDone)
                    if !item.note.isEmpty {
                        Text(item.note)
                            .font(.caption)
                            .italic()
                            .foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(item.isDone ? .secondary : .primary)
                if item.isBelowStock {
                    // The list colors these rows; a table row can't have a color of its own.
                    Image(systemName: MySymbols.belowMinStock)
                        .foregroundStyle(Color(.GrocyColors.grocyBlue))
                        .help("Below min. stock amount")
                        .accessibilityLabel("Below min. stock amount")
                }
            }
        }

        @ViewBuilder
        private func contextMenu(_ item: ShoppingListItem) -> some View {
            Button {
                toggleDone(item)
            } label: {
                if !item.done {
                    Label("Mark this item as done", systemImage: MySymbols.done)
                } else {
                    Label("Mark this item as undone", systemImage: MySymbols.undone)
                }
            }
            if item.productID != nil {
                Button {
                    shoppingListInteractionRouter.present(.purchase(item: item))
                } label: {
                    Label("Add this item to stock", systemImage: MySymbols.purchase)
                }
            }
            Button {
                openedItem = item
            } label: {
                Label("Edit", systemImage: MySymbols.edit)
            }
            Divider()
            Button(role: .destructive) {
                onDelete(item)
            } label: {
                Label("Delete this item", systemImage: MySymbols.delete)
            }
        }

        /// Like the list's done action: also opens the purchase when the item is done and the workflow is set to it.
        private func toggleDone(_ item: ShoppingListItem) {
            Task {
                if !item.done && userSettings?.shoppingListToStockWorkflowAutoSubmitWhenPrefilled ?? false {
                    shoppingListInteractionRouter.present(.autoPurchase(item: item))
                }
                await onToggleDone(item)
            }
        }

        private func comparators(option: ShoppingListSortOption, order: SortOrder) -> [KeyPathComparator<ShoppingListTableItem>] {
            switch option {
            case .byName: [KeyPathComparator(\ShoppingListTableItem.name, order: order)]
            case .byAmount: [KeyPathComparator(\ShoppingListTableItem.amount, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = ShoppingListSortOption.byName
        @Previewable @State var sortOrder = SortOrder.forward
        NavigationStack {
            ShoppingListTableView(
                groups: [],
                itemsByID: [:],
                sortOption: $sortOption,
                sortOrder: $sortOrder,
                onToggleDone: { _ in },
                onDelete: { _ in }
            )
        }
        .environment(ShoppingListInteractionNavigationRouter())
    }
#endif
