//
//  ProductPictureIntegrationTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers

@testable import Grocy_Mobile

/// Uploading, replacing and deleting a product picture (`ProductPictureStore`), against a real Grocy server.
@MainActor
@Suite(
    "Product picture against a real Grocy server",
    .tags(.integration),
    .serialized,
    .enabled(if: GrocyTestServer.isConfigured, GrocyTestServer.notConfiguredComment)
)
struct ProductPictureIntegrationTests {
    let grocyVM: GrocyViewModel
    let container: ModelContainer
    let profileContainer: ModelContainer

    init() async throws {
        (grocyVM, container, profileContainer) = try await GrocyTestServer.makeLoggedInViewModel()
    }

    /// A small PNG, as it would come from a file on the Mac.
    private func pngData() throws -> Data {
        let context = try #require(
            CGContext(
                data: nil,
                width: 64,
                height: 48,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// The status and contents of a product picture on the server, read without the URL cache: a file downloaded
    /// before it was deleted would otherwise still be found.
    private func serverFile(_ fileName: String) async throws -> (status: Int, data: Data) {
        let serverURL = try #require(GrocyTestServer.url)
        let encoded = Data(fileName.utf8).base64EncodedString()
        let url = try #require(URL(string: "\(serverURL)/api/files/productpictures/\(encoded)"))
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.setValue(GrocyTestServer.apiKey, forHTTPHeaderField: "GROCY-API-KEY")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return (try #require(response as? HTTPURLResponse).statusCode, data)
    }

    @Test("A picture is uploaded as JPEG, replaced and deleted with the product")
    func uploadReplaceDelete() async throws {
        let suffix = UUID().uuidString.prefix(8)
        await grocyVM.requestData(objects: [.locations, .quantity_units, .products])
        let location = MDLocation(id: try grocyVM.findNextID(.locations), name: "Picture location \(suffix)")
        _ = try await grocyVM.postMDObject(object: .locations, content: location)
        let unit = MDQuantityUnit(id: try grocyVM.findNextID(.quantity_units), name: "Picture unit \(suffix)")
        _ = try await grocyVM.postMDObject(object: .quantity_units, content: unit)
        let product = MDProduct(
            id: try grocyVM.findNextID(.products),
            name: "Picture product \(suffix)",
            locationID: location.id,
            quIDPurchase: unit.id,
            quIDStock: unit.id,
            quIDConsume: unit.id,
            quIDPrice: unit.id
        )
        _ = try await grocyVM.postMDObject(object: .products, content: product)
        do {
            try await checkPicture(of: product)
        } catch {
            await delete(product: product, unit: unit, location: location)
            throw error
        }
        await delete(product: product, unit: unit, location: location)
    }

    private func delete(product: MDProduct, unit: MDQuantityUnit, location: MDLocation) async {
        try? await grocyVM.deleteMDObject(object: .products, id: product.id)
        try? await grocyVM.deleteMDObject(object: .quantity_units, id: unit.id)
        try? await grocyVM.deleteMDObject(object: .locations, id: location.id)
    }

    private func serverPictureFileName(of product: MDProduct) async throws -> String? {
        let serverProduct: MDProduct = try await grocyVM.grocyApi.getObjectWithID(object: .products, id: product.id)
        return serverProduct.pictureFileName
    }

    private func checkPicture(of product: MDProduct) async throws {
        let first = try await ProductPictureStore.upload(try pngData(), for: product, grocyVM: grocyVM)
        #expect(first.hasSuffix(".jpg"))
        #expect(try await serverPictureFileName(of: product) == first)
        let firstFile = try await serverFile(first)
        #expect(firstFile.status == 200)
        // A JPEG starts with FF D8.
        #expect(firstFile.data.prefix(2) == Data([0xFF, 0xD8]))

        // A new picture replaces the old one, whose file is deleted.
        let second = try await ProductPictureStore.upload(try pngData(), for: product, grocyVM: grocyVM)
        #expect(second != first)
        #expect(try await serverPictureFileName(of: product) == second)
        #expect(try await serverFile(first).status == 404)

        try await ProductPictureStore.delete(of: product, grocyVM: grocyVM)
        #expect((try await serverPictureFileName(of: product) ?? "").isEmpty)
        #expect(try await serverFile(second).status == 404)
    }
}
