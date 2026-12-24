//
//  StockTableRow.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 28.12.20.
//

import SwiftData
import SwiftUI

/// The objects the stock rows look up by ID, as dictionaries built once per list: searching the master data arrays
/// in every row made the stock overview slow with a large household. The rows keep only what they looked up in it.
///
/// A class, because the list's closures capture it and SwiftUI compares what they captured for every row on each update:
/// for a struct it compared all products each time, for a class only the reference. Fill it before the rows get it.
final class StockRowLookups {
    var quantityUnitsByID: [Int: MDQuantityUnit] = [:]
    var productGroupsByID: [Int: MDProductGroup] = [:]
    var productsByID: [Int: MDProduct] = [:]
    var productIDsOnShoppingList: Set<Int> = []
    var locationNamesByID: [Int: String] = [:]
    var storeNamesByID: [Int: String] = [:]
    /// For the stock table: each product's last purchase and average price per stock quantity unit, and the quantity
    /// unit conversions, to show the prices per price quantity unit like Grocy web.
    var lastPurchasedByProductID: [Int: ProductLastPurchased] = [:]
    var averagePriceByProductID: [Int: Double] = [:]
    var quantityUnitConversions: MDQuantityUnitConversions = []
    /// The status a row is highlighted for: due soon wins over expired, overdue and below min. stock.
    var statusByProductID: [Int: ProductStatus] = [:]

    init() {}

    init(
        quantityUnits: MDQuantityUnits,
        productGroups: MDProductGroups,
        products: MDProducts,
        shoppingList: [ShoppingListItem],
        volatileStock: VolatileStock?,
        dueDateTracking: Bool,
        locations: MDLocations = [],
        stores: MDStores = []
    ) {
        quantityUnitsByID = Dictionary(quantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        productGroupsByID = Dictionary(productGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        productsByID = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        productIDsOnShoppingList = Set(shoppingList.compactMap(\.productID))
        locationNamesByID = Dictionary(locations.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        storeNamesByID = Dictionary(stores.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })

        // From the lowest priority to the highest, so a higher one overwrites a lower one.
        // Without due date tracking, only "below min. stock" applies.
        for product in volatileStock?.missingProducts ?? [] {
            statusByProductID[product.productID] = .belowMinStock
        }
        if dueDateTracking, let volatileStock {
            for product in volatileStock.overdueProducts {
                statusByProductID[product.productID] = .overdue
            }
            for product in volatileStock.expiredProducts {
                statusByProductID[product.productID] = .expired
            }
            for product in volatileStock.dueProducts {
                statusByProductID[product.productID] = .expiringSoon
            }
        }
    }
}

/// A row of the stock overview: its content as a link to the product's stock entries, with the actions.
///
/// The body is one view without a branch, and so is `statusRowBackground` on iOS. Otherwise SwiftUI doesn't know that each product
/// is one row, and the list builds the rows of all products to count them, not only the visible ones (#390).
struct StockTableRow: View {
    @Environment(\.grocyFeatures) private var features

    let stockElement: StockElement
    let content: StockTableRowContent

    init(
        stockElement: StockElement,
        lookups: StockRowLookups,
        userSettings: GrocyUserSettings?,
        userfields: [RowUserfieldValue] = [],
        energyUnit: String = "kcal"
    ) {
        self.stockElement = stockElement
        content = StockTableRowContent(
            stockElement: stockElement,
            lookups: lookups,
            userSettings: userSettings,
            userfields: userfields,
            energyUnit: energyUnit
        )
    }

    var body: some View {
        NavigationLink(
            value: StockEntriesDestination(productID: stockElement.productID),
            label: {
                content
            }
        )
        .contextMenu {
            StockTableMenuEntriesView(stockElement: stockElement, quantityUnit: content.quantityUnit)
        }
        .swipeActions(
            edge: .leading,
            allowsFullSwipe: true
        ) {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeQA], quantityUnit: content.quantityUnit)
            }
            if features.openedTracking, (stockElement.amount - stockElement.amountOpened) > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.openQA], quantityUnit: content.quantityUnit)
            }
        }
        // No full swipe here: it consumed the whole stock by accident, so "All" needs a deliberate tap (#225).
        .swipeActions(
            edge: .trailing,
            allowsFullSwipe: false
        ) {
            if stockElement.amount > 0 {
                StockTableRowActionsView(stockElement: stockElement, shownActions: [.consumeAll], quantityUnit: content.quantityUnit)
            }
        }
        .statusRowBackground(content.backgroundColor)
    }
}

/// What a stock row shows, without the link and the actions: also the preview in the settings.
struct StockTableRowContent: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.grocyFeatures) private var features
    @Environment(GrocyViewModel.self) private var grocyVM
    @AppStorage("localizationKey") var localizationKey: String = "en"
    /// The facts the user turned off in the stock settings.
    @AppStorage(StockRowField.hiddenFieldsStorageKey) private var hiddenFieldsValue: String = ""

    var stockElement: StockElement

    // Only the values this row needs, looked up once in the init: SwiftUI compares a view's stored properties on every
    // update, and storing the whole lookups compared all products for each row.
    let quantityUnit: MDQuantityUnit?
    /// The values the Mac's stock table shows as columns, the same ones for the row.
    let item: StockTableItem
    let userSettings: GrocyUserSettings?
    /// The product's userfields that are shown in tables.
    let userfields: [RowUserfieldValue]
    /// Grocy's energy unit (`ENERGY_UNIT`).
    let energyUnit: String
    /// The preview in the settings, whose example product has no picture on the server.
    let isPreview: Bool

    @ScaledMetric(relativeTo: .headline) private var thumbnailSize: CGFloat = Sizes.stockRowThumbnail

    init(
        stockElement: StockElement,
        lookups: StockRowLookups,
        userSettings: GrocyUserSettings?,
        userfields: [RowUserfieldValue] = [],
        energyUnit: String = "kcal",
        isPreview: Bool = false
    ) {
        self.stockElement = stockElement
        quantityUnit = stockElement.product.flatMap { lookups.quantityUnitsByID[$0.quIDStock] }
        item = StockTableItem(stockElement: stockElement, lookups: lookups)
        self.userSettings = userSettings
        self.userfields = userfields
        self.energyUnit = energyUnit
        self.isPreview = isPreview
    }

    /// The setting, parsed once for all rows: each row asks about a dozen fields on every update.
    private static var parsedHiddenFields: (value: String, fields: Set<StockRowField>)?

    private var hiddenFields: Set<StockRowField> {
        if let parsed = Self.parsedHiddenFields, parsed.value == hiddenFieldsValue {
            return parsed.fields
        }
        let fields = StockRowField.hiddenFields(from: hiddenFieldsValue)
        Self.parsedHiddenFields = (hiddenFieldsValue, fields)
        return fields
    }

    private func shows(_ field: StockRowField) -> Bool {
        field.isAvailable(with: features) && !hiddenFields.contains(field)
    }

    /// The status the row is highlighted for.
    var productStatus: ProductStatus? {
        item.status
    }

    var backgroundColor: Color? {
        switch productStatus {
        case .expiringSoon:
            return Color(.GrocyColors.grocyYellowBackground)
        case .expired:
            return Color(.GrocyColors.grocyRedBackground)
        case .overdue:
            return Color(.GrocyColors.grocyGrayBackground)
        case .belowMinStock:
            return Color(.GrocyColors.grocyBlueBackground)
        default:
            return nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            // The product picture, like the products list; the Mac table has it as a column.
            if shows(.picture), let pictureFileName = item.pictureFileName {
                PictureView(pictureFileName: pictureFileName, pictureType: .productPictures)
                    .frame(width: thumbnailSize, height: thumbnailSize)
                    .clipShape(.rect(cornerRadius: Spacing.xxSmall))
                    .accessibilityHidden(true)
            } else if shows(.picture), isPreview {
                // The settings' example product has no picture on the server: a placeholder where the picture goes.
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: MySymbols.picturePlaceholder)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: thumbnailSize, height: thumbnailSize)
                    .clipShape(.rect(cornerRadius: Spacing.xxSmall))
                    .accessibilityHidden(true)
            }
            mainContent
        }
    }

    var mainContent: some View {
        // Stacked when the name and the facts don't fit in one line, whatever the device or its orientation.
        // ViewThatFits keeps the row's identity, so open swipe actions survive a rotation or fold.
        ViewThatFits(in: .horizontal) {
            HStack {
                stockElementNameAndActions
                stockElementDetails
                Spacer()
            }
            HStack {
                VStack(alignment: .leading) {
                    stockElementNameAndActions
                    stockElementDetails
                }
                Spacer()
            }
        }
    }

    var stockElementNameAndActions: some View {
        Text(stockElement.product?.name ?? "")
            .font(.headline)
    }

    var stockElementDetails: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            // The status is also spelled out, not only shown by the row's background color (HIG),
            // with the same wording and symbols as the stock filter.
            if let productStatus {
                // An HStack instead of a Label: in a list row, a Label's icon gets its own wide, tinted column.
                HStack(spacing: Spacing.xxSmall) {
                    Image(systemName: productStatus.getIconName())
                        .accessibilityHidden(true)
                    Text(productStatus.rawValue)
                }
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
            }
            // A flow layout, not an HStack: in a narrow row (the outer display of iPhone Duo, beside its vertical bar)
            // an HStack squeezes the texts until words break ("Pack / s"); this moves whole items to the next line.
            FlowLayout(spacing: Spacing.small) {
                Text("\(stockElement.amount.formattedAmount) \(quantityUnit?.getName(amount: stockElement.amount) ?? "")")
                if features.openedTracking, stockElement.amountOpened > 0 {
                    Text("\(stockElement.amountOpened.formattedAmount) opened")
                        .font(.caption)
                        .italic()
                }
                if stockElement.amount != stockElement.amountAggregated {
                    Text("Σ \(stockElement.amountAggregated.formattedAmount) \(quantityUnit?.getName(amount: stockElement.amountAggregated) ?? "")")
                        .foregroundStyle(Color(.GrocyColors.grocyGray))
                    if features.openedTracking, stockElement.amountOpenedAggregated > 0 {
                        Text("\(stockElement.amountOpenedAggregated.formattedAmount) opened")
                            .foregroundStyle(Color(.GrocyColors.grocyGray))
                            .font(.caption)
                            .italic()
                    }
                }
                if userSettings?.showIconOnStockOverviewPageWhenProductIsOnShoppingList ?? true,
                    item.isOnShoppingList
                {
                    Image(systemName: MySymbols.shoppingList)
                        .foregroundStyle(Color(.GrocyColors.grocyGray))
                        .accessibilityLabel(Text("This product is currently on a shopping list."))
                        .macHelp("This product is currently on a shopping list.")
                        .accessibilityLabel(Text("This product is currently on a shopping list."))
                }
                if !shows(.dueDate) {
                    EmptyView()
                } else if stockElement.bestBeforeDate == Date.neverOverdue {
                    Text("Never overdue")
                } else {
                    Text(formatDateAsString(stockElement.bestBeforeDate, showTime: false, localizationKey: localizationKey) ?? "")
                    Text(getRelativeDateAsText(stockElement.bestBeforeDate, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                        .italic()
                }
            }
            productDetails
            if shows(.productDescription), !item.productDescription.isEmpty {
                Text(item.productDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if shows(.userfields) {
                RowUserfieldsLine(values: userfields)
            }
        }
    }

    /// The product's further facts, the columns of the Mac's stock table. Only what's set is shown, and prices and
    /// energy only with their features, so a product without them keeps a short row.
    var productDetails: some View {
        RowDetailsLine {
            if shows(.productGroup), !item.productGroup.isEmpty {
                RowDetail("Product group", systemImage: MySymbols.productGroup, value: item.productGroup)
            }
            if shows(.parentProduct), !item.parentProduct.isEmpty {
                RowDetail("Parent product", systemImage: MySymbols.parentProduct, value: item.parentProduct)
            }
            if shows(.defaultLocation), !item.defaultLocation.isEmpty {
                RowDetail("Default location", systemImage: MySymbols.location, value: item.defaultLocation)
            }
            if shows(.defaultStore), !item.defaultStore.isEmpty {
                RowDetail("Default store", systemImage: MySymbols.store, value: item.defaultStore)
            }
            if shows(.minStockAmount), item.minStockAmount > 0 {
                RowDetail("Min. stock amount", systemImage: MySymbols.belowMinStock, value: item.minStockAmount.formattedAmount, showsTitle: true)
            }
            if shows(.lastPurchased), let lastPurchased = item.lastPurchased {
                RowDetail(
                    "Last purchased",
                    systemImage: MySymbols.purchase,
                    value: formatDateAsString(lastPurchased, showTime: false, localizationKey: localizationKey) ?? ""
                )
            }
            if shows(.value), item.value > 0 {
                RowDetail("Value", systemImage: MySymbols.price, value: grocyVM.getFormattedCurrency(amount: item.value), showsTitle: true)
            }
            if shows(.lastPrice), let lastPrice = item.lastPrice {
                RowDetail("Last price", systemImage: MySymbols.price, value: priceText(lastPrice), showsTitle: true)
            }
            if shows(.averagePrice), let averagePrice = item.averagePrice {
                RowDetail("Average price", systemImage: MySymbols.price, value: priceText(averagePrice), showsTitle: true)
            }
            if shows(.energy), item.caloriesPerStockQU > 0 {
                // The energy of the amount in stock, and per stock quantity unit like the table's two columns.
                let total = "\(item.calories.formattedEnergy) \(energyUnit)"
                let perUnit = "\(item.caloriesPerStockQU.formattedEnergy) \(energyUnit)"
                RowDetail(
                    "Energy",
                    systemImage: MySymbols.energy,
                    value: Text("\(total) (\(Text("\(perUnit) per \(quantityUnit?.name ?? "")")))")
                )
            }
        }
    }

    private func priceText(_ price: Double) -> Text {
        Text("\(grocyVM.getFormattedCurrency(amount: price)) per \(item.priceQuantityUnit)")
    }
}

#Preview(traits: .previewData) {
    List {
        StockTableRow(
            stockElement: StockElement(
                amount: 2,
                amountAggregated: 2,
                value: 3.5,
                bestBeforeDate: Calendar.current.date(byAdding: .day, value: 3, to: Date()),
                amountOpened: 1,
                amountOpenedAggregated: 1,
                productID: 1,
                product: MDProduct(id: 1, name: "Cookies")
            ),
            lookups: StockRowLookups(),
            userSettings: nil
        )
    }
    .environment(StockInteractionNavigationRouter())
}
