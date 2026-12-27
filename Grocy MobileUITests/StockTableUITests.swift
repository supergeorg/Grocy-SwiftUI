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
        /// Grocy web's saved layout of its stock overview, which the table shares (`StockTableWebState`).
        private let webStateKey = "user/settings/datatables_state_stock-overview-table"

        @MainActor
        func testStockTable() async throws {
            // Start without a layout saved by Grocy web or an earlier test.
            try await callAPI(webStateKey, method: "DELETE")
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product A \(suffix)"
            let otherName = "UI test product B \(suffix)"
            for productName in [name, otherName] {
                let product = try await createObject(
                    "products",
                    ["name": productName, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
                )
                try await callAPI("stock/products/\(product)/add", ["amount": 3, "price": 2.5])
                try await callAPI("stock/products/\(product)/open", ["amount": 1])
                // Empty the stock again, so the product can be deleted.
                addTeardownBlock {
                    try await self.callAPI("stock/products/\(product)/consume", ["amount": 3])
                }
            }

            let app = launchApp(macLayout: "table")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()

            let tableLayout = layoutButton(in: app, labeled: "Table (experimental)")
            XCTAssertTrue(tableLayout.waitForExistence(timeout: 10), "No layout switch.\n\(app.debugDescription)")
            // The table is the Mac's default, pinned by `launchApp`; a click would save the layout for the installed app.
            XCTAssertTrue(tableLayout.isSelected || (tableLayout.value as? Int) == 1, "The table isn't the selected layout.")

            // With its sections, the table is an outline, next to the sidebar's.
            let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 10), "The stock isn't shown as a table.\n\(app.debugDescription)")
            // The columns Grocy web shows at first, and the app's own.
            for column in ["Product", "Status", "Amount", "Next due date"] {
                XCTAssertTrue(table.buttons[column].firstMatch.exists, "No \"\(column)\" column.\n\(table.debugDescription)")
            }
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(table.debugDescription)")
            // Like on the web, the amount column also shows the opened amount.
            XCTAssertTrue(
                row.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "1 opened", "1 opened")).firstMatch
                    .exists,
                "No opened amount in the amount column.\n\(row.debugDescription)"
            )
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

        /// The visible columns and the sort come from Grocy web's saved layout, and a change goes back to it.
        @MainActor
        func testStockTableSharesGrocyWebLayout() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product A \(suffix)"
            let otherName = "UI test product B \(suffix)"
            for (productName, amount) in [(name, 2), (otherName, 5)] {
                let product = try await createObject(
                    "products",
                    ["name": productName, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
                )
                try await callAPI("stock/products/\(product)/add", ["amount": amount, "price": 2.5])
                addTeardownBlock {
                    try await self.callAPI("stock/products/\(product)/consume", ["amount": amount])
                }
            }
            // As Grocy web saves it: the value and the min. stock amount shown, the product group hidden, sorted by
            // amount, descending. 20 columns, the test server has no userfields.
            let visibleColumns: Set<Int> = [0, 1, 3, 4, 5, 13]
            let columns = (0..<20).map { index in ["visible": visibleColumns.contains(index), "search": ["search": ""]] as [String: Any] }
            let state: [String: Any] = ["time": 1_764_370_000_000, "start": 0, "length": 10, "order": [[3, "desc"]], "columns": columns]
            let stateJSON = String(decoding: try JSONSerialization.data(withJSONObject: state), as: UTF8.self)
            try await callAPI(webStateKey, ["value": stateJSON], method: "PUT")
            addTeardownBlock {
                try await self.callAPI(self.webStateKey, method: "DELETE")
            }

            let app = launchApp(macLayout: "table")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()
            let tableLayout = layoutButton(in: app, labeled: "Table (experimental)")
            XCTAssertTrue(tableLayout.waitForExistence(timeout: 10), "No layout switch.\n\(app.debugDescription)")
            // The table is the Mac's default, pinned by `launchApp`; a click would save the layout for the installed app.
            XCTAssertTrue(tableLayout.isSelected || (tableLayout.value as? Int) == 1, "The table isn't the selected layout.")

            let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 10), "The stock isn't shown as a table.\n\(app.debugDescription)")
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            let otherRow = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", otherName, otherName)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(table.debugDescription)")
            XCTAssertTrue(otherRow.waitForExistence(timeout: 15), "The other product isn't in the table.")
            XCTAssertTrue(table.buttons["Value"].firstMatch.waitForExistence(timeout: 10), "The value column isn't shown.\n\(table.debugDescription)")
            XCTAssertTrue(table.buttons["Min. stock amount"].firstMatch.exists, "The min. stock amount column isn't shown.")
            XCTAssertFalse(table.buttons["Product group"].firstMatch.exists, "The product group column is shown.")
            XCTAssertLessThan(otherRow.frame.minY, row.frame.minY, "Not sorted by amount, descending.")
            attachScreenshot(of: app, named: "Stock table with Grocy web's layout")

            // Hide the value column from the header's context menu: the change is saved for Grocy web.
            table.buttons["Product"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
            let valueItem = app.menuItems["Value"].firstMatch
            XCTAssertTrue(valueItem.waitForExistence(timeout: 5), "No column menu.\n\(app.debugDescription)")
            valueItem.click()
            XCTAssertFalse(table.buttons["Value"].firstMatch.waitForExistence(timeout: 2), "The value column is still shown.")

            var savedColumns: [[String: Any]] = []
            // The app saves the layout 10 seconds after the last change.
            for _ in 1...20 {
                sleep(1)
                let data = try await callAPI(webStateKey, method: "GET")
                let setting = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let saved = (setting?["value"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
                savedColumns = saved?["columns"] as? [[String: Any]] ?? []
                if savedColumns.count == 20, savedColumns[4]["visible"] as? Bool == false { break }
            }
            guard savedColumns.count == 20 else {
                XCTFail("The layout's columns changed: \(savedColumns)")
                return
            }
            XCTAssertEqual(savedColumns[4]["visible"] as? Bool, false, "Hiding the value wasn't saved.")
            XCTAssertEqual(savedColumns[13]["visible"] as? Bool, true, "The min. stock amount column was changed.")
            XCTAssertEqual(savedColumns[2]["visible"] as? Bool, false, "The product group column was changed.")
        }

        /// Sorting by any column, the product group too, keeps the app running and changes the order. With a product
        /// picture: after a sort, the Mac's table laid out the picture's cell without the view model and crashed.
        @MainActor
        func testSortingByEveryColumn() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product A \(suffix)"
            let otherName = "UI test product B \(suffix)"
            let pictureName = "uitest-\(suffix).png"
            try await uploadFile(Self.pngPixel, group: "productpictures", fileName: pictureName)
            for (index, productName) in [name, otherName].enumerated() {
                let group = try await createObject("product_groups", ["name": "UI test group \(index) \(suffix)"])
                let product = try await createObject(
                    "products",
                    [
                        "name": productName, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2,
                        "product_group_id": group, "picture_file_name": pictureName,
                    ]
                )
                try await callAPI("stock/products/\(product)/add", ["amount": index + 1, "price": 2.5])
                addTeardownBlock {
                    try await self.callAPI("stock/products/\(product)/consume", ["amount": index + 1])
                }
            }
            // Every column of Grocy web's stock overview shown, sorted by product group.
            let columns = (0..<20).map { _ in ["visible": true, "search": ["search": ""]] as [String: Any] }
            let state: [String: Any] = ["time": 1_764_370_000_000, "start": 0, "length": 10, "order": [[2, "asc"]], "columns": columns]
            let stateJSON = String(decoding: try JSONSerialization.data(withJSONObject: state), as: UTF8.self)
            try await callAPI(webStateKey, ["value": stateJSON], method: "PUT")
            addTeardownBlock {
                try await self.callAPI(self.webStateKey, method: "DELETE")
            }

            let app = launchApp(macLayout: "table")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()

            let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 10), "The stock isn't shown as a table.\n\(app.debugDescription)")
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            let otherRow = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", otherName, otherName)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(table.debugDescription)")
            XCTAssertTrue(otherRow.waitForExistence(timeout: 15), "The other product isn't in the table.")
            let productGroup = table.buttons["Product group"].firstMatch
            XCTAssertTrue(productGroup.waitForExistence(timeout: 10), "The product group column isn't shown.\n\(table.debugDescription)")
            attachScreenshot(of: app, named: "Stock table sorted by product group")

            // The headers' labels are empty on the Mac, so they're found by their titles.
            let headers = [
                "Product group", "Product", "Status", "Amount", "Value", "Next due date", "Min. stock amount", "Product description",
                "Parent product", "Default location", "Default store", "Last purchased", "Last price", "Average price",
            ]
            var clickedHeaders: [String] = []
            for header in headers {
                let button = table.buttons[header].firstMatch
                guard button.exists, button.frame.width > 0 else { continue }
                clickedHeaders.append(header)
                var orders = [row.frame.minY < otherRow.frame.minY]
                for _ in 1...2 {
                    // Another app may have taken the focus.
                    app.activate()
                    // By coordinate: the header lies under the filter bar's safe area, which fails XCUI's hit test.
                    button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
                    sleep(1)
                    XCTAssertNotEqual(app.state, .notRunning, "The app crashed after sorting by \(header).")
                    guard app.state != .notRunning else { return }
                    orders.append(row.frame.minY < otherRow.frame.minY)
                }
                if header == "Product group" {
                    XCTAssertEqual(Set(orders).count, 2, "Clicking the product group column didn't change the order.")
                }
            }
            XCTAssertTrue(clickedHeaders.contains("Product group"), "The product group header wasn't clicked. Clicked: \(clickedHeaders)")
            XCTContext.runActivity(named: "Sorted by \(clickedHeaders.joined(separator: ", "))") { _ in }
        }

        /// The stock entries of a product as a table, opened from the stock table, and from a row's menu in windows.
        @MainActor
        func testStockEntriesTable() async throws {
            let entriesStateKey = "user/settings/datatables_state_stockentries-table"
            try await callAPI(entriesStateKey, method: "DELETE")
            addTeardownBlock {
                try await self.callAPI(entriesStateKey, method: "DELETE")
            }
            let name = "UI test product \(UUID().uuidString.prefix(8))"
            let product = try await createObject(
                "products",
                ["name": name, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
            )
            addTeardownBlock {
                try await self.callAPI("stock/products/\(product)/consume", ["amount": 7])
            }
            try await callAPI("stock/products/\(product)/add", ["amount": 2, "price": 2.5, "best_before_date": "2020-01-31", "note": "First entry"])
            try await callAPI("stock/products/\(product)/add", ["amount": 5, "price": 1.5, "best_before_date": "2999-12-31", "note": "Second entry"])

            let app = launchApp(macLayout: "table")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()
            let stockTable = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            let stockRow = stockTable.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(stockRow.waitForExistence(timeout: 15), "The product isn't in the table.\n\(app.debugDescription)")
            let productCell = stockRow.cells.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            productCell.doubleClick()

            func entryText(_ text: String) -> XCUIElement {
                app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text)).firstMatch
            }
            let first = entryText("First entry")
            let second = entryText("Second entry")
            XCTAssertTrue(first.waitForExistence(timeout: 15), "The entry isn't in the table.\n\(app.debugDescription)")
            XCTAssertTrue(second.exists, "The second entry isn't in the table.")
            for column in ["Amount", "Status", "Due date", "Location", "Store", "Price", "Purchased date", "Note"] {
                XCTAssertTrue(app.buttons[column].firstMatch.exists, "No \"\(column)\" column.\n\(app.debugDescription)")
            }
            XCTAssertFalse(app.buttons["Timestamp"].firstMatch.exists, "The timestamp column is shown at first.")
            XCTAssertLessThan(first.frame.minY, second.frame.minY, "Not in the order of the due dates.")
            attachScreenshot(of: app, named: "Stock entries table")

            // Sorting by the amount, descending with the second click.
            let amountHeader = app.buttons["Amount"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            amountHeader.click()
            sleep(1)
            amountHeader.click()
            sleep(1)
            XCTAssertLessThan(second.frame.minY, first.frame.minY, "Not sorted by amount, descending.")

            // The header's menu shows the timestamp column, and Grocy web gets the layout 10 seconds later.
            amountHeader.rightClick()
            let timestampItem = app.menuItems["Timestamp"].firstMatch
            XCTAssertTrue(timestampItem.waitForExistence(timeout: 5), "No column menu.\n\(app.debugDescription)")
            timestampItem.click()
            XCTAssertTrue(app.buttons["Timestamp"].firstMatch.waitForExistence(timeout: 5), "The timestamp column isn't shown.")
            // The window is narrower than the table: the last columns have to be scrolled into view.
            let tableArea = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
            tableArea.scroll(byDeltaX: -2000, deltaY: 0)
            sleep(1)
            attachScreenshot(of: app, named: "Stock entries table with timestamp")
            tableArea.scroll(byDeltaX: 2000, deltaY: 0)
            var saved: [String: Any]?
            for _ in 1...20 {
                sleep(1)
                let data = try await callAPI(entriesStateKey, method: "GET")
                let setting = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                saved = (setting?["value"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
                if saved != nil { break }
            }
            let columns = saved?["columns"] as? [[String: Any]] ?? []
            XCTAssertEqual(columns.count, 12, "The web table has 12 columns.")
            XCTAssertEqual(columns.indices.contains(10) ? columns[10]["visible"] as? Bool : nil, true, "Showing the timestamp wasn't saved.")
            XCTAssertEqual((saved?["order"] as? [[Any]])?.first?.first as? Int, 3, "The sort by amount wasn't saved.")

            // The menu has the entry's actions; a double click opens its form.
            // On the amount, because the note can be outside the window.
            let cell = entryText("2 Piece").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            cell.rightClick()
            XCTAssertTrue(app.menuItems["Edit entry"].firstMatch.waitForExistence(timeout: 5), "No context menu.\n\(app.debugDescription)")
            XCTAssertTrue(app.menuItems["Consume this stock entry"].firstMatch.exists, "No consume action.")
            attachScreenshot(of: app, named: "Stock entries table context menu")
            app.typeKey(.escape, modifierFlags: [])
            cell.doubleClick()
            XCTAssertTrue(app.toolbars.buttons["Save"].firstMatch.waitForExistence(timeout: 10), "The form didn't open.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Stock entry form from the table")
            app.toolbars.buttons["Back"].firstMatch.click()
            XCTAssertTrue(first.waitForExistence(timeout: 10), "The table didn't come back.")
            app.toolbars.buttons["Back"].firstMatch.click()

            // The row's menu opens the entries and the product overview in windows of their own, with the layout switch.
            // A window's title is the page's title and subtitle, the product.
            func productWindow(_ page: String) -> XCUIElement {
                app.windows.matching(NSPredicate(format: "title BEGINSWITH %@ AND title CONTAINS %@", page, name)).firstMatch
            }
            XCTAssertTrue(stockRow.waitForExistence(timeout: 10), "The stock table didn't come back.")
            productCell.rightClick()
            let entriesItem = app.menuItems["Stock entries"].firstMatch
            XCTAssertTrue(entriesItem.waitForExistence(timeout: 5), "No stock entries in the menu.")
            entriesItem.click()
            let entriesWindow = productWindow("Stock entries")
            XCTAssertTrue(entriesWindow.waitForExistence(timeout: 10), "No stock entries window.\n\(app.debugDescription)")
            XCTAssertEqual(app.sheets.count, 0, "The stock entries opened in a sheet.")
            XCTAssertTrue(
                entriesWindow.toolbars.descendants(matching: .any)["Table (experimental)"].firstMatch.waitForExistence(timeout: 5),
                "No layout switch in the window.\n\(entriesWindow.debugDescription)"
            )
            attachScreenshot(of: app, named: "Stock entries window")
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(entriesWindow.waitForNonExistence(timeout: 5), "The window didn't close.")

            productCell.rightClick()
            let overviewItem = app.menuItems["Product overview"].firstMatch
            XCTAssertTrue(overviewItem.waitForExistence(timeout: 5), "No product overview in the menu.")
            overviewItem.click()
            let overviewWindow = productWindow("Product overview")
            XCTAssertTrue(overviewWindow.waitForExistence(timeout: 10), "No product overview window.\n\(app.debugDescription)")
            XCTAssertEqual(app.sheets.count, 0, "The product overview opened in a sheet.")
            attachScreenshot(of: app, named: "Product overview window")
            let entriesLink = overviewWindow.buttons["Stock entries"].firstMatch
            XCTAssertTrue(entriesLink.waitForExistence(timeout: 10), "No link to the stock entries.\n\(overviewWindow.debugDescription)")
            entriesLink.click()
            // The page's title becomes the window's.
            let pushedWindow = productWindow("Stock entries")
            XCTAssertTrue(pushedWindow.waitForExistence(timeout: 10), "The stock entries didn't open.\n\(app.debugDescription)")
            XCTAssertTrue(
                pushedWindow.toolbars.descendants(matching: .any)["Table (experimental)"].firstMatch.waitForExistence(timeout: 5),
                "No layout switch in the overview's window.\n\(pushedWindow.debugDescription)"
            )
            attachScreenshot(of: app, named: "Stock entries in the product overview window")
        }

        /// The table's entries in groups by location, and filtered by one of them.
        @MainActor
        func testStockEntriesTableGroupsAndFilter() async throws {
            let name = "UI test product \(UUID().uuidString.prefix(8))"
            let suffix = UUID().uuidString.prefix(8)
            let locationNames = ["A location \(suffix)", "B location \(suffix)"]
            let locationA = try await createObject("locations", ["name": locationNames[0], "active": 1])
            let locationB = try await createObject("locations", ["name": locationNames[1], "active": 1])
            let product = try await createObject(
                "products",
                ["name": name, "location_id": locationB, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
            )
            addTeardownBlock {
                try await self.callAPI("stock/products/\(product)/consume", ["amount": 7])
            }
            try await callAPI("stock/products/\(product)/add", ["amount": 2, "best_before_date": "2020-01-31", "location_id": locationB])
            try await callAPI("stock/products/\(product)/add", ["amount": 5, "best_before_date": "2999-12-31", "location_id": locationA])

            let app = launchApp(macLayout: "table", stockEntriesGrouping: "location")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()
            let stockTable = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            let stockRow = stockTable.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(stockRow.waitForExistence(timeout: 15), "The product isn't in the table.\n\(app.debugDescription)")
            stockRow.cells.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleClick()

            func text(_ text: String) -> XCUIElement {
                app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", text, text)).firstMatch
            }
            let two = text("2 Piece")
            let five = text("5 Piece")
            XCTAssertTrue(two.waitForExistence(timeout: 15), "The entry isn't in the table.\n\(app.debugDescription)")
            XCTAssertTrue(five.exists, "The second entry isn't in the table.")
            XCTAssertLessThan(five.frame.minY, two.frame.minY, "The groups aren't in the order of the locations.")
            XCTAssertLessThan(text(locationNames[0]).frame.minY, five.frame.minY, "No header above the first group.")
            attachScreenshot(of: app, named: "Stock entries table in groups")

            app.toolbars.buttons["Filter"].firstMatch.click()
            let picker = app.sheets.popUpButtons.firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5), "No location filter.\n\(app.debugDescription)")
            picker.click()
            let option = app.menuItems[locationNames[0]].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "The location can't be picked.\n\(app.debugDescription)")
            option.click()
            XCTAssertTrue(two.waitForNonExistence(timeout: 5), "The entry in the other location is still in the table.")
            XCTAssertTrue(five.exists, "The entry in the location isn't in the table.")
            attachScreenshot(of: app, named: "Stock entries table filtered")
        }

        /// The filter for products on a shopping list, which the table has instead of a shopping list column.
        @MainActor
        func testShoppingListFilter() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product A \(suffix)"
            let otherName = "UI test product B \(suffix)"
            var productIDs: [Int] = []
            for productName in [name, otherName] {
                let product = try await createObject(
                    "products",
                    ["name": productName, "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
                )
                productIDs.append(product)
                try await callAPI("stock/products/\(product)/add", ["amount": 3, "price": 2.5])
                addTeardownBlock {
                    try await self.callAPI("stock/products/\(product)/consume", ["amount": 3])
                }
            }
            try await createObject("shopping_list", ["product_id": productIDs[0], "amount": 1, "shopping_list_id": 1])

            let app = launchApp(macLayout: "table")
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Stock overview", "Stock overview, ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()
            let tableLayout = layoutButton(in: app, labeled: "Table (experimental)")
            XCTAssertTrue(tableLayout.waitForExistence(timeout: 10), "No layout switch.\n\(app.debugDescription)")
            // The table is the Mac's default, pinned by `launchApp`; a click would save the layout for the installed app.
            XCTAssertTrue(tableLayout.isSelected || (tableLayout.value as? Int) == 1, "The table isn't the selected layout.")

            let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            let otherRow = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", otherName, otherName)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(app.debugDescription)")
            XCTAssertTrue(otherRow.waitForExistence(timeout: 15), "The other product isn't in the table.")

            setShoppingListFilter("On a shopping list", in: app)
            // Whatever happens, don't leave the filter set: it's stored in the app's settings.
            addTeardownBlock { @MainActor in
                self.setShoppingListFilter("All", in: app)
            }
            XCTAssertTrue(row.waitForExistence(timeout: 10), "The product on the shopping list is hidden.")
            XCTAssertFalse(otherRow.waitForExistence(timeout: 3), "A product that isn't on a shopping list is shown.")
            attachScreenshot(of: app, named: "Stock table filtered by shopping list")

            setShoppingListFilter("Not on a shopping list", in: app)
            XCTAssertTrue(otherRow.waitForExistence(timeout: 10), "The product that isn't on a shopping list is hidden.")
            XCTAssertFalse(row.waitForExistence(timeout: 3), "A product on a shopping list is shown.")
        }

        /// Sets the shopping list filter in the filter sheet.
        @MainActor
        private func setShoppingListFilter(_ option: String, in app: XCUIApplication) {
            let filterButton = app.toolbars.buttons["Filter"].firstMatch
            guard filterButton.waitForExistence(timeout: 5) else { return }
            filterButton.click()
            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 5), "No filter sheet.\n\(app.debugDescription)")
            // On the Mac, the picker's label is a text of its own next to the pop-up button, in the same row.
            let label = sheet.staticTexts["Shopping list"].firstMatch
            XCTAssertTrue(label.waitForExistence(timeout: 5), "No shopping list filter.\n\(sheet.debugDescription)")
            let pickers = sheet.popUpButtons.allElementsBoundByIndex
            guard let picker = pickers.min(by: { abs($0.frame.midY - label.frame.midY) < abs($1.frame.midY - label.frame.midY) }) else {
                XCTFail("No shopping list filter.\n\(sheet.debugDescription)")
                return
            }
            picker.click()
            let item = app.menuItems[option].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "No \"\(option)\" option.\n\(app.debugDescription)")
            item.click()
            // The confirm button closes the sheet.
            app.typeKey(.return, modifierFlags: [])
            if sheet.waitForExistence(timeout: 1) {
                sheet.buttons.element(boundBy: sheet.buttons.count - 1).click()
            }
        }

        /// A PNG of one white pixel.
        private static let pngPixel = Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=="
        )!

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
