//
//  ShoppingListFilterTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Shopping list filter")
struct ShoppingListFilterTests {
    private func milk(minStock: Double) -> MDProduct {
        let product = MDProduct(id: 1, name: "Milk")
        product.minStockAmount = minStock
        return product
    }

    @Test("Below min. stock: the product needs more than the item's amount")
    func belowMinStock() {
        #expect(ShoppingListFilter.isBelowMinStock(ShoppingListItem(productID: 1, amount: 1), product: milk(minStock: 2)))
        #expect(!ShoppingListFilter.isBelowMinStock(ShoppingListItem(productID: 1, amount: 2), product: milk(minStock: 2)))
        #expect(!ShoppingListFilter.isBelowMinStock(ShoppingListItem(note: "Note"), product: nil))
    }

    @Test("Done and undone")
    func doneStatus() {
        let done = ShoppingListItem(id: 1, productID: 1, done: true)
        let open = ShoppingListItem(id: 2, productID: 1, done: false)
        let products = [1: milk(minStock: 0)]
        #expect(ShoppingListFilter(status: .done).apply(to: [done, open], productsByID: products).map(\.id) == [1])
        #expect(ShoppingListFilter(status: .undone).apply(to: [done, open], productsByID: products).map(\.id) == [2])
        #expect(ShoppingListFilter(status: .all).apply(to: [done, open], productsByID: products).count == 2)
    }

    @Test("The search matches product names and leaves out notes")
    func search() {
        let item = ShoppingListItem(id: 1, productID: 1)
        let note = ShoppingListItem(id: 2, note: "Milk for the cake")
        let products = [1: milk(minStock: 0)]
        #expect(ShoppingListFilter(searchString: "mil").apply(to: [item, note], productsByID: products).map(\.id) == [1])
        #expect(ShoppingListFilter().apply(to: [item, note], productsByID: products).count == 2)
    }
}
