//
//  StockOverviewTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftData
import SwiftUI

/// One product in the stock table, with the values its columns show and sort by. Values, not the stock element:
/// a sync can delete the element while the table still shows it, and reading a deleted model crashes SwiftData.
nonisolated struct StockTableItem: UserfieldTableRow {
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
    /// The product's description as plain text (Grocy stores it as HTML).
    var productDescription: String
    var defaultLocation: String
    var defaultStore: String
    var lastPurchased: Date?
    /// The last and the average price per price quantity unit (`priceQuantityUnit`), like Grocy web shows them.
    var lastPrice: Double?
    var averagePrice: Double?
    var priceQuantityUnit: String
    var pictureFileName: String?
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "products" ? id : nil
    }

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
        productDescription = product?.mdProductDescription.strippingHTML.collapsingWhitespace ?? ""
        defaultLocation = product.flatMap { lookups.locationNamesByID[$0.locationID] } ?? ""
        defaultStore = product?.storeID.flatMap { lookups.storeNamesByID[$0] } ?? ""
        let lastPurchase = lookups.lastPurchasedByProductID[stockElement.productID]
        lastPurchased = lastPurchase?.purchasedDate
        // Grocy keeps prices per stock quantity unit; one price quantity unit is `priceFactor` stock quantity units.
        let priceFactor =
            product.flatMap { product -> Double? in
                // Most products have one unit for both: no need to go through all conversions for each row.
                guard product.quIDPrice != product.quIDStock else { return 1 }
                return QuantityUnitConversionResolver(product: product, conversions: lookups.quantityUnitConversions).factorToStock(from: product.quIDPrice)
            } ?? 1
        lastPrice = lastPurchase?.price.map { $0 * priceFactor }
        averagePrice = lookups.averagePriceByProductID[stockElement.productID].map { $0 * priceFactor }
        priceQuantityUnit = product.flatMap { lookups.quantityUnitsByID[$0.quIDPrice]?.name } ?? ""
        pictureFileName = product?.pictureFileName.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A group of the stock table, like a section of the stock list.
typealias StockTableGroup = TableItemGroup<StockTableItem>

#if os(macOS)
    /// The stock overview as a table on the Mac (experimental): sortable, resizable and reorderable columns, which
    /// can be hidden from the header's context menu. The first column (the product) is the one that's always shown.
    ///
    /// The visible columns and the sorted column are shared with Grocy web's stock overview through its saved table
    /// layout (`GrocyWebTableState`), so they're the same on the web and on every Mac. The status column, which Grocy web
    /// doesn't have, the order and the widths stay on this Mac.
    struct StockOverviewTableView: View {
        @Environment(\.grocyFeatures) private var features
        @Environment(GrocyViewModel.self) private var grocyVM
        @AppStorage("localizationKey") private var localizationKey: String = "en"

        var groups: [StockTableGroup]
        /// The stock elements by product ID, for the context menu of a row.
        var stockElementsByProductID: [Int: StockElement]
        /// For the context menu of a row, like `stockElementsByProductID`.
        var quantityUnitsByID: [Int: MDQuantityUnit]
        var showsShoppingListIcon: Bool
        /// The stock overview's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortCategory: StockSortCategory
        @Binding var sortOrder: SortOrder

        @State private var selection: Set<StockTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<StockTableItem>] = []
        @State private var openedProduct: StockEntriesDestination?
        @State private var userfields = TableUserfieldColumns(.stockOverview)
        @SceneStorage("StockOverviewTableView.columns") private var columnCustomization: TableColumnCustomization<StockTableItem>
        @Query private var systemConfigList: [SystemConfig]

        private var energyUnit: String {
            systemConfigList.first?.energyUnit ?? "kcal"
        }

        private var sortedGroups: [StockTableGroup] {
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
                // Two parts, because a builder takes at most ten columns and one large table is too slow to type-check.
                mainColumns
                moreColumns
                priceColumns
                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            } rows: {
                tableRows
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: StockTableItem.ID.self) { productIDs in
                if productIDs.count == 1, let productID = productIDs.first, let stockElement = stockElementsByProductID[productID] {
                    StockTableMenuEntriesView(
                        stockElement: stockElement,
                        quantityUnit: stockElement.product.flatMap { quantityUnitsByID[$0.quIDStock] }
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
            .tableUserfieldValues($userfields, objectIDs: groups.flatMap { $0.items.map(\.id) })
            .grocyWebTableLayout(
                .stockOverview,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "product", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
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

        // MARK: - Columns and rows

        @TableColumnBuilder<StockTableItem, KeyPathComparator<StockTableItem>>
        private var mainColumns: some TableColumnContent<StockTableItem, KeyPathComparator<StockTableItem>> {
            TableColumn("Product", value: \.name) { item in
                Text(item.name)
                    .fontWeight(.semibold)
            }
            .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
            .customizationID("product")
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
            .customizationID("amount")

            TableColumn("Product group", value: \.productGroup) { item in
                Text(item.productGroup)
            }
            .customizationID("productGroup")
            .defaultVisibility(.hidden)

            if features.stockPriceTracking {
                TableColumn("Value", value: \.value) { item in
                    if item.value > 0 {
                        Text("\(item.value.formatted(.number.precision(.fractionLength(0...2)))) \(grocyVM.getCurrencySymbol())")
                    }
                }
                .customizationID("value")
                .alignment(.numeric)
                .defaultVisibility(.hidden)
            }

            if features.dueDateTracking {
                TableColumn("Next due date", sortUsing: KeyPathComparator(\StockTableItem.dueDate)) { item in
                    dueDateText(item)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("dueDate")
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
            .customizationID("caloriesPerStockQU")
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn(Text(energyUnit), value: \.calories) { item in
                if item.calories > 0 {
                    Text(item.calories.formattedAmount)
                }
            }
            .customizationID("calories")
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn("Min. stock amount", value: \.minStockAmount) { item in
                if item.minStockAmount > 0 {
                    Text(item.minStockAmount.formattedAmount)
                }
            }
            .customizationID("minStockAmount")
            .alignment(.numeric)
            .defaultVisibility(.hidden)

            TableColumn("Product description", value: \.productDescription) { item in
                Text(item.productDescription)
                    .lineLimit(1)
                    .help(item.productDescription)
            }
            .customizationID("productDescription")
            .defaultVisibility(.hidden)

            TableColumn("Parent product", value: \.parentProduct) { item in
                Text(item.parentProduct)
            }
            .customizationID("parentProduct")
            .defaultVisibility(.hidden)

            if features.locationTracking {
                TableColumn("Default location", value: \.defaultLocation) { item in
                    Text(item.defaultLocation)
                }
                .customizationID("defaultLocation")
                .defaultVisibility(.hidden)
            }

            if features.stockPriceTracking {
                TableColumn("Default store", value: \.defaultStore) { item in
                    Text(item.defaultStore)
                }
                .customizationID("defaultStore")
                .defaultVisibility(.hidden)
            }
        }

        /// Last purchased, the prices and the picture, hidden at first like in Grocy web.
        @TableColumnBuilder<StockTableItem, KeyPathComparator<StockTableItem>>
        private var priceColumns: some TableColumnContent<StockTableItem, KeyPathComparator<StockTableItem>> {
            TableColumn("Last purchased", sortUsing: KeyPathComparator(\StockTableItem.lastPurchased)) { item in
                if let lastPurchased = item.lastPurchased {
                    HStack(spacing: Spacing.small) {
                        Text(formatDateAsString(lastPurchased, showTime: false, localizationKey: localizationKey) ?? "")
                            .layoutPriority(1)
                        Text(getRelativeDateAsText(lastPurchased, localizationKey: localizationKey) ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
            .customizationID("lastPurchased")
            .defaultVisibility(.hidden)

            if features.stockPriceTracking {
                TableColumn("Last price", sortUsing: KeyPathComparator(\StockTableItem.lastPrice)) { item in
                    priceText(item.lastPrice, quantityUnit: item.priceQuantityUnit)
                }
                .customizationID("lastPrice")
                .alignment(.numeric)
                .defaultVisibility(.hidden)

                TableColumn("Average price", sortUsing: KeyPathComparator(\StockTableItem.averagePrice)) { item in
                    priceText(item.averagePrice, quantityUnit: item.priceQuantityUnit)
                }
                .customizationID("averagePrice")
                .alignment(.numeric)
                .defaultVisibility(.hidden)
            }

            TableColumn("Product picture") { item in
                if let pictureFileName = item.pictureFileName {
                    PictureView(pictureFileName: pictureFileName, pictureType: .productPictures, viewModel: grocyVM)
                        .frame(width: Sizes.macOSTablePicture, height: Sizes.macOSTablePicture)
                        .clipShape(.rect(cornerRadius: Spacing.xxSmall))
                        .accessibilityLabel(Text("Product picture"))
                }
            }
            .width(ideal: Sizes.macOSTablePicture)
            .customizationID("picture")
            .defaultVisibility(.hidden)
        }

        @ViewBuilder
        private func priceText(_ price: Double?, quantityUnit: String) -> some View {
            if let price {
                Text("\(grocyVM.getFormattedCurrency(amount: price)) per \(quantityUnit)")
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

        /// The columns Grocy web's stock overview has too (`views/stockoverview.blade.php`), without the product column,
        /// which is always shown here but can be hidden on the web. Some depend on the server's features.
        private var webColumns: [GrocyWebTableColumn<StockTableItem>] {
            var columns: [GrocyWebTableColumn<StockTableItem>] = [
                GrocyWebTableColumn(2, "productGroup", sortedBy: \.productGroup),
                GrocyWebTableColumn(3, "amount", sortedBy: \.amount),
                GrocyWebTableColumn(9, "caloriesPerStockQU", sortedBy: \.caloriesPerStockQU),
                GrocyWebTableColumn(10, "calories", sortedBy: \.calories),
                GrocyWebTableColumn(13, "minStockAmount", sortedBy: \.minStockAmount),
                GrocyWebTableColumn(14, "productDescription", sortedBy: \.productDescription),
                GrocyWebTableColumn(15, "parentProduct", sortedBy: \.parentProduct),
                GrocyWebTableColumn(11, "lastPurchased", sortedBy: \.lastPurchased),
                GrocyWebTableColumn(17, "picture"),
            ]
            columns += userfields.webColumns(grocyVM: grocyVM)
            if features.dueDateTracking {
                columns.append(GrocyWebTableColumn(5, "dueDate", sortedBy: \.dueDate))
            }
            if features.locationTracking {
                columns.append(GrocyWebTableColumn(16, "defaultLocation", sortedBy: \.defaultLocation))
            }
            if features.stockPriceTracking {
                columns.append(GrocyWebTableColumn(4, "value", sortedBy: \.value))
                columns.append(GrocyWebTableColumn(19, "defaultStore", sortedBy: \.defaultStore))
                columns.append(GrocyWebTableColumn(12, "lastPrice", sortedBy: \.lastPrice))
                columns.append(GrocyWebTableColumn(18, "averagePrice", sortedBy: \.averagePrice))
            }
            return columns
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
            TableStatusCapsule(
                title: Text(status.rawValue),
                systemImage: status.getIconName(),
                color: statusColor(status),
                background: statusBackground(status)
            )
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
                quantityUnitsByID: lookups.quantityUnitsByID,
                showsShoppingListIcon: true,
                sortCategory: $sortCategory,
                sortOrder: $sortOrder
            )
        }
        .environment(StockInteractionNavigationRouter())
    }
#endif
