//
//  StockTableRowActionsView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 07.12.20.
//

import SwiftData
import SwiftUI

struct StockTableRowActionsView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.grocyFeatures) private var features

    var stockElement: StockElement
    var shownActions: [ShownAction] = []
    /// The product's stock quantity unit, looked up by the parent (once per list, not per row).
    var quantityUnit: MDQuantityUnit?

    enum ShownAction: Identifiable {
        case consumeQA, consumeAll, openQA

        var id: Int {
            self.hashValue
        }
    }

    private func consumeQuickConsumeAmount() async {
        do {
            let consume = ProductConsume(
                amount: stockElement.product?.quickConsumeAmount ?? 1.0,
                transactionType: .consume,
                spoiled: false,
                stockEntryID: nil,
                recipeID: nil,
                locationID: nil,
                exactAmount: nil,
                allowSubproductSubstitution: nil
            )
            if let shoppingListError = try await grocyVM.consumeProduct(id: stockElement.productID, consume) {
                reportActionFailure("Consumed, but the products below min. stock couldn't be added to the shopping list", shoppingListError)
            }
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
        } catch {
            GrocyLogger.error("Consume \(stockElement.product?.quickConsumeAmount ?? 1.0) item failed. \(error)")
            reportActionFailure("Couldn't consume", error)
        }
    }

    private func consumeAll() async {
        do {
            let consume = ProductConsume(
                amount: stockElement.amount,
                transactionType: .consume,
                spoiled: false,
                stockEntryID: nil,
                recipeID: nil,
                locationID: nil,
                exactAmount: nil,
                allowSubproductSubstitution: nil
            )
            if let shoppingListError = try await grocyVM.consumeProduct(id: stockElement.productID, consume) {
                reportActionFailure("Consumed, but the products below min. stock couldn't be added to the shopping list", shoppingListError)
            }
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
        } catch {
            GrocyLogger.error("Consume all items failed. \(error)")
            reportActionFailure("Couldn't consume", error)
        }
    }

    /// Grocy opens the quick open amount, which is separate from the quick consume amount.
    private var quickOpenAmount: Double {
        stockElement.product?.quickOpenAmount ?? stockElement.product?.quickConsumeAmount ?? 1.0
    }

    private func openQuickOpenAmount() async {
        do {
            try await grocyVM.postStockObject(
                id: stockElement.productID,
                stockModePost: .open,
                content: ProductConsume(
                    amount: quickOpenAmount,
                    transactionType: .productOpened,
                    spoiled: false,
                    stockEntryID: nil,
                    recipeID: nil,
                    locationID: nil,
                    exactAmount: nil,
                    allowSubproductSubstitution: nil
                )
            )
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
        } catch {
            GrocyLogger.error("Open \(quickOpenAmount) item failed. \(error)")
            reportActionFailure("Couldn't open", error)
        }
    }

    var body: some View {
        if shownActions.contains(.consumeQA) {
            Button(
                action: { Task { await consumeQuickConsumeAmount() } },
                label: {
                    Label(stockElement.product?.quickConsumeAmount?.formattedAmount ?? "1", systemImage: MySymbols.consume)
                }
            )
            .tint(Color(.GrocyColors.grocyGreen))
            .help(
                "Consume \(stockElement.product?.quickConsumeAmount?.formattedAmount ?? "1") \(quantityUnit?.getName(amount: stockElement.product?.quickConsumeAmount ?? 1.0) ?? "") \(stockElement.product?.name ?? "?")"
            )
        }
        if shownActions.contains(.consumeAll) {
            Button(
                action: { Task { await consumeAll() } },
                label: {
                    Label("All", systemImage: MySymbols.consume)
                }
            )
            .tint(Color(.GrocyColors.grocyDelete))
            .help("Consume all \(stockElement.product?.name ?? "?") which are currently in stock")
        }
        // Products marked "Can't be opened" get no open button, like on Grocy's stock overview.
        if features.openedTracking && shownActions.contains(.openQA) && stockElement.product?.disableOpen != true {
            Button(
                action: { Task { await openQuickOpenAmount() } },
                label: {
                    Label(quickOpenAmount.formattedAmount, systemImage: MySymbols.open)
                }
            )
            .tint(Color(.GrocyColors.grocyBlue))
            .help(
                "Mark \(quickOpenAmount.formattedAmount) \(quantityUnit?.getName(amount: quickOpenAmount) ?? "") \(stockElement.product?.name ?? "?") as open"
            )
        }
    }
}
