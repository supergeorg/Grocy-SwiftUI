//
//  WhatsNew.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 18.11.26.
//

import SwiftUI

/// The highlights of each release, shown once after an update (`WhatsNewView`).
///
/// Releases are keyed by major and minor version, so a bug-fix update (3.4.1) shows the highlights of its release (3.4)
/// only if they weren't shown yet. Add the highlights of a new release here, from its changelog in `Changelogs/`.
/// A release without highlights shows nothing.
enum WhatsNew {
    /// The app version whose highlights were last shown, or that was installed fresh.
    static let storageKey = "whatsNewLastVersion"

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    static let releases: [String: [IntroductionFeature]] = [
        "3.4": [
            IntroductionFeature(
                symbol: MySymbols.widgets,
                tint: Color(.GrocyColors.grocyBlue),
                title: "New widgets",
                text: "Widgets for the shopping list, chores and tasks, also on the Lock Screen. The stock widget works better with VoiceOver and larger text."
            ),
            IntroductionFeature(
                symbol: MySymbols.batteries,
                tint: Color(.GrocyColors.grocyGreen),
                title: "Batteries",
                text: "An overview with due filters, charge cycle tracking and a journal with undo."
            ),
            IntroductionFeature(
                symbol: MySymbols.equipment,
                tint: .orange,
                title: "Equipment",
                text: "Read instruction manuals (PDF) and keep notes for your equipment."
            ),
            IntroductionFeature(
                symbol: MySymbols.filter,
                tint: Color(.GrocyColors.grocyTurquoise),
                title: "Filters at a glance",
                text: "A badge shows how many filters are applied."
            ),
            IntroductionFeature(
                symbol: MySymbols.serverOS,
                tint: Color(.GrocyColors.grocyGray),
                title: "Grocy 4.7.1 and iOS 27",
                text: "Support for the newest Grocy versions, built for iOS 27, and fixes for data parsing problems."
            ),
        ],
        "3.5": [
            IntroductionFeature(
                symbol: MySymbols.smartNavigation,
                tint: Color(.GrocyColors.grocyBlue),
                title: "A new navigation on iPhone",
                text: "Choose the smart navigation, your own tabs or the sidebar. Search finds stock, products, recipes and master data."
            ),
            IntroductionFeature(
                symbol: MySymbols.due,
                tint: Color(.GrocyColors.grocyRed),
                title: "Everything that's due",
                text: "Products that are expired, due soon or running low, and due chores, tasks and batteries in one list, with swipe actions."
            ),
            IntroductionFeature(
                symbol: MySymbols.recipe,
                tint: Color(.GrocyColors.grocyGreen),
                title: "Recipes",
                text: "All ingredients with their stock status, a list or gallery layout, and import from websites."
            ),
            IntroductionFeature(
                symbol: MySymbols.cooking,
                tint: .orange,
                title: "Cooking mode",
                text: "Check off the ingredients, follow one step per page, and consume everything when you're done."
            ),
            IntroductionFeature(
                symbol: MySymbols.appleIntelligence,
                tint: Color(.GrocyColors.grocyTurquoise),
                title: "Apple Intelligence",
                text: "Suggestions for the location, product group and unit of new products, and for the products of imported ingredients."
            ),
        ],
        // 3.5 was never released, so 4.0 shows everything new since 3.4.0.
        "4.0": version4Highlights,
        "4.1": version41Highlights,
    ]

    /// The highlights of 4.0, in the order of the App Store notes. The Apple Watch shows only on iOS, the Mac only on macOS.
    private static var version4Highlights: [IntroductionFeature] {
        var features = [
            IntroductionFeature(
                symbol: MySymbols.calendar,
                tint: Color(.GrocyColors.grocyRed),
                title: "Everything that's due",
                text: "A calendar of products, chores, tasks, batteries and the meal plan, as a timeline or by month, week and day. Search finds everything."
            ),
            IntroductionFeature(
                symbol: MySymbols.importRecipe,
                tint: Color(.GrocyColors.grocyGreen),
                title: "Import recipes",
                text: "Import recipes from websites. Apple Intelligence matches the ingredients to your products and rewrites the steps as you ask."
            ),
            IntroductionFeature(
                symbol: MySymbols.cooking,
                tint: Color(.GrocyColors.grocyYellow),
                title: "Cook hands-free",
                text: "The cooking mode guides you step by step, with timers for the times in a step. Say “Next” or “How much flour?”, or ask Siri."
            ),
        ]
        #if os(iOS)
            features.append(
                IntroductionFeature(
                    symbol: MySymbols.appleWatch,
                    tint: Color(.GrocyColors.grocyBlue),
                    title: "Apple Watch",
                    text: "Check off items of the shopping list, tasks and chores on your Apple Watch."
                )
            )
        #endif
        features += [
            IntroductionFeature(
                symbol: MySymbols.mealPlan,
                tint: .orange,
                title: "Meal plan",
                text: "Plan recipes, products and notes by day or week, see what's missing and put it on the shopping list."
            ),
            IntroductionFeature(
                symbol: MySymbols.householdManagement,
                tint: Color(.GrocyColors.grocyGreen),
                title: "More of Grocy",
                text: "Batteries, equipment with manuals, users and permissions, userfields, and a two-way sync with Reminders."
            ),
            IntroductionFeature(
                symbol: MySymbols.widgets,
                tint: Color(.GrocyColors.grocyTurquoise),
                title: "Widgets",
                text: "New widgets for the shopping list, chores and tasks."
            ),
        ]
        #if os(macOS)
            features.append(
                IntroductionFeature(
                    symbol: MySymbols.tableColumn,
                    tint: Color(.GrocyColors.grocyBlue),
                    title: "Made for the Mac",
                    text: "Overviews, journals and master data as tables like in Grocy's web app, and journals and the cooking mode in windows of their own."
                )
            )
        #endif
        features.append(
            IntroductionFeature(
                symbol: MySymbols.serverOS,
                tint: Color(.GrocyColors.grocyGray),
                title: "For Grocy 4.8.1",
                text: "This version supports Grocy 4.8.1 and 4.7.1, and can trust a self-signed server certificate you confirm."
            )
        )
        return features
    }

    /// The highlights of 4.1. Scanning a new product's barcode shows only on iOS, because the Mac has no scanner.
    private static var version41Highlights: [IntroductionFeature] {
        var features = [
            IntroductionFeature(
                symbol: MySymbols.fasterStart,
                tint: .orange,
                title: "Faster start",
                text: "The app only loads what changed on your server, and stays responsive with thousands of products. A small bar shows what's loading."
            )
        ]
        #if os(iOS)
            features.append(
                IntroductionFeature(
                    symbol: MySymbols.barcodeScan,
                    tint: Color(.GrocyColors.grocyGreen),
                    title: "Create products by scanning",
                    text: "Scan an unknown barcode in the purchase form to create its product, with the barcode already filled in."
                )
            )
        #endif
        features += [
            IntroductionFeature(
                symbol: MySymbols.stockEntries,
                tint: Color(.GrocyColors.grocyBlue),
                title: "Stock entries",
                text: "See the opened date, price per unit and userfields of each entry, and edit the userfields too."
            ),
            IntroductionFeature(
                symbol: MySymbols.login,
                tint: Color(.GrocyColors.grocyTurquoise),
                title: "More reliable login",
                text: "Fixed crashes at the login and at launch, and clearer help when the app can't reach your server."
            ),
            IntroductionFeature(
                symbol: MySymbols.serverOS,
                tint: Color(.GrocyColors.grocyGray),
                title: "For Grocy 4.8.1",
                text: "This version supports Grocy 4.8.1, 4.8.0 and 4.7.1."
            ),
        ]
        return features
    }

    /// "3.4.1" → "3.4"
    nonisolated static func releaseKey(of version: String) -> String {
        version.split(separator: ".").prefix(2).joined(separator: ".")
    }

    static func features(for version: String) -> [IntroductionFeature] {
        releases[releaseKey(of: version)] ?? []
    }

    /// Whether to show the highlights of `appVersion` to someone who last saw those of `lastShownVersion`.
    /// An empty `lastShownVersion` is a user of a version before What's New existed, so they see it too.
    static func shouldShow(lastShownVersion: String, appVersion: String) -> Bool {
        !appVersion.isEmpty
            && releaseKey(of: lastShownVersion) != releaseKey(of: appVersion)
            && !features(for: appVersion).isEmpty
    }
}
