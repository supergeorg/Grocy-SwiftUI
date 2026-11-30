//
//  MacFormSheetsUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 30.11.26.
//

import XCTest

#if os(macOS)
    /// The Mac's forms have no sub-pages: the items a form lists (a unit's conversions, a recipe's ingredients and
    /// included recipes) open in a sheet with "Edit…", every time, against a local Grocy test server.
    final class MacFormSheetsUITests: GrocyUITestCase {
        @MainActor
        func testQuantityUnitConversionOpensInSheet() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let unitName = "UI test unit \(suffix)"
            let unitID = try await createObject("quantity_units", ["name": unitName])
            let otherID = try await createObject("quantity_units", ["name": "UI test other unit \(suffix)"])
            _ = try await createObject("quantity_unit_conversions", ["from_qu_id": unitID, "to_qu_id": otherID, "factor": 6])

            let app = launchApp(macLayout: "list")
            openMasterData("Quantity units", in: app)
            let unit = element(in: app, labelContaining: unitName)
            XCTAssertTrue(unit.waitForExistence(timeout: 15), "The unit isn't listed.\n\(app.debugDescription)")
            press(unit)

            try openTwice(editButtonIndex: 0, title: "Edit QU conversion", in: app)
            attachScreenshot(of: app, named: "Quantity unit form")
        }

        @MainActor
        func testRecipeIngredientAndNestingOpenInSheet() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test recipe \(suffix)"
            let productID = try await createObject(
                "products",
                ["name": "UI test product \(suffix)", "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
            )
            let recipeID = try await createObject("recipes", ["name": name, "base_servings": 1, "desired_servings": 1])
            let includedID = try await createObject("recipes", ["name": "UI test included \(suffix)", "base_servings": 1, "desired_servings": 1])
            _ = try await createObject("recipes_pos", ["recipe_id": recipeID, "product_id": productID, "amount": 2, "qu_id": 2])
            _ = try await createObject("recipes_nestings", ["recipe_id": recipeID, "includes_recipe_id": includedID, "servings": 1])

            let app = launchApp()
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Recipes", "Recipes, ")).firstMatch.click()
            let recipe = element(in: app, labelContaining: name)
            XCTAssertTrue(recipe.waitForExistence(timeout: 15), "The recipe isn't listed.\n\(app.debugDescription)")
            recipe.rightClick()
            let edit = app.menuItems["Edit this item"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "No \"Edit this item\" in the context menu.\n\(app.debugDescription)")
            edit.click()

            try openTwice(editButtonIndex: 0, title: "Edit recipe ingredient", in: app)
            try openTwice(editButtonIndex: 1, title: "Edit included recipe", in: app)
            attachScreenshot(of: app, named: "Recipe form")
        }

        /// Opens an item's form with its "Edit…" button, checks the sheet and cancels it, twice.
        @MainActor
        private func openTwice(editButtonIndex: Int, title: String, in app: XCUIApplication) throws {
            for round in 1...2 {
                let editButton = app.buttons.matching(NSPredicate(format: "label == %@", "Edit…")).element(boundBy: editButtonIndex)
                XCTAssertTrue(editButton.waitForExistence(timeout: 15), "No \"Edit…\" button \(editButtonIndex).\n\(app.debugDescription)")
                editButton.click()
                let sheet = app.sheets.firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 10), "\(title): no sheet in round \(round).\n\(app.debugDescription)")
                let sheetTitle = sheet.descendants(matching: .any).matching(NSPredicate(format: "value == %@ OR label == %@", title, title)).firstMatch
                XCTAssertTrue(sheetTitle.waitForExistence(timeout: 5), "\(title): wrong sheet in round \(round).\n\(sheet.debugDescription)")
                if round == 1 {
                    attachScreenshot(of: app, named: title)
                }
                let cancel = sheet.buttons["Cancel"].firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 5), "\(title): no Cancel button.\n\(sheet.debugDescription)")
                cancel.click()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "\(title): the sheet didn't close.")
            }
        }
    }
#endif
