//
//  StockUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 13.11.26.
//

import XCTest

/// UI tests for the stock overview and the shared amount controls, against a local Grocy test server (see `GrocyUITestCase`).
///
/// - The stock status (due soon, overdue, expired, below min. stock) must be spelled out, not only shown by the row color.
/// - Amount fields and steppers must be named, so VoiceOver says which amount they change.
final class StockUITests: GrocyUITestCase {
    private var productName: String { "UITest product \(runID)" }

    /// Creates a location, a quantity unit and an active product, and returns the product's ID.
    private func createProduct() async throws -> Int {
        let locationID = try await createObject("locations", ["name": "UITest location \(runID)", "active": 1])
        let unitID = try await createObject("quantity_units", ["name": "UITest unit \(runID)", "active": 1])
        return try await createObject(
            "products",
            [
                "name": productName, "active": 1, "location_id": locationID,
                "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID,
            ]
        )
    }

    @MainActor
    func testStockRowSpellsOutDueSoonStatus() async throws {
        let productID = try await createProduct()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        try await callAPI("stock/products/\(productID)/add", ["amount": 1, "best_before_date": formatter.string(from: tomorrow)])

        let app = launchApp()
        openStockOverview(in: app)
        search(for: productName, in: app)

        let row = element(in: app, labelContaining: productName)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't listed in the stock overview.")
        XCTAssertTrue(element(in: app, labelContaining: "Due soon").waitForExistence(timeout: 5), "The due soon status isn't spelled out in the row.")
        attachScreenshot(of: app, named: "Stock overview – due soon")
    }

    @MainActor
    func testAmountFieldAndStepperAreLabeled() async throws {
        try await createProduct()

        let app = launchApp()
        openMasterData("Products", in: app)
        search(for: productName, in: app)
        let row = element(in: app, labelContaining: productName)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The product isn't listed.")
        press(row)
        let amountSection = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Amount")).firstMatch
        XCTAssertTrue(amountSection.waitForExistence(timeout: 10), "No amount section in the product form.")
        press(amountSection)

        let title = "Minimum stock amount"
        XCTAssertTrue(app.textFields[title].firstMatch.waitForExistence(timeout: 10), "The amount field isn't labeled \"\(title)\".")
        let stepper = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND elementType == %d", title, XCUIElement.ElementType.stepper.rawValue)
        ).firstMatch
        XCTAssertTrue(stepper.exists, "The stepper isn't labeled \"\(title)\".\n\(app.debugDescription)")
        attachScreenshot(of: app, named: "Product form – amounts")
    }

    #if os(iOS)
        /// The statuses come from another endpoint than the stock, so both have to be loaded again after a booking.
        @MainActor
        func testConsumingUpdatesTheStatus() async throws {
            let productID = try await createProduct()
            try await addStock(of: productID, dueInDays: 1)
            try await addStock(of: productID, dueInDays: 300)

            let app = launchApp()
            openStockOverview(in: app)
            let row = cell(in: app, containing: productName)
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't listed in the stock overview.")
            let status = row.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Due soon")).firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 10), "The product isn't due soon.\n\(row.debugDescription)")

            // The quick action consumes the entry that is due first.
            row.swipeRight(velocity: .slow)
            // A long enough swipe already runs it.
            let consume = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "fork.knife", "1")).firstMatch
            if consume.waitForExistence(timeout: 3) { consume.tap() }
            XCTAssertTrue(status.waitForNonExistence(timeout: 10), "The product is still due soon after consuming.")
            attachScreenshot(of: app, named: "Stock overview – consumed")
        }

        /// The stock entries in groups by location, and filtered by one of them.
        @MainActor
        func testStockEntriesGroupsAndFilter() async throws {
            let productID = try await createProduct()
            let otherLocation = "Another location \(runID)"
            let otherLocationID = try await createObject("locations", ["name": otherLocation, "active": 1])
            try await callAPI("stock/products/\(productID)/add", ["amount": 1, "best_before_date": day(1), "note": "First entry"])
            try await callAPI(
                "stock/products/\(productID)/add",
                ["amount": 1, "best_before_date": day(300), "location_id": otherLocationID, "note": "Second entry"]
            )
            addTeardownBlock {
                try await self.callAPI("stock/products/\(productID)/consume", ["amount": 2])
            }

            let app = launchApp(stockEntriesGrouping: "location")
            openStockOverview(in: app)
            let row = cell(in: app, containing: productName)
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't listed in the stock overview.")
            row.press(forDuration: 1.2)
            let entriesItem = app.buttons["Stock entries"].firstMatch
            XCTAssertTrue(entriesItem.waitForExistence(timeout: 5), "No stock entries in the menu.\n\(app.debugDescription)")
            entriesItem.tap()

            let entriesBar = app.navigationBars["Stock entries"]
            XCTAssertTrue(entriesBar.waitForExistence(timeout: 10), "The stock entries didn't open.\n\(app.debugDescription)")
            let first = cell(in: app, containing: "First entry")
            let second = cell(in: app, containing: "Second entry")
            XCTAssertTrue(first.waitForExistence(timeout: 10), "The first entry isn't listed.\n\(app.debugDescription)")
            XCTAssertTrue(second.exists, "The second entry isn't listed.")
            XCTAssertLessThan(second.frame.minY, first.frame.minY, "The groups aren't in the order of the locations.")
            attachScreenshot(of: app, named: "Stock entries – grouped by location")
            app.buttons["Sort"].firstMatch.tap()
            func menuItem(_ title: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            }
            XCTAssertTrue(menuItem("Sort category").waitForExistence(timeout: 5), "The sort menu can't sort.\n\(app.debugDescription)")
            XCTAssertTrue(menuItem("Sort order").exists, "The sort menu has no order.")
            attachScreenshot(of: app, named: "Stock entries – sort menu")
            menuItem("Group by").tap()
            XCTAssertTrue(app.buttons["Purchased date"].firstMatch.waitForExistence(timeout: 5), "No menu to group by.\n\(app.debugDescription)")
            attachScreenshot(of: app, named: "Stock entries – group menu")
            app.buttons["Location"].firstMatch.tap()

            app.buttons["Filter"].firstMatch.tap()
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)", "Location", "All", "All"))
                .firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5), "No location filter.\n\(app.debugDescription)")
            picker.tap()
            let option = app.buttons[otherLocation].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "The location can't be picked.\n\(app.debugDescription)")
            option.tap()
            attachScreenshot(of: app, named: "Stock entries – filter")
            XCTAssertTrue(first.waitForNonExistence(timeout: 5), "The entry in the other location is still listed.")
        }

        /// The stock entries in the order of the sort menu's setting, not by due date.
        @MainActor
        func testStockEntriesSort() async throws {
            let productID = try await createProduct()
            try await callAPI("stock/products/\(productID)/add", ["amount": 1, "best_before_date": day(1), "note": "First entry"])
            try await callAPI("stock/products/\(productID)/add", ["amount": 3, "best_before_date": day(300), "note": "Second entry"])
            addTeardownBlock {
                try await self.callAPI("stock/products/\(productID)/consume", ["amount": 4])
            }

            let app = launchApp(stockEntriesSort: ("amount", "reverse"))
            openStockOverview(in: app)
            let row = cell(in: app, containing: productName)
            XCTAssertTrue(row.waitForExistence(timeout: 15), "The product isn't listed in the stock overview.")
            row.press(forDuration: 1.2)
            let entriesItem = app.buttons["Stock entries"].firstMatch
            XCTAssertTrue(entriesItem.waitForExistence(timeout: 5), "No stock entries in the menu.\n\(app.debugDescription)")
            entriesItem.tap()

            let first = cell(in: app, containing: "First entry")
            let second = cell(in: app, containing: "Second entry")
            XCTAssertTrue(first.waitForExistence(timeout: 10), "The first entry isn't listed.\n\(app.debugDescription)")
            XCTAssertTrue(second.exists, "The second entry isn't listed.")
            XCTAssertLessThan(second.frame.minY, first.frame.minY, "Not sorted by amount, descending.")
            attachScreenshot(of: app, named: "Stock entries – sorted by amount")
        }

        /// Every row of the calendar's "Next up" has its own quick actions and page, whatever its kind.
        @MainActor
        func testNextUpRows() async throws {
            let productID = try await createProduct()
            try await addStock(of: productID, dueInDays: 1)
            let taskName = "UITest task \(runID)"
            try await createObject("tasks", ["name": taskName, "due_date": day(1)])

            let app = launchApp()
            app.tabBars.buttons["Calendar"].firstMatch.tap()
            let product = cell(in: app, containing: productName)
            XCTAssertTrue(product.waitForExistence(timeout: 15), "The product isn't next up.")
            let task = cell(in: app, containing: taskName)
            XCTAssertTrue(task.waitForExistence(timeout: 10), "The task isn't next up.")
            attachScreenshot(of: app, named: "Calendar – next up")

            product.swipeLeft(velocity: .slow)
            XCTAssertTrue(app.buttons["All"].firstMatch.waitForExistence(timeout: 5), "No action to consume all.")
            attachScreenshot(of: app, named: "Calendar – product actions")
            product.swipeRight(velocity: .slow)

            task.swipeRight(velocity: .fast)
            let done = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "complete")).firstMatch
            if done.waitForExistence(timeout: 3) { done.tap() }
            XCTAssertTrue(task.waitForNonExistence(timeout: 10), "The task is still next up after it was done.")

            cell(in: app, containing: productName).tap()
            let entriesBar = app.navigationBars["Stock entries"]
            XCTAssertTrue(entriesBar.waitForExistence(timeout: 10), "The stock entries didn't open.\n\(app.debugDescription)")
            XCTAssertTrue(
                entriesBar.staticTexts[productName].waitForExistence(timeout: 5),
                "The subtitle isn't the product.\n\(entriesBar.debugDescription)"
            )
            attachScreenshot(of: app, named: "Calendar – stock entries")

            // Last, as the menu stays open.
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(product.waitForExistence(timeout: 10), "The calendar didn't come back.")
            product.press(forDuration: 1.2)
            XCTAssertTrue(app.buttons["Stock journal summary"].firstMatch.waitForExistence(timeout: 5), "No context menu.")
            attachScreenshot(of: app, named: "Calendar – product menu")
        }
    #endif

    // MARK: - Helpers

    private func day(_ daysFromToday: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Calendar.current.date(byAdding: .day, value: daysFromToday, to: Date()) ?? Date())
    }

    private func addStock(of productID: Int, dueInDays days: Int) async throws {
        try await callAPI("stock/products/\(productID)/add", ["amount": 1, "best_before_date": day(days)])
    }

    @MainActor
    private func cell(in app: XCUIApplication, containing text: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func openStockOverview(in app: XCUIApplication) {
        #if os(macOS)
            let entry = app.outlines["Sidebar"].buttons["Stock overview"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"Stock overview\" entry in the sidebar.")
            entry.click()
        #else
            let tab = app.tabBars.buttons["Stock overview"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 10), "No \"Stock overview\" tab.")
            tab.tap()
        #endif
    }
}
