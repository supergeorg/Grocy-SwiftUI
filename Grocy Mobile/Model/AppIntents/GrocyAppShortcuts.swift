//
//  GrocyAppShortcuts.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 21.11.26.
//

import AppIntents

/// The Siri phrases that work without setting up a shortcut first. Each phrase must name the app.
///
/// The product in the phrases comes from `ProductEntityQuery.suggestedEntities()`. Call
/// `updateAppShortcutParameters()` when the products change, so Siri knows the new names.
///
/// The symbol names are literals, not `MySymbols`: the App Intents metadata is extracted at build time and needs
/// compile-time constants. Keep them equal to `MySymbols.stockOverview`, `open`, `consume`, `purchase`, `addToShoppingList`,
/// `nextStep`, `previousStep`, `readAloud`, `miseEnPlace` and `timer`.
///
/// The cooking phrases work while a recipe is open in cooking mode (`CookingSession.active`); the ingredient in them comes
/// from that recipe, which calls `updateAppShortcutParameters()` when it opens. At most ten shortcuts are allowed, and all ten
/// are used. The other intents (chores, tasks, batteries, the shopping list, the meal plan and due products) have no
/// phrases of their own; they're in the Shortcuts app, and people can add them to Siri there.
struct GrocyAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetProductStockIntent(),
            phrases: [
                "How much \(\.$product) do I have in \(.applicationName)",
                "How much \(\.$product) is left in \(.applicationName)",
                "Check \(\.$product) stock in \(.applicationName)",
                "Check stock in \(.applicationName)",
            ],
            shortTitle: "Stock Amount",
            systemImageName: "archivebox"
        )
        AppShortcut(
            intent: OpenProductIntent(),
            phrases: [
                "Open \(\.$product) in \(.applicationName)",
                "I opened \(\.$product) in \(.applicationName)",
                "Open a product in \(.applicationName)",
            ],
            shortTitle: "Open Product",
            systemImageName: "envelope.open"
        )
        AppShortcut(
            intent: ConsumeProductIntent(),
            phrases: [
                "Consume \(\.$product) in \(.applicationName)",
                "I used up \(\.$product) in \(.applicationName)",
                "Consume a product in \(.applicationName)",
            ],
            shortTitle: "Consume Product",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: PurchaseProductIntent(),
            phrases: [
                "I bought \(\.$product) in \(.applicationName)",
                "Purchase \(\.$product) in \(.applicationName)",
                "Purchase a product in \(.applicationName)",
            ],
            shortTitle: "Purchase Product",
            systemImageName: "cart"
        )
        AppShortcut(
            intent: AddProductToShoppingListIntent(),
            phrases: [
                "Add \(\.$product) to the shopping list in \(.applicationName)",
                "Put \(\.$product) on my \(.applicationName) shopping list",
                "Add to the shopping list in \(.applicationName)",
            ],
            shortTitle: "Add to Shopping List",
            systemImageName: "cart.fill.badge.plus"
        )
        AppShortcut(
            intent: NextCookingStepIntent(),
            phrases: [
                "Next step in \(.applicationName)",
                "Go to the next step in \(.applicationName)",
                "Continue cooking in \(.applicationName)",
            ],
            shortTitle: "Next Step",
            systemImageName: "chevron.forward"
        )
        AppShortcut(
            intent: PreviousCookingStepIntent(),
            phrases: [
                "Previous step in \(.applicationName)",
                "Go back a step in \(.applicationName)",
            ],
            shortTitle: "Previous Step",
            systemImageName: "chevron.backward"
        )
        AppShortcut(
            intent: ReadCookingStepIntent(),
            phrases: [
                "Read the step in \(.applicationName)",
                "Repeat the step in \(.applicationName)",
            ],
            shortTitle: "Read Step",
            systemImageName: "speaker.wave.2"
        )
        AppShortcut(
            intent: GetCookingIngredientAmountIntent(),
            phrases: [
                "How much \(\.$ingredient) do I need in \(.applicationName)",
                "How much \(\.$ingredient) goes into the recipe in \(.applicationName)",
                "Get an ingredient amount in \(.applicationName)",
            ],
            shortTitle: "Ingredient Amount",
            systemImageName: "checklist.unchecked"
        )
        AppShortcut(
            intent: StartCookingTimerIntent(),
            phrases: [
                "Start the timer in \(.applicationName)",
                "Start a cooking timer in \(.applicationName)",
            ],
            shortTitle: "Cooking Timer",
            systemImageName: "timer"
        )
    }

    static let shortcutTileColor: ShortcutTileColor = .lime
}
