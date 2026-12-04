//
//  GlobalSearchTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Global search")
struct GlobalSearchTests {
    @Test("The query is trimmed")
    func trimmed() {
        #expect(GlobalSearch("  milk ").query == "milk")
        #expect(GlobalSearch("   ").isEmpty)
    }

    @Test("Names match anywhere, without case and diacritics")
    func names() {
        let search = GlobalSearch("kase")
        #expect(search.matches("Bergkäse"))
        #expect(!search.matches("Milk"))
    }

    @Test("Products match by name or an exact barcode")
    func productsByBarcode() {
        let products = [MDProduct(id: 1, name: "Milk"), MDProduct(id: 2, name: "Bread")]
        let barcodes = [MDProductBarcode(id: 1, productID: 2, barcode: "4006381333931")]
        #expect(GlobalSearch("4006381333931").products(products, barcodes: barcodes).map(\.id) == [2])
        // Only exact barcodes: part of one doesn't find the product.
        #expect(GlobalSearch("400638").products(products, barcodes: barcodes).isEmpty)
        #expect(GlobalSearch("mil").products(products, barcodes: barcodes).map(\.id) == [1])
    }

    @Test("A matching parent product brings its child products")
    func childProducts() {
        let milk = MDProduct(id: 1, name: "Milk")
        let cheese = MDProduct(id: 2, name: "Cheese")
        cheese.parentProductID = 1
        let bread = MDProduct(id: 3, name: "Bread")
        let products = [milk, cheese, bread]
        #expect(GlobalSearch("milk").products(products, barcodes: []).map(\.id) == [1, 2])
        // Only downwards: a matching child doesn't bring its parent.
        #expect(GlobalSearch("chee").products(products, barcodes: []).map(\.id) == [2])
    }

    @Test("Quantity units also match their plural")
    func quantityUnitPlural() {
        let units = [MDQuantityUnit(id: 1, name: "Piece", namePlural: "Pieces"), MDQuantityUnit(id: 2, name: "Pack", namePlural: "Packs")]
        #expect(GlobalSearch("pieces").quantityUnits(units).map(\.id) == [1])
    }
}
