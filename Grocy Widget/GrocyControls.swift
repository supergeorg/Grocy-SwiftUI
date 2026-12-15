//
//  GrocyControls.swift
//  Grocy Widget
//
//  Created by Georg Meißner on 15.12.26.
//

#if os(iOS)
    import AppIntents
    import SwiftUI
    import WidgetKit

    // Controls for Control Center, the Lock Screen and the Action Button. Each one opens a place of the app with
    // `OpenGrocyPlaceIntent`, which runs in the app. The kinds are stored in the controls people added; don't change them.

    /// Opens Quick Scan, the barcode scanner.
    struct QuickScanControl: ControlWidget {
        var body: some ControlWidgetConfiguration {
            StaticControlConfiguration(kind: "georgappdev.Grocy.QuickScanControl") {
                ControlWidgetButton(action: OpenGrocyPlaceIntent(place: .quickScan)) {
                    Label("Quick Scan", systemImage: MySymbols.barcodeScan)
                }
            }
            .displayName("Quick Scan")
            .description("Opens the barcode scanner to purchase, consume or look up a product.")
        }
    }

    /// Opens the shopping list and shows how many items are left to buy on the first list.
    struct ShoppingListControl: ControlWidget {
        var body: some ControlWidgetConfiguration {
            StaticControlConfiguration(kind: WidgetSharedStore.shoppingListControlKind, provider: ShoppingListControlProvider()) { itemCount in
                ControlWidgetButton(action: OpenGrocyPlaceIntent(place: .shoppingList)) {
                    Label {
                        Text("Shopping list")
                        if let itemCount {
                            Text("\(itemCount) items to buy")
                        }
                    } icon: {
                        Image(systemName: MySymbols.shoppingList)
                    }
                }
            }
            .displayName("Shopping list")
            .description("Opens the shopping list.")
        }
    }

    /// The number of items still to buy on the first shopping list, from the summary the app writes for the widgets.
    /// `nil` before the app has written it. The app reloads the control with the shopping list widget.
    struct ShoppingListControlProvider: ControlValueProvider {
        var previewValue: Int? { 4 }

        func currentValue() async throws -> Int? {
            let summary = WidgetSharedStore.load(WidgetShoppingListSummary.self, forKey: WidgetSharedStore.shoppingListKey)
            return summary?.lists.first?.items.count
        }
    }

    /// Opens "Next up", the calendar's agenda of what's due.
    struct NextUpControl: ControlWidget {
        var body: some ControlWidgetConfiguration {
            StaticControlConfiguration(kind: "georgappdev.Grocy.NextUpControl") {
                ControlWidgetButton(action: OpenGrocyPlaceIntent(place: .calendar)) {
                    Label("Next up", systemImage: MySymbols.calendar)
                }
            }
            .displayName("Next up")
            .description("Opens what's due: products, chores, tasks, batteries and the meal plan.")
        }
    }
#endif
