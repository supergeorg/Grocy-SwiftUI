//
//  OverviewTablesUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 29.11.26.
//

import XCTest

#if os(macOS)
    import AppKit
    import CoreText
#endif

/// The shopping list, the chores, tasks and batteries overviews and the master data lists as tables on the Mac
/// (experimental), against a local Grocy test server (see `GrocyUITestCase`).
final class OverviewTablesUITests: GrocyUITestCase {
    #if os(macOS)
        @MainActor
        func testOverviewTables() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let note = "UI test note \(suffix)"
            let chore = "UI test chore \(suffix)"
            let task = "UI test task \(suffix)"
            let battery = "UI test battery \(suffix)"
            _ = try await createObject("shopping_list", ["note": note, "amount": 2, "shopping_list_id": 1])
            // A done item, so the filter bar shows the done capsule.
            _ = try await createObject("shopping_list", ["note": "\(note) done", "amount": 1, "shopping_list_id": 1, "done": 1])
            _ = try await createObject("chores", ["name": chore, "period_type": "manually"])
            _ = try await createObject("tasks", ["name": task])
            _ = try await createObject("batteries", ["name": battery, "charge_interval_days": 0])

            let app = launchApp(macLayout: "table")
            let overviews: [(entry: String, name: String, columns: [String])] = [
                ("Shopping list", note, ["Done", "Amount"]),
                ("Chores overview", chore, ["Chore", "Status", "Next estimated tracking", "Last tracked"]),
                ("Tasks", task, ["Done", "Task", "Status", "Due", "Category", "Assigned to"]),
                ("Batteries overview", battery, ["Battery", "Status", "Used in", "Last charged", "Next planned charge cycle"]),
            ]
            for overview in overviews {
                openSidebarEntry(overview.entry, in: app)
                let table = showTable(in: app)
                for column in overview.columns {
                    XCTAssertTrue(
                        table.buttons[column].firstMatch.waitForExistence(timeout: 5),
                        "\(overview.entry): no \"\(column)\" column.\n\(table.debugDescription)"
                    )
                }
                let row = table.descendants(matching: .any).matching(
                    NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", overview.name, overview.name)
                )
                .firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 15), "\(overview.entry): \"\(overview.name)\" isn't in the table.\n\(table.debugDescription)")
                attachScreenshot(of: app, named: "\(overview.entry) table")
                // The context menu has the row's actions.
                row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
                XCTAssertTrue(app.menuItems.firstMatch.waitForExistence(timeout: 5), "\(overview.entry): no context menu.")
                attachScreenshot(of: app, named: "\(overview.entry) table context menu")
                app.typeKey(.escape, modifierFlags: [])
            }
        }

        /// The columns of Grocy web's overviews that need more than the overview's own data: the stock's last purchase and
        /// prices, the shopping list's last price and barcodes, the products' picture and the userfields shown in tables.
        /// Hidden at first, like on the web; shown here from the header's context menu.
        @MainActor
        func testGrocyWebColumns() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let letters = suffix.lowercased().filter(\.isLetter)
            let product = "UI test product \(suffix)"
            let barcode = "40\(suffix.filter(\.isNumber))4711"
            let productField = "UI test product field \(suffix)"
            let choreField = "UI test chore field \(suffix)"
            let chore = "UI test chore \(suffix)"
            let locationID = try await createObject("locations", ["name": "UI test location \(suffix)"])
            let unitID = try await createObject("quantity_units", ["name": "UI test unit \(suffix)"])
            let productID = try await createObject(
                "products",
                ["name": product, "location_id": locationID, "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID]
            )
            _ = try await createObject("product_barcodes", ["product_id": productID, "barcode": barcode])
            _ = try await createObject(
                "userfields",
                ["entity": "products", "name": "uitestproduct\(letters)", "caption": productField, "type": "text-single-line", "show_as_column_in_tables": 1]
            )
            try await callAPI("userfields/products/\(productID)", ["uitestproduct\(letters)": "Crunchy"], method: "PUT")
            let choreID = try await createObject("chores", ["name": chore, "period_type": "manually"])
            _ = try await createObject(
                "userfields",
                ["entity": "chores", "name": "uitestchore\(letters)", "caption": choreField, "type": "text-single-line", "show_as_column_in_tables": 1]
            )
            try await callAPI("userfields/chores/\(choreID)", ["uitestchore\(letters)": "Weekly"], method: "PUT")
            _ = try await createObject("shopping_list", ["product_id": productID, "amount": 3, "shopping_list_id": 1])
            try await callAPI("stock/products/\(productID)/add", ["amount": 2, "price": 1.25])
            // Run before the fixtures are deleted: a product in stock can't be deleted. Showing a column saves the layout
            // for Grocy web, so the saved layouts go too.
            addTeardownBlock {
                try await self.callAPI("stock/products/\(productID)/consume", ["amount": 2])
                for table in ["stock-overview-table", "shoppinglist-table", "chores-overview-table"] {
                    _ = try? await self.callAPI("user/settings/datatables_state_\(table)", method: "DELETE")
                }
            }

            let app = launchApp(macLayout: "table")

            openSidebarEntry("Stock overview", in: app)
            var table = showTable(in: app)
            XCTAssertTrue(
                table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", product, product)).firstMatch
                    .waitForExistence(timeout: 15),
                "The product isn't in the stock table.\n\(table.debugDescription)"
            )
            for column in ["Last purchased", "Last price", "Average price", "Product picture", productField] {
                showColumn(column, of: table, header: "Amount", in: app)
            }
            for value in ["Crunchy", "per UI test unit"] {
                XCTAssertTrue(
                    table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", value, value)).firstMatch
                        .waitForExistence(timeout: 15),
                    "The stock table doesn't show \"\(value)\".\n\(table.debugDescription)"
                )
            }
            attachScreenshot(of: app, named: "Stock table with Grocy web's columns")

            openSidebarEntry("Shopping list", in: app)
            table = showTable(in: app)
            for column in ["Last price (Unit)", "Last price (Total)", "Barcodes", productField] {
                showColumn(column, of: table, header: "Amount", in: app)
            }
            for value in [barcode, "Crunchy"] {
                XCTAssertTrue(
                    table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", value, value)).firstMatch
                        .waitForExistence(timeout: 15),
                    "The shopping list table doesn't show \"\(value)\".\n\(table.debugDescription)"
                )
            }
            attachScreenshot(of: app, named: "Shopping list table with Grocy web's columns")

            openSidebarEntry("Chores overview", in: app)
            table = showTable(in: app)
            showColumn(choreField, of: table, header: "Chore", in: app)
            XCTAssertTrue(
                table.descendants(matching: .any).matching(NSPredicate(format: "value == %@ OR label == %@", "Weekly", "Weekly")).firstMatch
                    .waitForExistence(timeout: 15),
                "The chores table doesn't show the userfield.\n\(table.debugDescription)"
            )
            attachScreenshot(of: app, named: "Chores table with a userfield")

            openMasterData("Products", in: app)
            table = showTable(in: app)
            table.buttons["Name"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
            XCTAssertTrue(app.menuItems["Product picture"].firstMatch.waitForExistence(timeout: 5), "The products table has no picture column.")
            app.typeKey(.escape, modifierFlags: [])
        }

        /// Shows a hidden column from the table header's context menu (a shown column stays shown).
        @MainActor
        private func showColumn(_ column: String, of table: XCUIElement, header: String, in app: XCUIApplication) {
            let headerButton = table.buttons[header].firstMatch
            XCTAssertTrue(headerButton.waitForExistence(timeout: 10), "No \"\(header)\" column.\n\(table.debugDescription)")
            if table.buttons[column].firstMatch.exists { return }
            headerButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
            let item = app.menuItems[column].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "No \"\(column)\" in the column menu.\n\(app.debugDescription)")
            item.click()
            XCTAssertTrue(table.buttons[column].firstMatch.waitForExistence(timeout: 5), "The \"\(column)\" column isn't shown.")
        }

        /// A master data list as a table, with the columns of Grocy web's saved layout, and a change saved back to it.
        @MainActor
        func testMasterDataTableSharesGrocyWebLayout() async throws {
            let webStateKey = "user/settings/datatables_state_locations-table"
            let name = "UI test location \(UUID().uuidString.prefix(8))"
            _ = try await createObject("locations", ["name": name, "description": "Shelf by the door"])
            // As Grocy web saves it: the description hidden. 3 columns, the test server has no userfields.
            let state: [String: Any] = [
                "time": 1_764_370_000_000, "start": 0, "length": 10, "order": [[1, "asc"]],
                "columns": [["visible": true], ["visible": true], ["visible": false]],
            ]
            try await callAPI(webStateKey, ["value": String(decoding: try JSONSerialization.data(withJSONObject: state), as: UTF8.self)], method: "PUT")
            addTeardownBlock {
                try await self.callAPI(webStateKey, method: "DELETE")
            }

            let app = launchApp(macLayout: "table")
            openMasterData("Locations", in: app)
            let table = showTable(in: app)
            XCTAssertTrue(table.buttons["Name"].firstMatch.waitForExistence(timeout: 5), "No name column.\n\(table.debugDescription)")
            let row = table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The location isn't in the table.\n\(table.debugDescription)")
            XCTAssertFalse(table.buttons["Description"].firstMatch.waitForExistence(timeout: 3), "The description column is shown.")
            attachScreenshot(of: app, named: "Locations table with Grocy web's layout")

            // Show the description from the header's context menu: the change is saved for Grocy web.
            table.buttons["Name"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
            let descriptionItem = app.menuItems["Description"].firstMatch
            XCTAssertTrue(descriptionItem.waitForExistence(timeout: 5), "No column menu.\n\(app.debugDescription)")
            descriptionItem.click()
            XCTAssertTrue(table.buttons["Description"].firstMatch.waitForExistence(timeout: 5), "The description column isn't shown.")
            attachScreenshot(of: app, named: "Locations table with the description")

            var savedColumns: [[String: Any]] = []
            // The app saves the layout 10 seconds after the last change.
            for _ in 1...20 {
                sleep(1)
                let data = try await callAPI(webStateKey, method: "GET")
                let setting = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let saved = (setting?["value"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
                savedColumns = saved?["columns"] as? [[String: Any]] ?? []
                if savedColumns.count == 3, savedColumns[2]["visible"] as? Bool == true { break }
            }
            XCTAssertEqual(savedColumns.count, 3, "The layout wasn't saved with Grocy web's columns.")
            XCTAssertEqual(savedColumns.last?["visible"] as? Bool, true, "The description isn't saved as shown.")
        }

        /// The userfields and user entities as tables, with Grocy web's columns, and a userfield shown in tables as a
        /// column of the master data table it belongs to.
        @MainActor
        func testUserfieldTables() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let location = "UI test location \(suffix)"
            let caption = "UI test field \(suffix)"
            let fieldName = "uitest\(suffix.lowercased().filter(\.isLetter))"
            let entityCaption = "UI test entity \(suffix)"
            let locationID = try await createObject("locations", ["name": location])
            _ = try await createObject(
                "userfields",
                ["entity": "locations", "name": fieldName, "caption": caption, "type": "text-single-line", "show_as_column_in_tables": 1]
            )
            try await callAPI("userfields/locations/\(locationID)", [fieldName: "Top shelf"], method: "PUT")
            _ = try await createObject("userentities", ["name": "uitest\(suffix.lowercased().filter(\.isLetter))", "caption": entityCaption])

            let app = launchApp(macLayout: "table")
            let masterData: [(entry: String, name: String, columns: [String])] = [
                ("Userfields", fieldName, ["Name", "Entity", "Caption", "Type", "Sort number"]),
                ("User entities", entityCaption, ["Name", "Caption"]),
                ("Locations", "Top shelf", ["Name", caption]),
            ]
            for list in masterData {
                openMasterData(list.entry, in: app)
                let table = showTable(in: app)
                for column in list.columns {
                    XCTAssertTrue(
                        table.buttons[column].firstMatch.waitForExistence(timeout: 10),
                        "\(list.entry): no \"\(column)\" column.\n\(table.debugDescription)"
                    )
                }
                let cell = table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", list.name, list.name))
                    .firstMatch
                XCTAssertTrue(cell.waitForExistence(timeout: 15), "\(list.entry): \"\(list.name)\" isn't in the table.\n\(table.debugDescription)")
                attachScreenshot(of: app, named: "\(list.entry) table")
            }
        }

        /// A product opened from the products table shows its whole form on one page, the barcodes in a sheet.
        @MainActor
        func testProductFormFromTable() async throws {
            try await checkProductForm(layout: "table")
        }

        /// The same from the products list.
        @MainActor
        func testProductFormFromList() async throws {
            try await checkProductForm(layout: "list")
        }

        /// The products table opens a product's overview from its context menu.
        @MainActor
        func testProductOverviewFromTable() async throws {
            try await checkProductOverview(layout: "table")
        }

        /// The same from the products list.
        @MainActor
        func testProductOverviewFromList() async throws {
            try await checkProductOverview(layout: "list")
        }

        /// The products table marks a product with a picture with an icon after its name, like Grocy web.
        @MainActor
        func testProductPictureIcon() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let withPicture = "UI test picture \(suffix)"
            let withoutPicture = "UI test no picture \(suffix)"
            let locationID = try await createObject("locations", ["name": "UI test location \(suffix)"])
            let unitID = try await createObject("quantity_units", ["name": "UI test unit \(suffix)"])
            let units: [String: Any] = [
                "location_id": locationID, "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID,
            ]
            // Only the file name decides the icon, so no file is uploaded.
            _ = try await createObject("products", units.merging(["name": withPicture, "picture_file_name": "ui-test-\(suffix).jpg"]) { $1 })
            _ = try await createObject("products", units.merging(["name": withoutPicture]) { $1 })

            let app = launchApp(macLayout: "table")
            openMasterData("Products", in: app)
            let table = showTable(in: app)
            let row = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", withPicture, withPicture)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't shown.\n\(app.debugDescription)")
            let icon = row.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "This product has a picture")).firstMatch
            XCTAssertTrue(icon.waitForExistence(timeout: 5), "No picture icon.\n\(row.debugDescription)")
            let otherRow = table.outlineRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", withoutPicture, withoutPicture))
                .firstMatch
            XCTAssertTrue(otherRow.waitForExistence(timeout: 5), "The other product isn't shown.")
            XCTAssertFalse(
                otherRow.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "This product has a picture")).firstMatch.exists,
                "A product without a picture has the icon."
            )
            attachScreenshot(of: app, named: "Product picture icon")
        }

        /// The equipment table opens an item's instruction manual with a double click and edits it from the context menu.
        @MainActor
        func testEquipmentTable() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test equipment \(suffix)"
            let fileName = "ui-test-manual-\(suffix).pdf"
            let fileURL = try XCTUnwrap(URL(string: "\(serverURL)/api/files/equipmentmanuals/\(Data(fileName.utf8).base64EncodedString())"))
            var upload = URLRequest(url: fileURL)
            upload.httpMethod = "PUT"
            upload.setValue(apiKey, forHTTPHeaderField: "GROCY-API-KEY")
            upload.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            upload.httpBody = try manualPDF(text: "Manual \(suffix)")
            let (_, uploadResponse) = try await URLSession.shared.data(for: upload)
            XCTAssertEqual((uploadResponse as? HTTPURLResponse)?.statusCode, 204, "The manual wasn't uploaded.")
            addTeardownBlock { [apiKey] in
                var delete = URLRequest(url: fileURL)
                delete.httpMethod = "DELETE"
                delete.setValue(apiKey, forHTTPHeaderField: "GROCY-API-KEY")
                _ = try? await URLSession.shared.data(for: delete)
            }
            _ = try await createObject("equipment", ["name": name, "instruction_manual_file_name": fileName])

            let app = launchApp(macLayout: "table")
            openSidebarEntry("Equipment", in: app)
            let table = showTable(in: app)
            // The name's text: the outline row itself isn't hittable.
            let row = table.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The equipment isn't shown.\n\(table.debugDescription)")
            attachScreenshot(of: app, named: "Equipment table")

            // The context menu edits the equipment in a sheet.
            row.rightClick()
            let edit = app.menuItems["Edit"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "No \"Edit\" in the context menu.\n\(app.debugDescription)")
            edit.click()
            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The form didn't open.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Equipment form from the table")
            let cancel = sheet.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5), "The form has no Cancel button.\n\(sheet.debugDescription)")
            cancel.click()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "The form didn't close.")

            // A double click shows the details with the manual.
            row.doubleClick()
            let section = app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@ OR value == %@", "Instruction manual", "Instruction manual")
            ).firstMatch
            XCTAssertTrue(section.waitForExistence(timeout: 15), "The details didn't open.\n\(app.debugDescription)")
            let manualText = app.descendants(matching: .any).matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "Manual \(suffix)", "Manual \(suffix)")
            ).firstMatch
            let shown = manualText.waitForExistence(timeout: 15)
            attachScreenshot(of: app, named: "Equipment details from the table")
            XCTAssertTrue(shown, "The manual isn't shown.\n\(app.debugDescription)")
        }

        /// A one-page PDF with a line of text, as an instruction manual.
        private func manualPDF(text: String) throws -> Data {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
            let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
            context.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 36)])
            )
            context.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(line, context)
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }

        /// The recipes table shows Grocy web's columns, and a double click opens the recipe.
        @MainActor
        func testRecipesTable() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test recipe \(suffix)"
            let productID = try await createObject(
                "products",
                ["name": "UI test product \(suffix)", "location_id": 2, "qu_id_purchase": 2, "qu_id_stock": 2, "qu_id_consume": 2, "qu_id_price": 2]
            )
            let recipeID = try await createObject("recipes", ["name": name, "base_servings": 1, "desired_servings": 1])
            _ = try await createObject("recipes_pos", ["recipe_id": recipeID, "product_id": productID, "amount": 1, "qu_id": 2])

            let app = launchApp(macLayout: "table")
            openSidebarEntry("Recipes", in: app)
            let table = app.tables.firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 15), "No recipes table.\n\(app.debugDescription)")
            for header in ["Name", "Due score", "Requirements fulfilled"] {
                XCTAssertTrue(
                    table.buttons[header].firstMatch.waitForExistence(timeout: 5) || table.staticTexts[header].firstMatch.exists,
                    "No column \"\(header)\".\n\(table.debugDescription)"
                )
            }
            let row = table.tableRows.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The recipe isn't shown.\n\(table.debugDescription)")
            let status = row.descendants(matching: .any).matching(
                NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", "Not enough in stock", "Not enough in stock")
            ).firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 10), "The requirements aren't shown.\n\(row.debugDescription)")
            attachScreenshot(of: app, named: "Recipes table")

            row.doubleClick()
            let ingredients = element(in: app, labelContaining: "UI test product \(suffix)")
            XCTAssertTrue(ingredients.waitForExistence(timeout: 15), "The recipe didn't open.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Recipe from the table")
        }

        /// The products table merges a product into another one, from the kept product's context menu.
        @MainActor
        func testProductMergeFromTable() async throws {
            let suffix = UUID().uuidString.prefix(8)
            let keepName = "UI test keep \(suffix)"
            let removeName = "UI test remove \(suffix)"
            let locationID = try await createObject("locations", ["name": "UI test location \(suffix)"])
            let unitID = try await createObject("quantity_units", ["name": "UI test unit \(suffix)"])
            let units: [String: Any] = [
                "location_id": locationID, "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID,
            ]
            let keepID = try await createObject("products", units.merging(["name": keepName]) { $1 })
            let removeID = try await createObject("products", units.merging(["name": removeName]) { $1 })
            _ = try await createObject("product_barcodes", ["product_id": removeID, "barcode": "ui-merge-\(suffix)"])

            let app = launchApp(macLayout: "table")
            openMasterData("Products", in: app)
            let table = showTable(in: app)
            let row = table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", keepName, keepName)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't shown.\n\(app.debugDescription)")
            row.rightClick()
            let merge = app.menuItems["Merge"].firstMatch
            XCTAssertTrue(merge.waitForExistence(timeout: 5), "No \"Merge\" in the context menu.\n\(app.debugDescription)")
            merge.click()

            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "The merge form didn't open.\n\(app.debugDescription)")
            // The product the merge started from is the one to keep.
            let kept = sheet.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", keepName, keepName)).firstMatch
            XCTAssertTrue(kept.waitForExistence(timeout: 5), "The product to keep isn't preset.\n\(sheet.debugDescription)")
            // On the Mac, the product fields are pop-up buttons; the second is the product to remove.
            let removeField = sheet.popUpButtons.element(boundBy: 1)
            XCTAssertTrue(removeField.waitForExistence(timeout: 5), "No product to remove.\n\(sheet.debugDescription)")
            removeField.click()
            let choice = app.menuItems[removeName].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 10), "The product to remove can't be chosen.\n\(app.debugDescription)")
            choice.click()
            attachScreenshot(of: app, named: "Merge products")

            let confirm = sheet.buttons["Merge"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 10), "No merge button.\n\(sheet.debugDescription)")
            confirm.click()
            let alertMerge = app.descendants(matching: .any).matching(
                NSPredicate(format: "elementType == %d AND label == %@", XCUIElement.ElementType.button.rawValue, "Merge")
            )
            .allElementsBoundByIndex.last
            let alertButton = try XCTUnwrap(alertMerge, "The merge isn't confirmed.\n\(app.debugDescription)")
            alertButton.click()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 15), "The merge form didn't close.\n\(app.debugDescription)")

            let products = try JSONSerialization.jsonObject(with: try await callAPI("objects/products", method: "GET")) as? [[String: Any]] ?? []
            let ids = products.compactMap { ($0["id"] as? Int) ?? Int("\($0["id"] ?? "")") }
            XCTAssertTrue(ids.contains(keepID), "The kept product is gone.")
            XCTAssertFalse(ids.contains(removeID), "The removed product still exists.")
            let barcodes = try JSONSerialization.jsonObject(with: try await callAPI("objects/product_barcodes", method: "GET")) as? [[String: Any]] ?? []
            let barcode = barcodes.first { ($0["barcode"] as? String) == "ui-merge-\(suffix)" }
            XCTAssertEqual(barcode.flatMap { ($0["product_id"] as? Int) ?? Int("\($0["product_id"] ?? "")") }, keepID, "The barcode didn't move.")
        }

        @MainActor
        private func checkProductOverview(layout: String) async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product \(suffix)"
            let locationID = try await createObject("locations", ["name": "UI test location \(suffix)"])
            let unitID = try await createObject("quantity_units", ["name": "UI test unit \(suffix)"])
            _ = try await createObject(
                "products",
                ["name": name, "location_id": locationID, "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID]
            )

            let app = launchApp(macLayout: layout)
            openMasterData("Products", in: app)
            let row: XCUIElement
            if layout == "table" {
                let table = showTable(in: app)
                row = table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            } else {
                row = element(in: app, labelContaining: name)
            }
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(layout): the product isn't shown.\n\(app.debugDescription)")
            row.rightClick()
            let overview = app.menuItems["Product overview"].firstMatch
            XCTAssertTrue(overview.waitForExistence(timeout: 5), "\(layout): no \"Product overview\" in the context menu.\n\(app.debugDescription)")
            overview.click()

            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "\(layout): the overview didn't open.\n\(app.debugDescription)")
            let title = sheet.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10), "\(layout): the overview doesn't show the product.\n\(sheet.debugDescription)")
            // The details (stock, statistics) load also for a product that isn't in stock.
            let stockSection = sheet.descendants(matching: .any).matching(NSPredicate(format: "value == %@ OR label == %@", "Stock", "Stock")).firstMatch
            XCTAssertTrue(stockSection.waitForExistence(timeout: 10), "\(layout): the overview has no stock details.\n\(sheet.debugDescription)")
            XCTAssertFalse(sheet.staticTexts["Retrieving Details failed."].exists, "\(layout): the details didn't load.")
            attachScreenshot(of: app, named: "Product overview from the \(layout)")
        }

        @MainActor
        private func checkProductForm(layout: String) async throws {
            let suffix = UUID().uuidString.prefix(8)
            let name = "UI test product \(suffix)"
            let locationID = try await createObject("locations", ["name": "UI test location \(suffix)"])
            let unitID = try await createObject("quantity_units", ["name": "UI test unit \(suffix)"])
            _ = try await createObject(
                "products",
                ["name": name, "location_id": locationID, "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID]
            )

            let app = launchApp(macLayout: layout)
            openMasterData("Products", in: app)
            if layout == "table" {
                let table = showTable(in: app)
                let row = table.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", name, name)).firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the table.\n\(table.debugDescription)")
                row.doubleClick()
            } else {
                let row = element(in: app, labelContaining: name)
                XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't in the list.")
                row.click()
            }

            // Every part is on the form's page, no sub-page to open.
            for field in ["Active", "Default location", "Quantity unit stock", "Minimum stock amount"] {
                let fieldElement = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", field, field))
                    .firstMatch
                XCTAssertTrue(fieldElement.waitForExistence(timeout: 10), "\(layout): no \"\(field)\" on the product form.\n\(app.debugDescription)")
            }
            attachScreenshot(of: app, named: "Product form from the \(layout)")

            // The barcodes open in a sheet, as often as asked.
            for _ in 1...2 {
                let editButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Edit…"))
                XCTAssertTrue(editButtons.firstMatch.waitForExistence(timeout: 10), "\(layout): no \"Edit…\" button.\n\(app.debugDescription)")
                editButtons.firstMatch.click()
                let sheet = app.sheets.firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 10), "\(layout): the barcodes didn't open.")
                attachScreenshot(of: app, named: "Product barcodes from the \(layout)")
                sheet.buttons["Done"].firstMatch.click()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "\(layout): the barcodes didn't close.")
            }

            // The picture is chosen from a file (or a photo) in the row's menu.
            let pictureMenu = app.menuButtons["Edit"].firstMatch
            XCTAssertTrue(pictureMenu.waitForExistence(timeout: 10), "\(layout): no picture menu.\n\(app.debugDescription)")
            pictureMenu.click()
            let selectFile = app.menuItems["Select file"].firstMatch
            XCTAssertTrue(selectFile.waitForExistence(timeout: 5), "\(layout): the picture menu has no \"Select file\".")
            XCTAssertTrue(app.menuItems["Select product picture from gallery"].exists, "\(layout): the picture menu has no gallery entry.")
            attachScreenshot(of: app, named: "Product picture menu from the \(layout)")
            selectFile.click()
            let openPanel = app.sheets.firstMatch
            XCTAssertTrue(openPanel.waitForExistence(timeout: 10), "\(layout): the file chooser didn't open.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Product picture file chooser from the \(layout)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(openPanel.waitForNonExistence(timeout: 5), "\(layout): the file chooser didn't close.")
        }

        // MARK: - Helpers

        @MainActor
        private func openSidebarEntry(_ title: String, in app: XCUIApplication) {
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"\(title)\" entry in the sidebar.")
            entry.click()
        }

        /// The shown overview's table (an outline when it has sections).
        @MainActor
        private func showTable(in app: XCUIApplication) -> XCUIElement {
            let tableLayout = layoutButton(in: app, labeled: "Table (experimental)")
            XCTAssertTrue(tableLayout.waitForExistence(timeout: 10), "No layout switch.\n\(app.debugDescription)")
            // The table is the Mac's default, pinned by `launchApp`; a click would save the layout for the installed app.
            XCTAssertTrue(tableLayout.isSelected || (tableLayout.value as? Int) == 1, "The table isn't the selected layout.")
            let table = app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "(elementType == %d OR elementType == %d) AND label != %@",
                    XCUIElement.ElementType.table.rawValue,
                    XCUIElement.ElementType.outline.rawValue,
                    "Sidebar"
                )
            ).firstMatch
            XCTAssertTrue(table.waitForExistence(timeout: 10), "No table.\n\(app.debugDescription)")
            return table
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
