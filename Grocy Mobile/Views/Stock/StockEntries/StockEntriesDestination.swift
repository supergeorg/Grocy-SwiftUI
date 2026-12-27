//
//  StockEntriesDestination.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 23.11.26.
//

import SwiftData
import SwiftUI

/// Opens a product's stock entries (`NavigationLink(value:)`).
///
/// The link's value is the product ID, not the `StockElement`: SwiftUI keeps a link's value and compares it with `==`
/// on later updates, and a stock sync replaces all stock elements. Comparing an element that the sync deleted reads
/// its detached attributes, which crashes SwiftData.
struct StockEntriesDestination: Hashable {
    let productID: Int
}

/// The stock entries of a product, with its current stock element (or a stand-in with amount 0 if it isn't in stock).
///
/// Holds only the product ID, so SwiftUI finds it unchanged when a navigation destination is built again and doesn't
/// update the page. The queries are in `StockEntriesDestinationContent`: a view with a `Query` made in `init` always
/// counts as changed, and as the root of a pushed page (`navigationDestination(item:)`) that made the navigation lay
/// out the page again and again, which froze the app.
struct StockEntriesDestinationView: View {
    let productID: Int

    var body: some View {
        StockEntriesDestinationContent(productID: productID)
    }
}

private struct StockEntriesDestinationContent: View {
    @Query private var stock: Stock
    @Query private var products: MDProducts

    init(productID: Int) {
        _stock = Query(filter: #Predicate<StockElement> { $0.productID == productID })
        _products = Query(filter: #Predicate<MDProduct> { $0.id == productID })
    }

    var body: some View {
        if let stockElement = stock.first {
            StockEntriesView(stockElement: stockElement)
        } else if let product = products.first {
            StockEntriesView(stockElement: StockElement(notInStock: product))
        } else {
            ContentUnavailableView("Product is not on server", systemImage: MySymbols.product)
        }
    }
}

#if os(macOS)
    /// The form of a stock entry, opened from the table by the entry's ID, for the same reasons as
    /// `StockEntriesDestinationView`: a sync can delete the entry while its form is open.
    struct StockEntryFormDestinationView: View {
        let entryID: Int

        var body: some View {
            StockEntryFormDestinationContent(entryID: entryID)
        }
    }

    private struct StockEntryFormDestinationContent: View {
        @Query private var stockEntries: StockEntries

        init(entryID: Int) {
            _stockEntries = Query(filter: #Predicate<StockEntry> { $0.id == entryID })
        }

        var body: some View {
            if let stockEntry = stockEntries.first {
                StockEntryFormView(existingStockEntry: stockEntry)
            } else {
                ContentUnavailableView("No matching records found", systemImage: MySymbols.stockEntries)
            }
        }
    }
#endif

extension View {
    /// Shows the stock entries for a `StockEntriesDestination` link.
    func stockEntriesDestination() -> some View {
        navigationDestination(for: StockEntriesDestination.self) { destination in
            StockEntriesDestinationView(productID: destination.productID)
        }
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        StockEntriesDestinationView(productID: 4)
    }
}
