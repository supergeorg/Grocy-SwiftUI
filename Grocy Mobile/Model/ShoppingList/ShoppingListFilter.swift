//
//  ShoppingListFilter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The shopping list's rules for which items it shows: the status filter and the search. Tested in `ShoppingListFilterTests`.
struct ShoppingListFilter {
    var status: ShoppingListStatus = .all
    var searchString: String = ""

    /// Whether the item is marked as below the min. stock amount: its product needs more than the item's amount.
    static func isBelowMinStock(_ item: ShoppingListItem, product: MDProduct?) -> Bool {
        guard let product else { return false }
        return product.minStockAmount > item.amount
    }

    /// Whether the list shows the item. The search matches the product's name; items without a product (notes) only
    /// show without a search.
    func includes(_ item: ShoppingListItem, product: MDProduct?) -> Bool {
        let passesStatus: Bool =
            switch status {
            case .all: true
            case .belowMinStock: Self.isBelowMinStock(item, product: product)
            case .done: item.done
            case .undone: !item.done
            }
        guard passesStatus else { return false }
        guard !searchString.isEmpty else { return true }
        return product?.name.localizedCaseInsensitiveContains(searchString) ?? false
    }

    func apply(to items: [ShoppingListItem], productsByID: [Int: MDProduct]) -> [ShoppingListItem] {
        items.filter { includes($0, product: $0.productID.flatMap { productsByID[$0] }) }
    }
}
