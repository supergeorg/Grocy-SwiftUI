//
//  ProductWindow.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 27.12.26.
//

import SwiftData
import SwiftUI

/// A page of a product in a window of its own on the Mac (`AppWindow.product`). On iOS the pages are sheets.
enum ProductWindow: Codable, Hashable {
    case overview(productID: Int)
    case stockEntries(productID: Int)
}

/// What the stock overview knows about a product's stock, as values: a product overview reloads when it changes.
struct ProductOverviewStock: Equatable {
    var amount: Double
    var amountOpened: Double
    var value: Double
}

#if os(macOS)
    /// The content of a product's window.
    struct ProductWindowView: View {
        var page: ProductWindow

        var body: some View {
            NavigationStack {
                switch page {
                case .overview(let productID): ProductOverviewWindowContent(productID: productID)
                case .stockEntries(let productID): StockEntriesDestinationView(productID: productID)
                }
            }
            .frame(minWidth: Sizes.macOSProductWindowMinWidth, minHeight: Sizes.macOSProductWindowMinHeight)
        }
    }

    /// The product overview with the product's current stock element, or a stand-in with amount 0 if it isn't in stock. The
    /// window stays open while the stock changes, so the element is queried, not passed in.
    private struct ProductOverviewWindowContent: View {
        @Query private var stock: Stock
        @Query private var products: MDProducts

        init(productID: Int) {
            _stock = Query(filter: #Predicate<StockElement> { $0.productID == productID })
            _products = Query(filter: #Predicate<MDProduct> { $0.id == productID })
        }

        var body: some View {
            // One branch for both, so consuming the last of a product doesn't close the pages opened from its overview.
            if let stockElement = stock.first ?? products.first.map(StockElement.init(notInStock:)) {
                StockProductInfoView(
                    stockElement: stockElement,
                    stockState: ProductOverviewStock(
                        amount: stockElement.amount,
                        amountOpened: stockElement.amountOpened,
                        value: stockElement.value
                    )
                )
            } else {
                ContentUnavailableView("Product is not on server", systemImage: MySymbols.product)
            }
        }
    }

    private struct ProductWindowOpener: ViewModifier {
        var router: StockInteractionNavigationRouter

        @Environment(\.openWindow) private var openWindow

        func body(content: Content) -> some View {
            content
                .onAppear {
                    router.openProductWindow = { page in
                        openWindow(id: AppWindow.product, value: page)
                    }
                }
        }
    }

    #Preview(traits: .previewData) {
        ProductWindowView(page: .overview(productID: 4))
    }
#endif

extension View {
    /// On the Mac, lets the router open a product's overview and stock entries in a window of their own instead of its
    /// sheet. Nothing on iOS.
    @ViewBuilder
    func productWindows(for router: StockInteractionNavigationRouter) -> some View {
        #if os(macOS)
            modifier(ProductWindowOpener(router: router))
        #else
            self
        #endif
    }
}
