//
//  MDProductRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 22.10.23.
//

import SwiftData
import SwiftUI

struct MDProductRowView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    var product: MDProduct
    var location: MDLocation?
    var productGroup: MDProductGroup?
    var store: MDStore? = nil
    var quantityUnitStock: MDQuantityUnit? = nil
    var quantityUnitPurchase: MDQuantityUnit? = nil
    /// The product's userfields that are shown in tables.
    var userfields: [RowUserfieldValue] = []

    private var plainDescription: String {
        product.mdProductDescription.strippingHTML.collapsingWhitespace
    }

    var body: some View {
        HStack {
            if let pictureFileName = product.pictureFileName {
                PictureView(pictureFileName: pictureFileName, pictureType: .productPictures)
                    .clipShape(.rect(cornerRadius: 5.0))
                    .frame(maxWidth: Sizes.productThumbnail, maxHeight: Sizes.productThumbnail)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(product.name)
                    .font(.headline)
                    .foregroundStyle(product.active ? .primary : .secondary)
                // Disabled is spelled out, not only shown by the dimmed color ("Disabled" matches the Grocy web app).
                if !product.active {
                    Text("Disabled")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                // Grocy saves descriptions as HTML, so show them without the tags (#139).
                if !plainDescription.isEmpty {
                    Text(plainDescription)
                        .italic()
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                details
                RowUserfieldsLine(values: userfields)
            }
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }

    /// The columns of the Mac's products table, with the same symbols as the stock overview's rows.
    private var details: some View {
        RowDetailsLine {
            if let locationName = location?.name {
                RowDetail("Location", systemImage: MySymbols.location, value: locationName)
            }
            if let productGroupName = productGroup?.name {
                RowDetail("Product group", systemImage: MySymbols.productGroup, value: productGroupName)
            }
            if let storeName = store?.name {
                RowDetail("Default store", systemImage: MySymbols.store, value: storeName)
            }
            if let quantityUnitStock {
                RowDetail("Quantity unit stock", systemImage: MySymbols.quantityUnit, value: quantityUnitStock.name)
            }
            // Only when it differs from the stock unit, which it mostly doesn't.
            if let quantityUnitPurchase, quantityUnitPurchase.id != quantityUnitStock?.id {
                RowDetail("Default quantity unit purchase", systemImage: MySymbols.purchase, value: quantityUnitPurchase.name)
            }
            if product.minStockAmount > 0 {
                RowDetail("Min. stock amount", systemImage: MySymbols.belowMinStock, value: product.minStockAmount.formattedAmount, showsTitle: true)
            }
            RowDetail(
                "Grocycode",
                systemImage: MySymbols.barcode,
                value: GrocyCode(entityType: .product, entityID: product.id, stockID: nil).string
            )
        }
    }
}

#Preview(traits: .previewData) {
    List {
        MDProductRowView(
            product: MDProduct(
                id: 1,
                name: "Product",
            ),
            location: nil,
            productGroup: nil
        )
        MDProductRowView(
            product: MDProduct(
                id: 2,
                name: "Product 2",
                mdProductDescription: "Description",
                productGroupID: 1,
                locationID: 2,
            ),
            location: nil,
            productGroup: nil
        )
    }
}
