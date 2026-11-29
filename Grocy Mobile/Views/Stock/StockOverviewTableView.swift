//
//  StockOverviewTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// How the stock overview shows the stock on the Mac: the list of every platform, or a table (experimental).
enum StockLayout: String {
    case list, table
}

/// One product in the stock table, with the values its columns show and sort by. Values, not the stock element:
/// a sync can delete the element while the table still shows it, and reading a deleted model crashes SwiftData.
nonisolated struct StockTableItem: Identifiable, Sendable {
    /// The product's ID.
    var id: Int
    var name: String
    var status: ProductStatus?
    /// Orders the status column: the most urgent first.
    var statusRank: Int
    var productGroup: String
    var parentProduct: String
    var amount: Double
    var quantityUnit: String
    var amountOpened: Double
    var amountAggregated: Double?
    var quantityUnitAggregated: String
    var value: Double
    /// Nil without a due date; `Date.neverOverdue` for products that never expire.
    var dueDate: Date?
    var isOnShoppingList: Bool

    @MainActor
    init(stockElement: StockElement, lookups: StockRowLookups) {
        let product = stockElement.product
        let quantityUnit = product.flatMap { lookups.quantityUnitsByID[$0.quIDStock] }
        id = stockElement.productID
        name = product?.name ?? ""
        status = lookups.statusByProductID[stockElement.productID]
        statusRank =
            switch status {
            case .expired: 0
            case .overdue: 1
            case .expiringSoon: 2
            case .belowMinStock: 3
            default: 4
            }
        productGroup = product?.productGroupID.flatMap { lookups.productGroupsByID[$0]?.name } ?? ""
        parentProduct = product?.parentProductID.flatMap { lookups.productsByID[$0]?.name } ?? ""
        amount = stockElement.amount
        self.quantityUnit = quantityUnit?.getName(amount: stockElement.amount) ?? ""
        amountOpened = stockElement.amountOpened
        amountAggregated = stockElement.amount != stockElement.amountAggregated ? stockElement.amountAggregated : nil
        quantityUnitAggregated = quantityUnit?.getName(amount: stockElement.amountAggregated) ?? ""
        value = stockElement.value
        dueDate = stockElement.bestBeforeDate
        isOnShoppingList = lookups.productIDsOnShoppingList.contains(stockElement.productID)
    }
}

/// A group of the stock table, like a section of the stock list.
struct StockTableGroup: Identifiable {
    var id: AnyHashable
    /// Nil when the stock isn't grouped.
    var header: Text?
    var items: [StockTableItem]
}

#if os(macOS)
    /// The stock overview as a table on the Mac (experimental): sortable, resizable and reorderable columns, which
    /// can be hidden from the header's context menu. The first column (the product) is the one that's always shown.
    struct StockOverviewTableView: View {
        @Environment(\.grocyFeatures) private var features
        @Environment(GrocyViewModel.self) private var grocyVM
        @AppStorage("localizationKey") private var localizationKey: String = "en"

        var groups: [StockTableGroup]
        /// The stock elements by product ID, for the context menu of a row.
        var stockElementsByProductID: [Int: StockElement]
        var lookups: StockRowLookups
        var showsShoppingListIcon: Bool
        /// The stock overview's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortCategory: StockSortCategory
        @Binding var sortOrder: SortOrder

        @State private var selection: Set<StockTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<StockTableItem>] = []
        @State private var openedProduct: StockEntriesDestination?
        @SceneStorage("StockOverviewTableView.columns") private var columnCustomization: TableColumnCustomization<StockTableItem>

        private var sortedGroups: [StockTableGroup] {
            groups.map { group in
                var group = group
                group.items.sort(using: tableSortOrder)
                return group
            }
        }

        var body: some View {
            Table(selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Product", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSStockTableProductColumnMinWidth, ideal: Sizes.macOSStockTableProductColumnIdealWidth)
                .customizationID("product")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Status", value: \.statusRank) { item in
                    if let status = item.status {
                        Label {
                            Text(status.rawValue)
                        } icon: {
                            Image(systemName: status.getIconName())
                                .foregroundStyle(statusColor(status))
                        }
                    }
                }
                .customizationID("status")

                TableColumn("Amount", value: \.amount) { item in
                    amountText(item)
                }
                .customizationID("amount")

                if features.openedTracking {
                    TableColumn("Opened", value: \.amountOpened) { item in
                        if item.amountOpened > 0 {
                            Text(item.amountOpened.formattedAmount)
                        }
                    }
                    .customizationID("opened")
                    .alignment(.numeric)
                }

                TableColumn("Product group", value: \.productGroup) { item in
                    Text(item.productGroup)
                }
                .customizationID("productGroup")

                TableColumn("Parent product", value: \.parentProduct) { item in
                    Text(item.parentProduct)
                }
                .customizationID("parentProduct")
                .defaultVisibility(.hidden)

                TableColumn("Value", value: \.value) { item in
                    if item.value > 0 {
                        Text("\(item.value.formatted(.number.precision(.fractionLength(0...2)))) \(grocyVM.getCurrencySymbol())")
                    }
                }
                .customizationID("value")
                .alignment(.numeric)

                if features.dueDateTracking {
                    TableColumn("Next due date", sortUsing: KeyPathComparator(\StockTableItem.dueDate)) { item in
                        dueDateText(item)
                    }
                    .width(ideal: Sizes.macOSStockTableDueDateColumnIdealWidth)
                    .customizationID("dueDate")
                }

                if showsShoppingListIcon {
                    TableColumn("Shopping list") { item in
                        if item.isOnShoppingList {
                            Image(systemName: MySymbols.shoppingList)
                                .foregroundStyle(Color(.GrocyColors.grocyGray))
                                .accessibilityLabel(Text("This product is currently on a shopping list."))
                                .macHelp("This product is currently on a shopping list.")
                        }
                    }
                    .customizationID("shoppingList")
                    .alignment(.center)
                }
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
            .contextMenu(forSelectionType: StockTableItem.ID.self) { productIDs in
                if productIDs.count == 1, let productID = productIDs.first, let stockElement = stockElementsByProductID[productID] {
                    StockTableMenuEntriesView(
                        stockElement: stockElement,
                        quantityUnit: stockElement.product.flatMap { lookups.quantityUnitsByID[$0.quIDStock] }
                    )
                }
            } primaryAction: { productIDs in
                // A double click or Return opens the product's stock entries, like a click on a row of the list.
                if productIDs.count == 1, let productID = productIDs.first {
                    openedProduct = StockEntriesDestination(productID: productID)
                }
            }
            .navigationDestination(item: $openedProduct) { destination in
                StockEntriesDestinationView(productID: destination.productID)
            }
            .onAppear {
                tableSortOrder = comparators(category: sortCategory, order: sortOrder)
            }
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the overview's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let category: StockSortCategory? =
                    switch first.keyPath {
                    case \StockTableItem.name: .name
                    case \StockTableItem.amount: .amount
                    case \StockTableItem.dueDate: .dueDate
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

        private func comparators(category: StockSortCategory, order: SortOrder) -> [KeyPathComparator<StockTableItem>] {
            switch category {
            case .name: [KeyPathComparator(\StockTableItem.name, order: order)]
            case .amount: [KeyPathComparator(\StockTableItem.amount, order: order)]
            case .dueDate: [KeyPathComparator(\StockTableItem.dueDate, order: order)]
            }
        }

        private func statusColor(_ status: ProductStatus) -> Color {
            switch status {
            case .expiringSoon: Color(.GrocyColors.grocyYellow)
            case .expired: Color(.GrocyColors.grocyRed)
            case .overdue: Color(.GrocyColors.grocyGray)
            case .belowMinStock: Color(.GrocyColors.grocyBlue)
            default: .secondary
            }
        }

        private func amountText(_ item: StockTableItem) -> some View {
            HStack(spacing: Spacing.small) {
                Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                if let amountAggregated = item.amountAggregated {
                    Text("Σ \(amountAggregated.formattedAmount) \(item.quantityUnitAggregated)")
                        .foregroundStyle(Color(.GrocyColors.grocyGray))
                }
            }
        }

        @ViewBuilder
        private func dueDateText(_ item: StockTableItem) -> some View {
            if let dueDate = item.dueDate {
                if dueDate == Date.neverOverdue {
                    Text("Never overdue")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: Spacing.small) {
                        Text(formatDateAsString(dueDate, showTime: false, localizationKey: localizationKey) ?? "")
                        Text(getRelativeDateAsText(dueDate, localizationKey: localizationKey) ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortCategory = StockSortCategory.name
        @Previewable @State var sortOrder = SortOrder.forward
        let lookups = StockRowLookups()
        let elements = [
            StockElement(
                amount: 2,
                amountAggregated: 2,
                value: 3.5,
                bestBeforeDate: Calendar.current.date(byAdding: .day, value: 3, to: Date()),
                amountOpened: 1,
                amountOpenedAggregated: 1,
                productID: 1,
                product: MDProduct(id: 1, name: "Cookies")
            ),
            StockElement(
                amount: 5,
                amountAggregated: 5,
                value: 2,
                bestBeforeDate: Date.neverOverdue,
                amountOpened: 0,
                amountOpenedAggregated: 0,
                productID: 2,
                product: MDProduct(id: 2, name: "Salt")
            ),
        ]
        NavigationStack {
            StockOverviewTableView(
                groups: [StockTableGroup(id: "", header: nil, items: elements.map { StockTableItem(stockElement: $0, lookups: lookups) })],
                stockElementsByProductID: Dictionary(uniqueKeysWithValues: elements.map { ($0.productID, $0) }),
                lookups: lookups,
                showsShoppingListIcon: true,
                sortCategory: $sortCategory,
                sortOrder: $sortOrder
            )
        }
        .environment(StockInteractionNavigationRouter())
    }
#endif
