//
//  StockOverviewTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftData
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
    var amountOpenedAggregated: Double
    var quantityUnitAggregated: String
    var value: Double
    /// Nil without a due date; `Date.neverOverdue` for products that never expire.
    var dueDate: Date?
    var isOnShoppingList: Bool
    /// The product's energy per stock quantity unit, and of the amount in stock.
    var caloriesPerStockQU: Double
    var calories: Double
    var minStockAmount: Double
    var defaultLocation: String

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
        amountOpenedAggregated = stockElement.amountOpenedAggregated
        value = stockElement.value
        dueDate = stockElement.bestBeforeDate
        isOnShoppingList = lookups.productIDsOnShoppingList.contains(stockElement.productID)
        caloriesPerStockQU = product?.calories ?? 0
        calories = caloriesPerStockQU * stockElement.amount
        minStockAmount = product?.minStockAmount ?? 0
        defaultLocation = product.flatMap { lookups.locationNamesByID[$0.locationID] } ?? ""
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
    ///
    /// The visible columns and the sorted column are shared with Grocy web's stock overview through its saved table
    /// layout (`StockTableWebState`), so they're the same on the web and on every Mac. The status column, which Grocy web
    /// doesn't have, the order and the widths stay on this Mac.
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
        @Query private var systemConfigList: [SystemConfig]

        /// Grocy web's saved layout of its stock overview, as last loaded or saved. Nothing is saved before it's loaded,
        /// so a layout that couldn't be loaded isn't overwritten.
        @State private var webState: String?
        @State private var webStateLoaded = false
        @State private var webStateSaveTask: Task<Void, Never>?

        private var energyUnit: String {
            systemConfigList.first?.energyUnit ?? "kcal"
        }

        private var sortedGroups: [StockTableGroup] {
            groups.map { group in
                var group = group
                group.items.sort(using: tableSortOrder)
                return group
            }
        }

        var body: some View {
            Table(selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                // Two parts, because a builder takes at most ten columns and one large table is too slow to type-check.
                mainColumns
                moreColumns
            } rows: {
                tableRows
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
            .task {
                await loadWebState()
            }
            .onChange(of: columnCustomization) {
                saveWebState()
            }
            .onChange(of: tableSortOrder) { _, newValue in
                saveWebState()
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

        // MARK: - Columns and rows

        @TableColumnBuilder<StockTableItem, KeyPathComparator<StockTableItem>>
        private var mainColumns: some TableColumnContent<StockTableItem, KeyPathComparator<StockTableItem>> {
            TableColumn("Product", value: \.name) { item in
                Text(item.name)
                    .fontWeight(.semibold)
            }
            .width(min: Sizes.macOSStockTableProductColumnMinWidth, ideal: Sizes.macOSStockTableProductColumnIdealWidth)
            .customizationID(StockTableWebColumn.product.customizationID)
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Status", value: \.statusRank) { item in
                if let status = item.status {
                    statusCapsule(status)
                }
            }
            .width(min: Sizes.macOSStockTableStatusColumnMinWidth)
            .customizationID("status")

            TableColumn("Amount", value: \.amount) { item in
                amountText(item)
            }
            .width(ideal: Sizes.macOSStockTableAmountColumnIdealWidth)
            .customizationID(StockTableWebColumn.amount.customizationID)

            TableColumn("Product group", value: \.productGroup) { item in
                Text(item.productGroup)
            }
            .customizationID(StockTableWebColumn.productGroup.customizationID)
            .defaultVisibility(.hidden)

            TableColumn("Value", value: \.value) { item in
                if item.value > 0 {
                    Text("\(item.value.formatted(.number.precision(.fractionLength(0...2)))) \(grocyVM.getCurrencySymbol())")
                }
            }
            .customizationID(StockTableWebColumn.value.customizationID)
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            if features.dueDateTracking {
                TableColumn("Next due date", sortUsing: KeyPathComparator(\StockTableItem.dueDate)) { item in
                    dueDateText(item)
                }
                .width(ideal: Sizes.macOSStockTableDueDateColumnIdealWidth)
                .customizationID(StockTableWebColumn.nextDueDate.customizationID)
            }
        }

        /// Hidden at first, like in Grocy web.
        @TableColumnBuilder<StockTableItem, KeyPathComparator<StockTableItem>>
        private var moreColumns: some TableColumnContent<StockTableItem, KeyPathComparator<StockTableItem>> {
            TableColumn(Text("\(energyUnit) (\(Text("Per stock quantity unit")))"), value: \.caloriesPerStockQU) { item in
                if item.caloriesPerStockQU > 0 {
                    Text(item.caloriesPerStockQU.formattedAmount)
                }
            }
            .customizationID(StockTableWebColumn.caloriesPerStockQU.customizationID)
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn(Text(energyUnit), value: \.calories) { item in
                if item.calories > 0 {
                    Text(item.calories.formattedAmount)
                }
            }
            .customizationID(StockTableWebColumn.calories.customizationID)
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn("Min. stock amount", value: \.minStockAmount) { item in
                if item.minStockAmount > 0 {
                    Text(item.minStockAmount.formattedAmount)
                }
            }
            .customizationID(StockTableWebColumn.minStockAmount.customizationID)
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn("Parent product", value: \.parentProduct) { item in
                Text(item.parentProduct)
            }
            .customizationID(StockTableWebColumn.parentProduct.customizationID)
            .defaultVisibility(.hidden)

            if features.locationTracking {
                TableColumn("Default location", value: \.defaultLocation) { item in
                    Text(item.defaultLocation)
                }
                .customizationID(StockTableWebColumn.defaultLocation.customizationID)
                .defaultVisibility(.hidden)
            }
        }

        @TableRowBuilder<StockTableItem>
        private var tableRows: some TableRowContent<StockTableItem> {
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

        // MARK: - Grocy web's table layout

        /// The table's key path for a column of Grocy web's table, to sort by.
        private func comparator(for column: StockTableWebColumn, ascending: Bool) -> KeyPathComparator<StockTableItem> {
            let order: SortOrder = ascending ? .forward : .reverse
            return switch column {
            case .product: KeyPathComparator(\StockTableItem.name, order: order)
            case .productGroup: KeyPathComparator(\StockTableItem.productGroup, order: order)
            case .amount: KeyPathComparator(\StockTableItem.amount, order: order)
            case .value: KeyPathComparator(\StockTableItem.value, order: order)
            case .nextDueDate: KeyPathComparator(\StockTableItem.dueDate, order: order)
            case .caloriesPerStockQU: KeyPathComparator(\StockTableItem.caloriesPerStockQU, order: order)
            case .calories: KeyPathComparator(\StockTableItem.calories, order: order)
            case .minStockAmount: KeyPathComparator(\StockTableItem.minStockAmount, order: order)
            case .parentProduct: KeyPathComparator(\StockTableItem.parentProduct, order: order)
            case .defaultLocation: KeyPathComparator(\StockTableItem.defaultLocation, order: order)
            }
        }

        /// The sorted column, if Grocy web has it.
        private var webSort: (column: StockTableWebColumn, ascending: Bool)? {
            guard let first = tableSortOrder.first else { return nil }
            let column = StockTableWebColumn.allCases.first { comparator(for: $0, ascending: true).keyPath == first.keyPath }
            return column.map { ($0, first.order == .forward) }
        }

        /// The columns this table shows (some depend on the server's features), without the product column, which is
        /// always shown here but can be hidden on the web.
        private var webColumns: [StockTableWebColumn] {
            StockTableWebColumn.allCases.filter { column in
                switch column {
                case .product: false
                case .nextDueDate: features.dueDateTracking
                case .defaultLocation: features.locationTracking
                default: true
                }
            }
        }

        private func loadWebState() async {
            do {
                // The product userfields are columns of the web table too, needed to save a new layout.
                await grocyVM.requestData(objects: [.userfields])
                let setting: GrocyUserSettingsString = try await grocyVM.getUserSettingsEntry(settingKey: StockTableWebState.settingKey)
                webState = setting.value
                for (column, visible) in StockTableWebState.visibilities(in: setting.value) where webColumns.contains(column) {
                    columnCustomization[visibility: column.customizationID] = visible ? .visible : .hidden
                }
                if let sort = StockTableWebState.sort(in: setting.value), (webColumns + [.product]).contains(sort.column) {
                    tableSortOrder = [comparator(for: sort.column, ascending: sort.ascending)]
                }
                webStateLoaded = true
                GrocyLogger.info("Loading the stock table layout of Grocy web was successful.")
            } catch {
                GrocyLogger.error("Loading the stock table layout of Grocy web failed. \(error)")
            }
        }

        /// Saves the visible columns and the sort for Grocy web, a moment after the last change.
        private func saveWebState() {
            guard webStateLoaded else { return }
            var visibilities: [StockTableWebColumn: Bool] = [:]
            for column in webColumns {
                visibilities[column] =
                    switch columnCustomization[visibility: column.customizationID] {
                    case .visible: true
                    case .hidden: false
                    default: column.isVisibleByDefault
                    }
            }
            let columnCount = StockTableWebState.fixedColumnCount + grocyVM.userfields(for: "products").filter(\.showAsColumnInTables).count
            guard
                let newState = StockTableWebState.updated(webState, visibilities: visibilities, sort: webSort, columnCount: columnCount),
                !StockTableWebState.isEquivalent(newState, webState)
            else { return }
            webStateSaveTask?.cancel()
            webStateSaveTask = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                do {
                    try await grocyVM.putUserSettingsEntry(
                        settingKey: StockTableWebState.settingKey,
                        content: GrocyUserSettingsString(value: newState)
                    )
                    webState = newState
                    GrocyLogger.info("Saving the stock table layout for Grocy web was successful.")
                } catch {
                    GrocyLogger.error("Saving the stock table layout for Grocy web failed. \(error)")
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

        /// The status in a capsule tinted like the list's row background: a table can't color its rows, and a tinted
        /// row would be hard to tell apart from a selected one. Spelled out too, so color isn't the only signal.
        private func statusCapsule(_ status: ProductStatus) -> some View {
            HStack(spacing: Spacing.xxSmall) {
                Image(systemName: status.getIconName())
                    .foregroundStyle(statusColor(status))
                    .accessibilityHidden(true)
                Text(status.rawValue)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.hairline)
            .background(statusBackground(status), in: .capsule)
        }

        /// The same colors as the rows of the stock list (`StockTableRow`).
        private func statusBackground(_ status: ProductStatus) -> Color {
            switch status {
            case .expiringSoon: Color(.GrocyColors.grocyYellowBackground)
            case .expired: Color(.GrocyColors.grocyRedBackground)
            case .overdue: Color(.GrocyColors.grocyGrayBackground)
            case .belowMinStock: Color(.GrocyColors.grocyBlueBackground)
            default: .clear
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

        /// Like Grocy web's amount column: the amount with the opened amount, the aggregated amount of a parent product,
        /// and whether the product is on a shopping list.
        private func amountText(_ item: StockTableItem) -> some View {
            HStack(spacing: Spacing.small) {
                Text("\(item.amount.formattedAmount) \(item.quantityUnit)")
                    // The amount itself is cut last when the column is narrow.
                    .layoutPriority(1)
                if features.openedTracking, item.amountOpened > 0 {
                    Text("\(item.amountOpened.formattedAmount) opened")
                        .font(.caption)
                        .italic()
                }
                if let amountAggregated = item.amountAggregated {
                    Text("Σ \(amountAggregated.formattedAmount) \(item.quantityUnitAggregated)")
                        .foregroundStyle(Color(.GrocyColors.grocyGray))
                    if features.openedTracking, item.amountOpenedAggregated > 0 {
                        Text("\(item.amountOpenedAggregated.formattedAmount) opened")
                            .foregroundStyle(Color(.GrocyColors.grocyGray))
                            .font(.caption)
                            .italic()
                    }
                }
                if showsShoppingListIcon, item.isOnShoppingList {
                    Image(systemName: MySymbols.shoppingList)
                        .foregroundStyle(Color(.GrocyColors.grocyGray))
                        .accessibilityLabel(Text("This product is currently on a shopping list."))
                        .macHelp("This product is currently on a shopping list.")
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
                            // The date is cut last, after the relative date.
                            .layoutPriority(1)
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
