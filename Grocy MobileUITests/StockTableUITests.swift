//
//  StockTableUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 29.11.26.
//

import XCTest

/// The stock overview as a table on the Mac (experimental), against a local Grocy test server (see `GrocyUITestCase`).
final class StockTableUITests: GrocyUITestCase {
    #if os(macOS)
        @MainActor
        func testStockTable() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product A \(suffix)"
            let otherName = "UI test product B \(suffix)"
            for productName in [name, otherName] {
                let product = try await createObject(
                    "products",
                    ["name": productName, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
                )
                try await callAPI("stock/products/\(product)/add", ["amount": 3, "price": 2.5])
                // Empty the stock again, so the product can be deleted.
                addTeardownBlock {
                    try await self.callAPI("stock/products/\(product)/consume", ["amount": 3])
                }
            }

            let app = launchApp()
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()

            let tableLayout = layoutButton(in: app, labeled: "Table (experimental)")
            XCTAssertTrue(tableLayout.waitForExistence(timeout: 10), "No layout switch.\n\(app.debugDescription)")
            tableLayout.click()
            // The layout is stored in the app's settings: switch back to the list, whatever happens.
            addTeardownBlock { @MainActor in
                let listLayout = self.layoutButton(in: app, labeled: "List")
                if listLayout.exists {
                    listLayout.click()
                }
            }

            // With its sections, the table is an outline, next to the sidebar's.
            let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 10), "The stock isn't shown as a table.\n\(app.debugDescription)")
            for column in ["Product", "Status", "Amount", "Value", "Next due date"] {
                XCTAssertTrue(table.buttons[column].firstMatch.exists, "No \"\(column)\" column.\n\(table.debugDescription)")
            }
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(table.debugDescription)")
            attachScreenshot(of: app, named: "Stock table")

            // Sorting by a column changes the overview's sort setting too. The product column is always visible;
            // the others may be scrolled out of a small window.
            let otherRow = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", otherName, otherName)).firstMatch
            XCTAssertTrue(otherRow.waitForExistence(timeout: 15), "The other product isn't in the table.")
            var orders = [row.frame.minY < otherRow.frame.minY]
            for _ in 1...2 {
                // By coordinate: the header lies under the filter bar's safe area, which fails XCUI's hit test.
                table.buttons["Product"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
                sleep(1)
                orders.append(row.frame.minY < otherRow.frame.minY)
            }
            XCTAssertTrue(app.state == .runningForeground, "The app crashed after sorting.")
            XCTAssertEqual(Set(orders).count, 2, "Clicking the product column didn't change the order.")
            attachScreenshot(of: app, named: "Stock table sorted")

            // The context menu has the product's actions.
            // The row reaches left of the window (the sidebar's width), which fails XCUI's hit test: click its product cell.
            let productCell = row.cells.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            productCell.rightClick()
            let consume = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", "Consume")).firstMatch
            XCTAssertTrue(consume.waitForExistence(timeout: 5), "No context menu.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Stock table context menu")
            app.typeKey(.escape, modifierFlags: [])

            // A double click opens the product's stock entries.
            productCell.doubleClick()
            let back = app.toolbars.buttons["Back"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 10), "The stock entries didn't open.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Stock entries from the table")
            back.click()
            XCTAssertTrue(table.waitForExistence(timeout: 10), "The table didn't come back.")
        }

        @MainActor
        private func layoutButton(in app: XCUIApplication, labeled label: String) -> XCUIElement {
            app.toolbars.descendants(matching: .any).matching(
                NSPredicate(
                    format: "label == %@ AND (elementType == %d OR elementType == %d)",
                    label,
                    XCUIElement.ElementType.radioButton.rawValue,
                    XCUIElement.ElementType.button.rawValue
                )
            ).firstMatch
        }
    #endif
}
