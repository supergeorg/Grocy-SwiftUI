//
//  ProductBarcodeMatchingTests.swift
//  Grocy Mobile
//

import Testing
import Vision

@testable import Grocy_Mobile

@Suite("Finding the product barcode of a scanned code")
@MainActor
struct ProductBarcodeMatchingTests {
    private let barcodes = [
        MDProductBarcode(id: 1, productID: 1, barcode: "4006381333931"),
        MDProductBarcode(id: 2, productID: 2, barcode: "04012345678901"),
        MDProductBarcode(id: 3, productID: 3, barcode: "ABC-123"),
    ]

    @Test("The same code matches")
    func exactMatch() {
        #expect(barcodes.first(matching: CodeResult(value: "4006381333931", type: .ean13))?.id == 1)
        #expect(barcodes.first(matching: CodeResult(value: "ABC-123", type: .qr))?.id == 3)
    }

    @Test("Only an EAN-13 code matches a longer barcode that ends with it")
    func suffixMatch() {
        #expect(barcodes.first(matching: CodeResult(value: "4012345678901", type: .ean13))?.id == 2)
        #expect(barcodes.first(matching: CodeResult(value: "123", type: .qr)) == nil)
    }

    @Test("An unknown code matches nothing")
    func unknownCode() {
        #expect(barcodes.first(matching: CodeResult(value: "9999999999994", type: .ean13)) == nil)
    }
}
