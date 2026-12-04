//
//  StockOverviewFilter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The stock overview's rules: which stock elements it lists for the search and the filters, how it groups them, and
/// their order. The view builds it from its settings and the synced data, once per update. Tested in
/// `StockOverviewFilterTests`.
struct StockOverviewFilter {
    var searchString: String = ""
    var productGroupID: Int? = nil
    /// The products in stock at the filtered location, or `nil` for every location.
    var productIDsAtLocation: Set<Int>? = nil
    var shoppingList: StockShoppingListFilter = .all
    var productIDsOnShoppingList: Set<Int> = []
    var status: ProductStatus = .all
    var grouping: StockGrouping = .none
    var sort: [KeyPathComparator<StockElement>] = []

    /// For the search, which also matches the parent product's name.
    var productNamesByID: [Int: String] = [:]
    // From Grocy's volatile stock.
    var dueProductIDs: Set<Int> = []
    var expiredProductIDs: Set<Int> = []
    var overdueProductIDs: Set<Int> = []
    var missingProductIDs: Set<Int> = []
    /// For the grouping by the last purchase.
    var lastPurchasedByProductID: [Int: Date] = [:]

    /// The filtered elements and the groups they're in, each group sorted.
    struct Result {
        var filtered: [StockElement] = []
        var grouped: [AnyHashable: [StockElement]] = [:]
    }

    /// Whether the overview lists the element.
    func includes(_ element: StockElement) -> Bool {
        guard !(element.product?.hideOnStockOverview ?? false) else { return false }
        let productID = element.productID

        if !searchString.isEmpty {
            let productNameMatches = element.product?.name.localizedStandardContains(searchString) ?? false
            let parentProductNameMatches =
                element.product?.parentProductID.flatMap { productNamesByID[$0]?.localizedStandardContains(searchString) } ?? false
            guard productNameMatches || parentProductNameMatches else { return false }
        }

        switch shoppingList {
        case .all: break
        case .onShoppingList: guard productIDsOnShoppingList.contains(productID) else { return false }
        case .notOnShoppingList: guard !productIDsOnShoppingList.contains(productID) else { return false }
        }

        if let productGroupID, element.product?.productGroupID != productGroupID {
            return false
        }
        if let productIDsAtLocation, !productIDsAtLocation.contains(productID) {
            return false
        }

        switch status {
        case .all: return true
        case .belowMinStock: return missingProductIDs.contains(productID)
        case .expiringSoon: return dueProductIDs.contains(productID)
        case .overdue: return overdueProductIDs.contains(productID) && !expiredProductIDs.contains(productID)
        case .expired: return expiredProductIDs.contains(productID)
        }
    }

    /// The key of the element's group.
    func groupKey(of element: StockElement) -> AnyHashable {
        switch grouping {
        case .none: ""
        case .productGroup: element.product?.productGroupID ?? 0
        case .nextDueDate: element.bestBeforeDate as AnyHashable
        case .lastPurchased: lastPurchasedByProductID[element.productID] as AnyHashable
        case .minStockAmount: element.product?.minStockAmount ?? 0
        case .parentProduct: element.product?.parentProductID ?? 0
        case .defaultLocation: element.product?.locationID ?? 0
        }
    }

    /// Filters, groups and sorts the elements. Elements a sync removed are skipped: reading them would crash.
    func apply(to elements: [StockElement]) -> Result {
        var grouped: [AnyHashable: [StockElement]] = [:]
        for element in elements where !element.isRemoved && includes(element) {
            grouped[groupKey(of: element), default: []].append(element)
        }
        for key in grouped.keys {
            grouped[key]?.sort(using: sort)
        }
        return Result(filtered: grouped.values.flatMap { $0 }, grouped: grouped)
    }
}
