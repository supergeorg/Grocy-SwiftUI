//
//  StockEntryMenuEntriesView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftData
import SwiftUI

/// The context menu of a stock entry, with the actions of the row on Grocy's stock entries page: its buttons (consume
/// and open the entry) and its menu. The forms open with the entry selected, like the web app's consume and transfer
/// pages opened from an entry. Editing the entry is the row's own link.
struct StockEntryMenuEntriesView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(StockInteractionNavigationRouter.self) private var stockInteractionRouter
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.grocyFeatures) private var features

    var stockEntry: StockEntry
    var stockElement: StockElement
    var product: MDProduct?

    /// Like Grocy web: products that can't be opened, are opened already or use tare weight handling can't be opened.
    private var canOpen: Bool {
        !stockEntry.stockEntryOpen && product?.disableOpen != true && product?.enableTareWeightHandling != true
    }

    private func refreshStock() async {
        await grocyVM.requestData(objects: [.stock], additionalObjects: [.stock, .volatileStock])
    }

    /// Consumes the whole entry, like the consume buttons of Grocy's stock entries page.
    private func consumeEntry(spoiled: Bool) async {
        let amount = stockEntry.amount
        let productID = stockEntry.productID
        let stockID = stockEntry.stockID
        do {
            let consume = ProductConsume(
                amount: amount,
                transactionType: .consume,
                spoiled: spoiled,
                stockEntryID: stockID,
                locationID: features.locationTracking ? stockEntry.locationID : nil,
                exactAmount: true
            )
            if let shoppingListError = try await grocyVM.consumeProduct(id: productID, consume) {
                reportActionFailure("Consumed, but the products below min. stock couldn't be added to the shopping list", shoppingListError)
            }
            GrocyLogger.info("Consuming stock entry \(stockID)\(spoiled ? " as spoiled" : "") was successful.")
            await refreshStock()
        } catch {
            GrocyLogger.error("Consuming stock entry\(spoiled ? " as spoiled" : "") failed. \(error)")
            reportActionFailure("Couldn't consume", error)
        }
    }

    /// Opens the whole entry, like the open button of Grocy's stock entries page.
    private func openEntry() async {
        let stockID = stockEntry.stockID
        do {
            try await grocyVM.postStockObject(
                id: stockEntry.productID,
                stockModePost: .open,
                content: ProductOpen(amount: stockEntry.amount, stockEntryID: stockID)
            )
            GrocyLogger.info("Opening stock entry \(stockID) was successful.")
            await refreshStock()
        } catch {
            GrocyLogger.error("Opening stock entry failed. \(error)")
            reportActionFailure("Couldn't open", error)
        }
    }

    private func printLabel() async {
        let entryID = stockEntry.id
        do {
            try await grocyVM.printStockEntryLabel(entryID: entryID)
            GrocyLogger.info("Printing the label of stock entry \(entryID) was successful.")
        } catch {
            GrocyLogger.error("Printing the label of stock entry \(entryID) failed. \(error)")
            reportActionFailure("Couldn't print the label", error)
        }
    }

    var body: some View {
        Button(
            action: {
                Task {
                    await consumeEntry(spoiled: false)
                }
            },
            label: {
                Label("Consume this stock entry", systemImage: MySymbols.consume)
                    .labelStyle(.titleAndIcon)
            }
        )
        if features.openedTracking {
            Button(
                action: {
                    Task {
                        await openEntry()
                    }
                },
                label: {
                    Label("Mark this stock entry as open", systemImage: MySymbols.open)
                        .labelStyle(.titleAndIcon)
                }
            )
            .disabled(!canOpen)
        }
        Divider()
        Button(
            action: {
                stockInteractionRouter.present(.addToShL(stockElement: stockElement))
            },
            label: {
                Label("Add to shopping list", systemImage: MySymbols.addToShoppingList)
                    .labelStyle(.titleAndIcon)
            }
        )
        Divider()
        Button(
            action: {
                stockInteractionRouter.present(.productPurchase(stockElement: stockElement))
            },
            label: {
                Label("Purchase", systemImage: MySymbols.purchase)
                    .labelStyle(.titleAndIcon)
            }
        )
        Button(
            action: {
                stockInteractionRouter.present(.stockEntryConsume(stockElement: stockElement, stockEntryID: stockEntry.stockID))
            },
            label: {
                Label("Consume", systemImage: MySymbols.consume)
                    .labelStyle(.titleAndIcon)
            }
        )
        if features.locationTracking {
            Button(
                action: {
                    stockInteractionRouter.present(.stockEntryTransfer(stockElement: stockElement, stockEntryID: stockEntry.stockID))
                },
                label: {
                    Label("Transfer", systemImage: MySymbols.transfer)
                        .labelStyle(.titleAndIcon)
                }
            )
        }
        Button(
            action: {
                stockInteractionRouter.present(.productInventory(stockElement: stockElement))
            },
            label: {
                Label("Inventory", systemImage: MySymbols.inventory)
                    .labelStyle(.titleAndIcon)
            }
        )
        Button(
            role: .destructive,
            action: {
                Task {
                    await consumeEntry(spoiled: true)
                }
            },
            label: {
                Label("Consume this stock entry as spoiled", systemImage: MySymbols.spoiled)
                    .labelStyle(.titleAndIcon)
            }
        )
        if features.recipes {
            Divider()
            Button(
                action: {
                    stockInteractionRouter.present(.productRecipes(stockElement: stockElement))
                },
                label: {
                    Label("Search for recipes which contain this product", systemImage: MySymbols.recipe)
                        .labelStyle(.titleAndIcon)
                }
            )
        }
        Divider()
        Button(
            action: {
                stockInteractionRouter.present(.productOverview(stockElement: stockElement))
            },
            label: {
                Label("Product overview", systemImage: MySymbols.info)
                    .labelStyle(.titleAndIcon)
            }
        )
        Button(
            action: {
                stockInteractionRouter.present(.productJournal(stockElement: stockElement))
            },
            label: {
                Label("Stock journal", systemImage: MySymbols.stockJournal)
                    .labelStyle(.titleAndIcon)
            }
        )
        Button(
            action: {
                stockInteractionRouter.present(.productJournalSummary(stockElement: stockElement))
            },
            label: {
                Label("Stock journal summary", systemImage: MySymbols.stockJournalSummary)
                    .labelStyle(.titleAndIcon)
            }
        )
        if stockElement.product != nil {
            Button(
                action: {
                    stockInteractionRouter.present(.editProduct(stockElement: stockElement))
                },
                label: {
                    Label("Edit product", systemImage: MySymbols.edit)
                        .labelStyle(.titleAndIcon)
                }
            )
        }
        if features.labelPrinter {
            Divider()
            Button(
                action: {
                    Task {
                        await printLabel()
                    }
                },
                label: {
                    Label("Print stock entry label", systemImage: MySymbols.printLabel)
                        .labelStyle(.titleAndIcon)
                }
            )
        }
    }
}

#Preview(traits: .previewData) {
    let product = MDProduct(id: 1, name: "Cookies")
    Menu("Preview") {
        StockEntryMenuEntriesView(
            stockEntry: StockEntry(id: 1, productID: 1, amount: 2),
            stockElement: StockElement(productID: 1, product: product),
            product: product
        )
    }
    .environment(StockInteractionNavigationRouter())
}
