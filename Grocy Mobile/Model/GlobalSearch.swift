//
//  GlobalSearch.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The rules of the search across stock, products, recipes and master data: names match anywhere, ignoring case and
/// diacritics; products also match an exact barcode or their parent product's name (so a parent product brings its
/// child products, as in the stock overview), quantity units their plural and batteries where they're used.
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

    /// The stock elements the stock overview's search finds: by product name or the parent product's name, leaving out
    /// products hidden on the stock overview. The overview's filters (status, location, …) don't apply here.
    func stock(_ stock: [StockElement], products: MDProducts) -> [StockElement] {
        var filter = StockOverviewFilter()
        filter.searchString = query
        filter.productNamesByID = Dictionary(products.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return
            stock
            .filter { !$0.isRemoved && filter.includes($0) }
            .sorted { ($0.product?.name ?? "") < ($1.product?.name ?? "") }
    }

    /// The normal recipes (not the meal plan's day and week recipes) that match.
    func recipes(_ recipes: Recipes) -> Recipes {
        recipes.filter { $0.type == .normal && matches($0.name) }
    }

    /// The products that match by name, by an exact barcode (typed in or scanned), or by their parent product's name
    /// (like the stock overview's search, so a found parent product lists its child products too).
    func products(_ products: MDProducts, barcodes: MDProductBarcodes) -> MDProducts {
        let barcodeProductIDs = Set(barcodes.filter { $0.barcode == query }.map(\.productID))
        let nameMatchIDs = Set(products.filter { matches($0.name) }.map(\.id))
        return products.filter { product in
            nameMatchIDs.contains(product.id) || barcodeProductIDs.contains(product.id)
                || product.parentProductID.map { nameMatchIDs.contains($0) } ?? false
        }
    }

    func quantityUnits(_ quantityUnits: MDQuantityUnits) -> MDQuantityUnits {
        quantityUnits.filter { matches($0.name) || matches($0.namePlural) }
    }

    func batteries(_ batteries: MDBatteries) -> MDBatteries {
        batteries.filter { matches($0.name) || matches($0.usedIn) }
    }
}
