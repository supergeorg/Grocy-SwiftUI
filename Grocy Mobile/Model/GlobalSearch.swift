//
//  GlobalSearch.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The rules of the search across stock, products, recipes and master data: names match anywhere, ignoring case and
/// diacritics; products also match an exact barcode, quantity units their plural and batteries where they're used.
/// Tested in `GlobalSearchTests`.
struct GlobalSearch {
    /// The search text without leading and trailing spaces.
    let query: String

    init(_ text: String) {
        query = text.trimmingCharacters(in: .whitespaces)
    }

    var isEmpty: Bool { query.isEmpty }

    func matches(_ name: String) -> Bool {
        name.localizedStandardContains(query)
    }

    /// The stock elements whose product matches, by product name.
    func stock(_ stock: [StockElement]) -> [StockElement] {
        stock
            .filter { matches($0.product?.name ?? "") }
            .sorted { ($0.product?.name ?? "") < ($1.product?.name ?? "") }
    }

    /// The normal recipes (not the meal plan's day and week recipes) that match.
    func recipes(_ recipes: Recipes) -> Recipes {
        recipes.filter { $0.type == .normal && matches($0.name) }
    }

    /// The products that match by name or by an exact barcode (typed in or scanned).
    func products(_ products: MDProducts, barcodes: MDProductBarcodes) -> MDProducts {
        let barcodeProductIDs = Set(barcodes.filter { $0.barcode == query }.map(\.productID))
        return products.filter { matches($0.name) || barcodeProductIDs.contains($0.id) }
    }

    func quantityUnits(_ quantityUnits: MDQuantityUnits) -> MDQuantityUnits {
        quantityUnits.filter { matches($0.name) || matches($0.namePlural) }
    }

    func batteries(_ batteries: MDBatteries) -> MDBatteries {
        batteries.filter { matches($0.name) || matches($0.usedIn) }
    }
}
