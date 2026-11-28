//
//  RecipeUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 29.11.26.
//

import XCTest

/// The recipes overview and a recipe's details, against a local Grocy test server (see `GrocyUITestCase`).
final class RecipeUITests: GrocyUITestCase {
    @MainActor
    func testRecipeOpens() async throws {
        let suffix = UUID().uuidString.prefix(8)
        let name = "UI test recipe \(suffix)"
        let otherName = "UI test other recipe \(suffix)"
        let product = try await createObject(
            "products",
            ["name": "UI test product \(suffix)", "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
        )
        let steps = (1...12).map { "<p>Schritt \($0): Den Ofen vorheizen und 30 Minuten backen.</p>" }.joined()
        var recipeIDs: [Int] = []
        for recipeName in [name, otherName] {
            let recipeID = try await createObject(
                "recipes",
                ["name": recipeName, "base_servings": 4, "desired_servings": 4, "description": steps]
            )
            recipeIDs.append(recipeID)
            for amount in 1...12 {
                _ = try await createObject("recipes_pos", ["recipe_id": recipeID, "product_id": product, "amount": amount, "qu_id": 2])
            }
        }

        let app = launchApp()
        #if os(macOS)
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Recipes", "Recipes, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Recipes\" entry in the sidebar.")
            entry.click()
        #else
            app.tabBars.buttons["Recipes"].firstMatch.tap()
        #endif
        attachScreenshot(of: app, named: "Recipes")

        let recipe = element(in: app, labelContaining: name)
        XCTAssertTrue(recipe.waitForExistence(timeout: 15), "The recipe isn't listed.\n\(app.debugDescription)")
        // Open both recipes a few times and scroll down to their preparation.
        let other = element(in: app, labelContaining: otherName)
        for round in 1...3 {
            for item in [recipe, other] {
                press(item)
                sleep(2)
                XCTAssertTrue(app.state == .runningForeground, "The app crashed in round \(round).")
                app.windows.firstMatch.scroll(byDeltaX: 0, deltaY: -2000)
                sleep(1)
                XCTAssertTrue(app.state == .runningForeground, "The app crashed after scrolling in round \(round).")
                #if os(macOS)
                    let back = app.toolbars.buttons["Back"].firstMatch
                    if back.exists {
                        back.click()
                    } else {
                        app.typeKey("[", modifierFlags: .command)
                    }
                #else
                    app.navigationBars.buttons.firstMatch.tap()
                #endif
                XCTAssertTrue(other.waitForExistence(timeout: 10), "The recipes list didn't come back.\n\(app.debugDescription)")
            }
        }
        press(recipe)
        sleep(2)
        attachScreenshot(of: app, named: "Recipe")
        element(in: app, labelContaining: "Ingredients").scroll(byDeltaX: 0, deltaY: -800)
        XCTAssertTrue(
            element(in: app, labelContaining: "Schritt 12").waitForExistence(timeout: 10),
            "The preparation isn't shown.\n\(app.debugDescription)"
        )
        attachScreenshot(of: app, named: "Recipe preparation")
    }
}
