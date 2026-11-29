//
//  ProductMergeIntegrationTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation
import SwiftData
import Testing

@testable import Grocy_Mobile

/// Merging two products (`GrocyViewModel.mergeProducts`), against a real Grocy server.
@MainActor
@Suite(
    "Product merge against a real Grocy server",
    .tags(.integration),
    .serialized,
    .enabled(if: GrocyTestServer.isConfigured, GrocyTestServer.notConfiguredComment)
)
struct ProductMergeIntegrationTests {
    let grocyVM: GrocyViewModel
    let container: ModelContainer
    let profileContainer: ModelContainer

    init() async throws {
        (grocyVM, container, profileContainer) = try await GrocyTestServer.makeLoggedInViewModel()
    }

    @Test("The removed product's barcodes move to the kept product, and the removed product is deleted")
    func mergeMovesBarcodes() async throws {
        let suffix = UUID().uuidString.prefix(8)
        await grocyVM.requestData(objects: [.locations, .quantity_units, .products, .product_barcodes])
        let location = MDLocation(id: try grocyVM.findNextID(.locations), name: "Merge location \(suffix)")
        _ = try await grocyVM.postMDObject(object: .locations, content: location)
        let unit = MDQuantityUnit(id: try grocyVM.findNextID(.quantity_units), name: "Merge unit \(suffix)")
        _ = try await grocyVM.postMDObject(object: .quantity_units, content: unit)
        func product(_ id: Int, _ name: String) -> MDProduct {
            MDProduct(id: id, name: name, locationID: location.id, quIDPurchase: unit.id, quIDStock: unit.id, quIDConsume: unit.id, quIDPrice: unit.id)
        }
        let keep = product(try grocyVM.findNextID(.products), "Merge keep \(suffix)")
        _ = try await grocyVM.postMDObject(object: .products, content: keep)
        let remove = product(keep.id + 1, "Merge remove \(suffix)")
        _ = try await grocyVM.postMDObject(object: .products, content: remove)
        let barcode = MDProductBarcode(id: try grocyVM.findNextID(.product_barcodes), productID: remove.id, barcode: "merge-\(suffix)")
        _ = try await grocyVM.postMDObject(object: .product_barcodes, content: barcode)

        do {
            try await grocyVM.mergeProducts(keepID: keep.id, removeID: remove.id)

            let barcodes: MDProductBarcodes = try await grocyVM.grocyApi.getObject(object: .product_barcodes)
            #expect(barcodes.first(where: { $0.barcode == barcode.barcode })?.productID == keep.id)
            let products: MDProducts = try await grocyVM.grocyApi.getObject(object: .products)
            #expect(products.contains(where: { $0.id == keep.id }))
            #expect(!products.contains(where: { $0.id == remove.id }))

            grocyVM.timeStampsObjects[.products] = nil
            await grocyVM.requestData(objects: [.products])
            let removeID = remove.id
            let cached = try container.mainContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { $0.id == removeID }))
            #expect(cached.isEmpty)
        } catch {
            await delete(products: [keep, remove], unit: unit, location: location)
            throw error
        }
        await delete(products: [keep, remove], unit: unit, location: location)
    }

    @Test("Merging a product with itself fails")
    func mergeWithItselfFails() async throws {
        await #expect(throws: (any Error).self) {
            try await grocyVM.mergeProducts(keepID: 999_999, removeID: 999_999)
        }
    }

    private func delete(products: [MDProduct], unit: MDQuantityUnit, location: MDLocation) async {
        for product in products {
            try? await grocyVM.deleteMDObject(object: .products, id: product.id)
        }
        try? await grocyVM.deleteMDObject(object: .quantity_units, id: unit.id)
        try? await grocyVM.deleteMDObject(object: .locations, id: location.id)
    }
}
