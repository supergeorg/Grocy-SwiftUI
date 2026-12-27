//
//  StockView.swift
//  grocy-ios
//
//  Created by Georg Meissner on 13.10.20.
//

import SwiftData
import SwiftUI

enum StockInteraction: Hashable, Identifiable {
    case purchaseProduct
    case consumeProduct
    case transferProduct
    case inventoryProduct
    case stockJournal
    case addToShL(stockElement: StockElement)
    case productPurchase(stockElement: StockElement)
    case productConsume(stockElement: StockElement)
    case productTransfer(stockElement: StockElement)
    case productInventory(stockElement: StockElement)
    case productOverview(stockElement: StockElement)
    case productJournal(stockElement: StockElement)
    case productJournalSummary(stockElement: StockElement)
    case productEntries(stockElement: StockElement)
    case productRecipes(stockElement: StockElement)
    case editProduct(stockElement: StockElement)
    /// The consume and transfer forms with one stock entry of the product selected, from that entry's menu.
    case stockEntryConsume(stockElement: StockElement, stockEntryID: String)
    case stockEntryTransfer(stockElement: StockElement, stockEntryID: String)

    var id: Self { self }

    /// The journal it shows, which opens in a window of its own on the Mac.
    var journalWindow: JournalWindow? {
        switch self {
        case .stockJournal: .stock(productID: nil)
        case .productJournal(let stockElement): .stock(productID: stockElement.productID)
        default: nil
        }
    }

    /// The product page it shows, which opens in a window of its own on the Mac.
    var productWindow: ProductWindow? {
        switch self {
        case .productOverview(let stockElement): .overview(productID: stockElement.productID)
        case .productEntries(let stockElement): .stockEntries(productID: stockElement.productID)
        default: nil
        }
    }

    /// The product's stock element, for the interactions of one product.
    private var stockElement: StockElement? {
        switch self {
        case .purchaseProduct, .consumeProduct, .transferProduct, .inventoryProduct, .stockJournal: nil
        case .addToShL(let element), .productPurchase(let element), .productConsume(let element), .productTransfer(let element),
            .productInventory(let element), .productOverview(let element), .productJournal(let element), .productJournalSummary(let element),
            .productEntries(let element),
            .productRecipes(let element), .editProduct(let element), .stockEntryConsume(let element, _), .stockEntryTransfer(let element, _):
            element
        }
    }

    /// The selected stock entry, for the interactions of one stock entry.
    private var stockEntryID: String? {
        switch self {
        case .stockEntryConsume(_, let stockEntryID), .stockEntryTransfer(_, let stockEntryID): stockEntryID
        default: nil
        }
    }

    /// The case without its element, to compare the kind of interaction.
    private var kind: Int {
        switch self {
        case .purchaseProduct: 0
        case .consumeProduct: 1
        case .transferProduct: 2
        case .inventoryProduct: 3
        case .stockJournal: 4
        case .addToShL: 5
        case .productPurchase: 6
        case .productConsume: 7
        case .productTransfer: 8
        case .productInventory: 9
        case .productOverview: 10
        case .productJournal: 11
        case .productEntries: 12
        case .productRecipes: 13
        case .editProduct: 14
        case .stockEntryConsume: 15
        case .stockEntryTransfer: 16
        case .productJournalSummary: 17
        }
    }

    // Compared by the element's identity, not its values: while a sheet is open, a stock sync can delete the element
    // (the product left the stock), and reading a deleted model's attributes crashes SwiftData.
    static func == (lhs: StockInteraction, rhs: StockInteraction) -> Bool {
        lhs.kind == rhs.kind && lhs.stockElement.map(ObjectIdentifier.init) == rhs.stockElement.map(ObjectIdentifier.init)
            && lhs.stockEntryID == rhs.stockEntryID
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(stockElement.map(ObjectIdentifier.init))
        hasher.combine(stockEntryID)
    }
}

enum StockGrouping: String, Codable, Sendable {
    case none, productGroup, nextDueDate, lastPurchased, minStockAmount, parentProduct, defaultLocation
}

enum StockSortCategory: String, Codable, Sendable {
    case name, dueDate, amount
}

enum StockSortOrderStorage: String, Codable, Sendable {
    case forward, reverse

    var sortOrder: SortOrder {
        self == .forward ? .forward : .reverse
    }

    init(from sortOrder: SortOrder) {
        self = sortOrder == .forward ? .forward : .reverse
    }
}

enum StockProductStatusStorage: String, Codable, Sendable {
    case all, belowMinStock, expiringSoon, overdue, expired

    var productStatus: ProductStatus {
        switch self {
        case .all:
            return .all
        case .belowMinStock:
            return .belowMinStock
        case .expiringSoon:
            return .expiringSoon
        case .overdue:
            return .overdue
        case .expired:
            return .expired
        }
    }

    init(from productStatus: ProductStatus) {
        switch productStatus {
        case .all:
            self = .all
        case .belowMinStock:
            self = .belowMinStock
        case .expiringSoon:
            self = .expiringSoon
        case .overdue:
            self = .overdue
        case .expired:
            self = .expired
        }
    }
}

@Observable
class StockInteractionNavigationRouter: JournalWindowPresenting {
    var presentedInteraction: StockInteraction?
    @ObservationIgnored var openJournalWindow: ((JournalWindow) -> Void)?
    /// Opens a product's overview or stock entries in a window on the Mac, set by `stockInteractionSheet`. Nil on iOS.
    @ObservationIgnored var openProductWindow: ((ProductWindow) -> Void)?

    func present(_ interaction: StockInteraction) {
        if let journal = interaction.journalWindow, let openJournalWindow {
            openJournalWindow(journal)
            return
        }
        if let productWindow = interaction.productWindow, let openProductWindow {
            openProductWindow(productWindow)
            return
        }
        presentedInteraction = interaction
    }

    func dismiss() {
        presentedInteraction = nil
    }
}

struct StockView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    @Query private var systemConfigList: [SystemConfig]
    @Query var userSettingsList: GrocyUserSettingsList
    var userSettings: GrocyUserSettings? {
        return userSettingsList.first
    }
    @State private var searchString: String = ""
    @State private var showingFilterSheet = false

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        /// The stock interaction sheets zoom out of the toolbar buttons that open them.
        @Namespace private var stockInteractionTransition
    #endif

    @Environment(DeepLinkManager.self) var deepLinkManager
    @Environment(\.grocyFeatures) private var features

    @AppStorage("StockView.stockGrouping") private var stockGrouping: StockGrouping = .none
    @AppStorage("StockView.sortCategory") private var sortCategory: StockSortCategory = .name
    @AppStorage("StockView.sortOrder") private var storageSortOrder: StockSortOrderStorage = .forward
    @AppStorage("StockView.filteredLocationID") private var filteredLocationID: Int?
    @AppStorage("StockView.filteredProductGroupID") private var filteredProductGroupID: Int?
    @AppStorage("StockView.filteredShoppingList") private var filteredShoppingList: StockShoppingListFilter = .all
    @AppStorage("StockView.filteredStatus") private var storageFilteredStatus: StockProductStatusStorage = .all
    #if os(macOS)
        @AppStorage("StockView.macLayout") private var stockLayout: TableLayout = .table
    #endif

    private var sortOrder: SortOrder {
        storageSortOrder.sortOrder
    }

    private var sortOrderBinding: Binding<SortOrder> {
        Binding(
            get: { self.sortOrder },
            set: { self.storageSortOrder = StockSortOrderStorage(from: $0) }
        )
    }

    private var filteredStatus: ProductStatus {
        storageFilteredStatus.productStatus
    }

    private var filteredStatusBinding: Binding<ProductStatus> {
        Binding(
            get: { self.filteredStatus },
            set: { self.storageFilteredStatus = StockProductStatusStorage(from: $0) }
        )
    }

    private func clearFilters() {
        storageFilteredStatus = .all
        filteredLocationID = nil
        filteredProductGroupID = nil
        filteredShoppingList = .all
    }

    private var numFilters: Int {
        var filterCount = 0
        if filteredStatus != .all { filterCount += 1 }
        if features.locationTracking, filteredLocationID != nil { filterCount += 1 }
        if filteredProductGroupID != nil { filterCount += 1 }
        if filteredShoppingList != .all { filterCount += 1 }
        return filterCount
    }

    @State private var stockInteractionRouter = StockInteractionNavigationRouter()

    /// What the overview shows, read from the store at once. The body only reads this: when it read thousands of elements and
    /// products itself, each of a sync's saves made it read all of them again, and SwiftUI observe every one (#390).
    ///
    /// A class like `StockListCache`.
    private final class StockData {
        var stock: Stock = []
        /// The products that aren't in stock but belong in the overview, as empty stock elements.
        var missingStock: Stock = []
        var productIDs: [Int] = []
        var totalValue: Double = 0
        var productNamesByID: [Int: String] = [:]
        var productGroupNamesByID: [Int: String] = [:]
        var locationNamesByID: [Int: String] = [:]
        var productIDsOnShoppingList: Set<Int> = []
        var dueProductIDs: Set<Int> = []
        var overdueProductIDs: Set<Int> = []
        var expiredProductIDs: Set<Int> = []
        var missingProductIDs: Set<Int> = []
        /// The numbers of the filter capsules, `nil` before the first load.
        var statusCounts: (expiringSoon: Int, overdue: Int, expired: Int, belowMinStock: Int)?
        var lookups = StockRowLookups()
    }

    @State private var data = StockData()

    /// The types `StockData` is read from.
    private static let dataTypes: [any PersistentModel.Type] = [
        StockElement.self, MDProduct.self, MDProductGroup.self, MDLocation.self, MDStore.self, MDQuantityUnit.self, MDQuantityUnitConversion.self,
        ShoppingListItem.self, VolatileStock.self, GrocyUserSettings.self, StockLocation.self,
    ]

    /// The filtered and grouped stock.
    ///
    /// A class, and replaced rather than changed: SwiftUI compares the values of a view's state at every update, a struct field
    /// by field. That compared all attributes of thousands of elements, and read elements a sync had deleted, which crashes
    /// SwiftData ("backing data was detached from a context"). Objects of a class are only compared by reference.
    private final class StockListCache {
        let filtered: [StockElement]
        let grouped: [AnyHashable: [StockListItem]]

        init(filtered: [StockElement] = [], grouped: [AnyHashable: [StockListItem]] = [:]) {
            self.filtered = filtered
            self.grouped = grouped
        }
    }

    /// An element with the ID of its row. With the ID read from the element, SwiftUI observed every product of the list, not
    /// only the visible ones, and compared all their attributes at each update.
    private struct StockListItem: Identifiable, Equatable {
        let id: Int
        let element: StockElement

        static func == (lhs: StockListItem, rhs: StockListItem) -> Bool {
            lhs.id == rhs.id && lhs.element === rhs.element
        }
    }

    // Cached filtered/grouped results to prevent blocking during filter changes
    @State private var cachedStockList = StockListCache()
    /// The products' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.stockOverview)

    private let dataToUpdate: [ObjectEntities] = {
        [
            .products, .shopping_locations, .locations, .product_groups, .quantity_units, .shopping_lists, .shopping_list, .stock, .stock_current_locations,
            // The last purchased, last price and average price of the rows (and the Mac table's columns).
            .products_last_purchased, .products_average_price, .quantity_unit_conversions,
        ]
    }()
    private let additionalDataToUpdate: [AdditionalEntities] = [.stock, .volatileStock, .system_config, .user_settings]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    var numExpiringSoon: Int? {
        data.statusCounts?.expiringSoon
    }

    var numOverdue: Int? {
        data.statusCounts?.overdue
    }

    var numExpired: Int? {
        data.statusCounts?.expired
    }

    var numBelowStock: Int? {
        data.statusCounts?.belowMinStock
    }

    /// Grocy's "stock_overview_show_all_out_of_stock_products": list every active product, not only those in stock
    /// or below their minimum stock amount.
    private var showsAllOutOfStockProducts: Bool {
        userSettings?.stockOverviewShowAllOutOfStockProducts ?? false
    }

    /// Reads everything the overview shows from the store. Synchronous, so the rows are there in the first layout.
    private func reloadData() {
        func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T> = FetchDescriptor()) -> [T] {
            (try? modelContext.fetch(descriptor)) ?? []
        }
        let stock = fetch(FetchDescriptor<StockElement>(predicate: #Predicate { $0.amountAggregated > 0 }))
        let products: MDProducts = fetch()
        let productGroups: MDProductGroups = fetch()
        let locations: MDLocations = fetch()
        let shoppingList: [ShoppingListItem] = fetch()
        let volatileStock = fetch(FetchDescriptor<VolatileStock>()).first

        let lookups = StockRowLookups(
            quantityUnits: fetch(),
            productGroups: productGroups,
            products: products,
            shoppingList: shoppingList,
            volatileStock: volatileStock,
            dueDateTracking: features.dueDateTracking,
            locations: locations,
            stores: fetch()
        )
        lookups.quantityUnitConversions = fetch()

        let data = StockData()
        data.lookups = lookups
        data.stock = stock
        data.productIDs = stock.map(\.productID)
        data.totalValue = stock.reduce(0) { $0 + $1.value }
        data.missingStock = missingStock(products: products, lookups: lookups, volatileStock: volatileStock, stockProductIDs: Set(data.productIDs))
        data.productNamesByID = lookups.productsByID.mapValues(\.name)
        data.productGroupNamesByID = lookups.productGroupsByID.mapValues(\.name)
        data.locationNamesByID = lookups.locationNamesByID
        data.productIDsOnShoppingList = lookups.productIDsOnShoppingList
        if let volatileStock {
            let due = volatileStock.dueProducts.map(\.productID)
            let overdue = volatileStock.overdueProducts.map(\.productID)
            let expired = volatileStock.expiredProducts.map(\.productID)
            let missing = volatileStock.missingProducts.map(\.productID)
            data.statusCounts = (due.count, overdue.count, expired.count, missing.count)
            data.dueProductIDs = Set(due)
            data.overdueProductIDs = Set(overdue)
            data.expiredProductIDs = Set(expired)
            data.missingProductIDs = Set(missing)
        }
        self.data = data
        updatePrices()
        computeFilteredAndGroupedStock()
    }

    /// The last purchases and average prices, which are only kept in memory. Followed by `computeFilteredAndGroupedStock()`,
    /// which redraws the rows.
    private func updatePrices() {
        data.lookups.lastPurchasedByProductID = Dictionary(
            grocyVM.productsLastPurchased.map { ($0.productID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        data.lookups.averagePriceByProductID = Dictionary(
            grocyVM.productsAveragePrice.compactMap { average in average.price.map { (average.productID, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// The products that aren't in stock but belong in the overview, as empty stock elements: those below their minimum
    /// stock amount and, with `showsAllOutOfStockProducts`, every other active product.
    private func missingStock(products: MDProducts, lookups: StockRowLookups, volatileStock: VolatileStock?, stockProductIDs: Set<Int>) -> Stock {
        let missingProducts = volatileStock?.missingProducts ?? []
        var elements: Stock = missingProducts.filter { !$0.isPartlyInStock && !stockProductIDs.contains($0.productID) }.compactMap { missingProduct in
            lookups.productsByID[missingProduct.productID].map(StockElement.init(notInStock:))
        }
        if showsAllOutOfStockProducts {
            let listedProductIDs = stockProductIDs.union(elements.map(\.productID))
            elements += products.filter { $0.active && !listedProductIDs.contains($0.id) }.map(StockElement.init(notInStock:))
        }
        return elements
    }

    // The cache can still hold elements a sync removed since it was computed (their product left the stock);
    // their attributes can't be read anymore, so they're left out until the next computation.
    var filteredAndSearchedStock: [StockElement] {
        cachedStockList.filtered.filter { !$0.isRemoved }
    }

    private var groupedStock: [AnyHashable: [StockListItem]] {
        cachedStockList.grouped.compactMapValues { elements in
            let live = elements.filter { !$0.element.isRemoved }
            return live.isEmpty ? nil : live
        }
    }

    /// Applies the filter a widget link asked for.
    private func applyPendingFilter() {
        guard let filter = deepLinkManager.takeStockFilter() else { return }
        storageFilteredStatus = StockProductStatusStorage(from: filter)
    }

    /// The overview's rules with the current settings and data. Built on the main actor: a later task could read
    /// elements that a sync deleted in between, which crashes SwiftData.
    private var stockOverviewFilter: StockOverviewFilter {
        var filter = StockOverviewFilter()
        filter.searchString = searchString
        // A location filter stored before location tracking was turned off on the server no longer applies.
        if features.locationTracking, let filteredLocationID {
            // Fetched only here and not queried by the view, which would fetch all of them again after every save.
            let descriptor = FetchDescriptor<StockLocation>(predicate: #Predicate { $0.amount > 0 && $0.locationID == filteredLocationID })
            filter.productIDsAtLocation = Set(((try? modelContext.fetch(descriptor)) ?? []).map(\.productID))
        }
        filter.productGroupID = filteredProductGroupID
        filter.shoppingList = filteredShoppingList
        filter.productIDsOnShoppingList = data.productIDsOnShoppingList
        filter.status = filteredStatus
        filter.grouping = stockGrouping
        filter.sortCategory = sortCategory
        filter.sortOrder = sortOrder
        filter.productNamesByID = data.productNamesByID
        // Built once per pass, not per element: with "show all out of stock products" the overview has an element for every
        // product, and per-element scans of these lists made a pass quadratic.
        filter.dueProductIDs = data.dueProductIDs
        filter.expiredProductIDs = data.expiredProductIDs
        filter.overdueProductIDs = data.overdueProductIDs
        filter.missingProductIDs = data.missingProductIDs
        if stockGrouping == .lastPurchased {
            // Fetched only for this grouping, like the locations above: a household can have tens of thousands of entries.
            for entry in (try? modelContext.fetch(FetchDescriptor<StockEntry>())) ?? [] {
                guard let purchasedDate = entry.purchasedDate else { continue }
                if let known = filter.lastPurchasedByProductID[entry.productID], known >= purchasedDate { continue }
                filter.lastPurchasedByProductID[entry.productID] = purchasedDate
            }
        }
        return filter
    }

    private func computeFilteredAndGroupedStock() {
        // A sync can have removed elements since they were read.
        let result = stockOverviewFilter.apply(to: (data.stock + data.missingStock).filter { !$0.isRemoved })
        cachedStockList = StockListCache(
            filtered: result.filtered,
            grouped: result.grouped.mapValues { $0.map { StockListItem(id: $0.productID, element: $0) } }
        )
    }

    /// Whether the groups are keyed by the ID of an object (product group, parent product, location), whose name the header shows.
    private var isGroupedByObject: Bool {
        stockGrouping == .productGroup || stockGrouping == .parentProduct || stockGrouping == .defaultLocation
    }

    /// The names of the objects the groups are keyed by, or nil when the stock isn't grouped by an object.
    private var groupNamesByID: [Int: String]? {
        switch stockGrouping {
        case .productGroup:
            return data.productGroupNamesByID
        case .parentProduct:
            return data.productNamesByID
        case .defaultLocation:
            return data.locationNamesByID
        default:
            return nil
        }
    }

    /// The groups of the stock in their order, each with its header (none when the stock isn't grouped).
    private var sortedStockGroups: [(key: AnyHashable, header: Text?, elements: [StockListItem])] {
        let groupNamesByID = self.groupNamesByID
        let groupName: (AnyHashable) -> String? = { key in
            guard let id = key as? Int else { return nil }
            return groupNamesByID?[id]
        }
        let sortedGroups = Array(groupedStock).sorted { a, b in
            if let dateA = a.key as? Date, let dateB = b.key as? Date { return dateA < dateB }
            if let numA = a.key as? Double, let numB = b.key as? Double { return numA < numB }
            if groupNamesByID != nil {
                // Named groups by name, the ungrouped elements last
                switch (groupName(a.key), groupName(b.key)) {
                case (let nameA?, let nameB?):
                    return nameA.localizedStandardCompare(nameB) == .orderedAscending
                case (.some, nil):
                    return true
                default:
                    return false
                }
            }
            return String(describing: a.key) < String(describing: b.key)
        }
        let dateFormatter = CachedFormatter.dateFormatter(dateStyle: .medium)

        return sortedGroups.map { groupKey, groupElements in
            let header: Text? = {
                if isGroupedByObject {
                    if let name = groupName(groupKey) {
                        return Text(name).bold()
                    } else {
                        return Text("Ungrouped").italic()
                    }
                } else if stockGrouping == .none {
                    return nil
                } else if stockGrouping == .minStockAmount, let numValue = groupKey as? Double {
                    return Text(numValue.formatted(.number.precision(.fractionLength(0)))).bold()
                } else if stockGrouping == .nextDueDate || stockGrouping == .lastPurchased {
                    if let date = groupKey as? Date {
                        return Text(dateFormatter.string(from: date)).bold()
                    } else if groupKey is NSNull {
                        return Text("Unknown").italic()
                    } else {
                        return Text(String(describing: groupKey)).bold()
                    }
                } else {
                    return Text(groupKey as? String ?? String(describing: groupKey)).bold()
                }
            }()
            return (key: groupKey, header: header, elements: groupElements)
        }
    }

    var stockListContent: some View {
        let rowLookups = data.lookups
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        let energyUnit = systemConfigList.first?.energyUnit ?? "kcal"
        return ForEach(sortedStockGroups, id: \.key) { group in
            Section(
                content: {
                    ForEach(group.elements) { item in
                        StockTableRow(
                            stockElement: item.element,
                            lookups: rowLookups,
                            userSettings: userSettings,
                            userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: item.id),
                            energyUnit: energyUnit
                        )
                    }
                },
                header: {
                    if let header = group.header {
                        header
                    }
                }
            )
        }
    }

    /// The subtitle under the title (in the title bar on the Mac), like Grocy's web stock overview: the number of products
    /// in stock and, with price tracking, their total value ("2 products, $11.92 total value").
    private var stockSummary: Text {
        guard features.stockPriceTracking else {
            return Text("\(data.stock.count) products")
        }
        let totalValue = grocyVM.getFormattedCurrency(amount: data.totalValue)
        return Text("\(data.stock.count) products, \(totalValue) total value")
    }

    #if os(macOS)
        /// The stock as a table (experimental), with the same groups, filters and search as the list.
        private var stockTable: some View {
            let rowLookups = data.lookups
            let groups = sortedStockGroups.map { group in
                StockTableGroup(
                    id: group.key,
                    header: group.header,
                    items: group.elements.map { StockTableItem(stockElement: $0.element, lookups: rowLookups) }
                )
            }
            return StockOverviewTableView(
                groups: groups,
                stockElementsByProductID: Dictionary(
                    filteredAndSearchedStock.map { ($0.productID, $0) },
                    uniquingKeysWith: { first, _ in first }
                ),
                quantityUnitsByID: rowLookups.quantityUnitsByID,
                showsShoppingListIcon: userSettings?.showIconOnStockOverviewPageWhenProductIsOnShoppingList ?? true,
                sortCategory: $sortCategory,
                sortOrder: sortOrderBinding
            )
        }

        private var layoutPicker: some View {
            TableLayoutPicker(layout: $stockLayout)
        }
    #endif

    // The capsules float in a bar above the list (the navigation layer), so their glass isn't drawn inside a list row
    private var filterCapsules: some View {
        StockFilterActionsView(
            filteredStatus: filteredStatusBinding,
            numExpiringSoon: numExpiringSoon,
            numOverdue: numOverdue,
            numExpired: numExpired,
            numBelowStock: numBelowStock
        )
    }

    /// The stock actions of the toolbar, in the order of the bar (purchase ends up at the trailing edge).
    private var stockActions: [StockInteraction] {
        features.locationTracking
            ? [.inventoryProduct, .transferProduct, .consumeProduct, .purchaseProduct]
            : [.inventoryProduct, .consumeProduct, .purchaseProduct]
    }

    private func stockActionButton(_ interaction: StockInteraction) -> some View {
        Button {
            stockInteractionRouter.present(interaction)
        } label: {
            switch interaction {
            case .inventoryProduct:
                Label("Inventory", systemImage: MySymbols.inventory)
                    .macHelp("Inventory")
            case .transferProduct:
                Label("Transfer", systemImage: MySymbols.transfer)
                    .macHelp("Transfer")
            case .consumeProduct:
                Label("Consume", systemImage: MySymbols.consume)
                    .macHelp("Consume")
            case .purchaseProduct:
                Label("Purchase", systemImage: MySymbols.purchase)
                    .macHelp("Purchase")
            default: EmptyView()
            }
        }
    }

    private var stockList: some View {
        List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            stockListContent
        }
        .tableUserfieldValues($rowUserfields, objectIDs: data.productIDs)
    }

    @ViewBuilder
    private var stockContent: some View {
        #if os(macOS)
            if stockLayout == .table {
                stockTable
                    .overlay {
                        if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                            ServerProblemView()
                        }
                    }
            } else {
                stockList
            }
        #else
            stockList
        #endif
    }

    // The body is split in three parts, so the compiler can type-check each in reasonable time.
    private var stockWithLifecycle: some View {
        // A group, so the list or the table gets the overlay, the toolbar and the sheets.
        Group {
            stockContent
        }
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if data.stock.isEmpty && data.missingStock.isEmpty {
                    EmptyDataView(additionalObjects: [.stock, .volatileStock]) {
                        ContentUnavailableView {
                            Label("Stock is empty.", systemImage: MySymbols.stockOverview)
                        } actions: {
                            Button("Purchase") {
                                stockInteractionRouter.present(.purchaseProduct)
                            }
                        }
                    }
                } else if !cachedStockList.filtered.contains(where: { !$0.isRemoved }) {
                    if numFilters > 0 {
                        // Say that filters hide products, so a product that exists isn't taken for missing (#253).
                        ContentUnavailableView {
                            Label("No products", systemImage: MySymbols.filter)
                        } description: {
                            Text("No product matches the filters.")
                        } actions: {
                            Button("Clear filter", action: clearFilters)
                        }
                    } else {
                        ContentUnavailableView.search
                    }
                }
            }
        }
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .floatingTopBar {
            filterCapsules
                .padding(.vertical, Spacing.small)
        }
        .navigationTitle("Stock overview")
        .actionFailureAlert()
        .navigationSubtitle(stockSummary)
        .searchable(text: $searchString)
        .animation(.default, value: filteredStatus)
        // It reads the saved stock right away, so the rows are there in the first layout: on macOS, rows a list gets later
        // in a split view's detail keep the estimated height and width until the window is resized.
        .onStoreChange(of: Self.dataTypes, perform: reloadData)
        .task {
            await updateData()
            applyPendingFilter()
        }
        .onChange(of: deepLinkManager.pendingStockFilter) {
            applyPendingFilter()
        }
    }

    private var stockWithRefreshes: some View {
        stockWithLifecycle
            .onChange(of: filteredLocationID) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: filteredProductGroupID) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: filteredShoppingList) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: storageFilteredStatus) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: searchString) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: stockGrouping) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: sortCategory) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: storageSortOrder) { _, _ in
                computeFilteredAndGroupedStock()
            }
            .onChange(of: showsAllOutOfStockProducts) { _, _ in
                reloadData()
            }
            .onChange(of: features.dueDateTracking) { _, _ in
                reloadData()
            }
            .onChange(of: grocyVM.productsLastPurchased) { _, _ in
                updatePrices()
                computeFilteredAndGroupedStock()
            }
            .onChange(of: grocyVM.productsAveragePrice) { _, _ in
                updatePrices()
                computeFilteredAndGroupedStock()
            }
    }

    var body: some View {
        stockWithRefreshes
            .toolbar(content: {
                ToolbarItemGroup(placement: .listOptions) {
                    Button(action: { showingFilterSheet = true }) {
                        Label("Filter", systemImage: MySymbols.filter)
                            .macHelp("Filter")
                    }
                    .badge(numFilters)
                    sortMenu
                }
                #if os(macOS)
                    ToolbarItem(placement: .listOptions) {
                        layoutPicker
                    }
                #endif
                #if os(iOS)
                    ToolbarSpacer(.fixed)
                #endif
                ToolbarItem(placement: .journal) {
                    Button(
                        action: {
                            stockInteractionRouter.present(.stockJournal)
                        },
                        label: {
                            Label("Stock journal", systemImage: MySymbols.stockJournal)
                                .macHelp("Stock journal")
                        }
                    )
                }
                #if os(iOS)
                    .matchedTransitionSource(id: StockInteractionZoom.journalSourceID, in: stockInteractionTransition)
                #endif
                #if os(macOS)
                    MacReloadToolbarItems(isShown: stockLayout == .table) { await updateData() }
                #endif
                #if os(iOS)
                    // In the journal's place, so it keeps the journal and the actions apart.
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    // The iPhone bar has room for one button here: the four actions share a menu instead of
                    // spilling three of them into an overflow menu.
                    // Also primary items, after the journal, so the more important actions are at the trailing end.
                    if horizontalSizeClass == .compact {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                ForEach(stockActions.reversed(), id: \.self) { interaction in
                                    stockActionButton(interaction)
                                }
                            } label: {
                                Label("Stock actions", systemImage: MySymbols.stockActions)
                                    .macHelp("Stock actions")
                            }
                        }
                        .matchedTransitionSource(id: StockInteractionZoom.actionsSourceID, in: stockInteractionTransition)
                    } else {
                        ToolbarItemGroup(placement: .primaryAction) {
                            ForEach(stockActions, id: \.self) { interaction in
                                stockActionButton(interaction)
                            }
                        }
                    }
                #else
                    ToolbarItemGroup(placement: .primaryAction) {
                        ForEach(stockActions, id: \.self) { interaction in
                            stockActionButton(interaction)
                        }
                    }
                #endif
            })
            #if os(iOS)
                .stockInteractionSheet(
                    router: stockInteractionRouter,
                    zoom: horizontalSizeClass == .compact ? StockInteractionZoom(namespace: stockInteractionTransition) : nil
                )
            #else
                .stockInteractionSheet(router: stockInteractionRouter)
            #endif
            .stockEntriesDestination()
            .filterSheet(isPresented: $showingFilterSheet, activeFilters: numFilters) {
                StockFilterView(
                    filteredLocationID: $filteredLocationID,
                    filteredProductGroupID: $filteredProductGroupID,
                    filteredStatus: filteredStatusBinding,
                    filteredShoppingList: $filteredShoppingList
                )
            } onClear: {
                filteredLocationID = nil
                filteredProductGroupID = nil
                storageFilteredStatus = .all
                filteredShoppingList = .all
            }
    }

    var sortMenu: some View {
        Menu(
            content: {
                Picker(
                    "Group by",
                    systemImage: MySymbols.groupBy,
                    selection: $stockGrouping,
                    content: {
                        Label("None", systemImage: MySymbols.product)
                            .labelStyle(.titleAndIcon)
                            .tag(StockGrouping.none)
                        Label("Product group", systemImage: MySymbols.productGroup)
                            .labelStyle(.titleAndIcon)
                            .tag(StockGrouping.productGroup)
                        if features.dueDateTracking {
                            Label("Next due date", systemImage: MySymbols.date)
                                .labelStyle(.titleAndIcon)
                                .tag(StockGrouping.nextDueDate)
                        }
                        Label("Last purchased", systemImage: MySymbols.date)
                            .labelStyle(.titleAndIcon)
                            .tag(StockGrouping.lastPurchased)
                        Label("Min. stock amount", systemImage: MySymbols.amount)
                            .labelStyle(.titleAndIcon)
                            .tag(StockGrouping.minStockAmount)
                        Label("Parent product", systemImage: MySymbols.parentProduct)
                            .labelStyle(.titleAndIcon)
                            .tag(StockGrouping.parentProduct)
                        if features.locationTracking {
                            Label("Default location", systemImage: MySymbols.location)
                                .labelStyle(.titleAndIcon)
                                .tag(StockGrouping.defaultLocation)
                        }
                    }
                )
                #if os(iOS)
                    .pickerStyle(.menu)
                #else
                    .pickerStyle(.inline)
                #endif

                Picker(
                    "Sort category",
                    systemImage: MySymbols.sortCategory,
                    selection: $sortCategory,
                    content: {
                        Label("Name", systemImage: MySymbols.name)
                            .labelStyle(.titleAndIcon)
                            .tag(StockSortCategory.name)
                        if features.dueDateTracking {
                            Label("Due date", systemImage: MySymbols.date)
                                .labelStyle(.titleAndIcon)
                                .tag(StockSortCategory.dueDate)
                        }
                        Label("Amount", systemImage: MySymbols.amount)
                            .labelStyle(.titleAndIcon)
                            .tag(StockSortCategory.amount)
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
                    selection: sortOrderBinding,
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
        StockView()
    }
    .environment(DeepLinkManager())
}
