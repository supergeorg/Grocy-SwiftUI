//
//  ListRefreshUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 24.12.26.
//

import XCTest

/// Checks that the lists show their entries on the first visit, as soon as they're loaded, and an entry added on the
/// server after pulling to refresh, against a local Grocy test server (see `GrocyUITestCase`).
///
/// The app starts with empty stores, so each list opens empty and has to notice the sync. The tests do nothing else on
/// the screen before they look for the entry: any tap or typing would redraw the list and hide that it didn't.
/// Run them on an otherwise empty server, as lists load the rows below the screen lazily.
final class ListRefreshUITests: GrocyUITestCase {
    private var firstName: String { "0 first \(runID)" }
    private var secondName: String { "0 second \(runID)" }

    #if os(iOS)
        @MainActor
        func testLocations() async throws {
            try await checkList("Locations") { try await self.createObject("locations", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testStores() async throws {
            try await checkList("Stores") { try await self.createObject("shopping_locations", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testQuantityUnits() async throws {
            try await checkList("Quantity units") { try await self.createObject("quantity_units", ["name": $0, "name_plural": $0, "active": 1]) }
        }

        @MainActor
        func testProductGroups() async throws {
            try await checkList("Product groups") { try await self.createObject("product_groups", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testProducts() async throws {
            try await checkList("Products") { try await self.createProduct($0) }
        }

        @MainActor
        func testTaskCategories() async throws {
            try await checkList("Task categories") { try await self.createObject("task_categories", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testMasterDataChores() async throws {
            try await checkList("Chores") { try await self.createChore($0) }
        }

        @MainActor
        func testMasterDataBatteries() async throws {
            try await checkList("Batteries") { try await self.createObject("batteries", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testChoresOverview() async throws {
            try await checkList("Chores overview") { try await self.createChore($0) }
        }

        @MainActor
        func testTasks() async throws {
            try await checkList("Tasks") { try await self.createObject("tasks", ["name": $0]) }
        }

        @MainActor
        func testBatteriesOverview() async throws {
            try await checkList("Batteries overview") { try await self.createObject("batteries", ["name": $0, "active": 1]) }
        }

        @MainActor
        func testEquipment() async throws {
            try await checkList("Equipment") { try await self.createObject("equipment", ["name": $0]) }
        }

        @MainActor
        func testChoresJournal() async throws {
            try await checkList("Chores overview", journal: "Chores journal") {
                let id = try await self.createChore($0)
                try await self.callAPI("chores/\(id)/execute", [:])
            }
        }

        @MainActor
        func testBatteriesJournal() async throws {
            try await checkList("Batteries overview", journal: "Batteries journal") {
                let id = try await self.createObject("batteries", ["name": $0, "active": 1])
                try await self.callAPI("batteries/\(id)/charge", [:])
            }
        }

        // MARK: - Checks

        /// - Parameter create: Creates an entry with the name on the server.
        @MainActor
        private func checkList(
            _ title: String,
            journal: String? = nil,
            create: (String) async throws -> Void,
            file: StaticString = #filePath,
            line: UInt = #line
        ) async throws {
            try await create(firstName)
            let app = launchApp()
            openMasterData(title, in: app)
            if let journal {
                let button = app.navigationBars.buttons[journal].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 10), "No \"\(journal)\" button.", file: file, line: line)
                button.tap()
            }
            // Both checks run even if the first one fails.
            continueAfterFailure = true
            let isShown = element(in: app, labelContaining: firstName).waitForExistence(timeout: 10)
            attachScreenshot(of: app, named: "\(journal ?? title) – first visit")
            XCTAssertTrue(isShown, "\(journal ?? title) doesn't show the loaded entry on the first visit.", file: file, line: line)

            try await create(secondName)
            // A long, slow drag: a plain swipe is too short to refresh. It starts below the filter capsules, which would take the touch.
            let list = app.collectionViews.firstMatch
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(
                    forDuration: 0.1,
                    thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)),
                    withVelocity: 600,
                    thenHoldForDuration: 0.3
                )
            let isRefreshed = element(in: app, labelContaining: secondName).waitForExistence(timeout: 10)
            attachScreenshot(of: app, named: "\(journal ?? title) – refreshed")
            XCTAssertTrue(isRefreshed, "\(journal ?? title) doesn't show the added entry after a refresh.", file: file, line: line)
        }

        // MARK: - Fixtures

        @discardableResult
        private func createChore(_ name: String) async throws -> Int {
            try await createObject("chores", ["name": name, "period_type": "manually", "active": 1])
        }

        private func createProduct(_ name: String) async throws {
            let locationID = try await createObject("locations", ["name": "Location of \(name)", "active": 1])
            let unitID = try await createObject("quantity_units", ["name": "Unit of \(name)", "active": 1])
            try await createObject(
                "products",
                [
                    "name": name, "active": 1, "location_id": locationID,
                    "qu_id_purchase": unitID, "qu_id_stock": unitID, "qu_id_consume": unitID, "qu_id_price": unitID,
                ]
            )
        }
    #endif
}
