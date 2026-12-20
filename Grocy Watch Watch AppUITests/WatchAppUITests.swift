//
//  WatchAppUITests.swift
//  Grocy Watch Watch AppUITests
//
//  Created by Georg Meißner on 20.12.26.
//

import XCTest

/// The Watch app's screens, started from a fixed snapshot (see `WatchUITestConfiguration` in the app, DEBUG only).
///
/// The app never talks to the iPhone in these tests, so every check-off stays pending ("Waiting for iPhone").
final class WatchAppUITests: XCTestCase {
    private static let timeout: TimeInterval = 10
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Fixtures

    /// Seconds since the reference date, as `JSONEncoder` encodes a `Date` by default.
    private func encodedDate(daysFromToday days: Int) -> Double {
        let today = Calendar.current.startOfDay(for: Date())
        let date = Calendar.current.date(byAdding: .day, value: days, to: today) ?? today
        return date.timeIntervalSinceReferenceDate
    }

    private func dueSummary(_ items: [(id: Int, name: String, dueInDays: Int?)]) -> [String: Any] {
        [
            "items": items.map { item -> [String: Any] in
                var encoded: [String: Any] = ["id": item.id, "name": item.name, "assignedToMe": true]
                if let days = item.dueInDays {
                    encoded["dueDate"] = encodedDate(daysFromToday: days)
                }
                return encoded
            },
            "dueSoonDays": 5,
            "updated": encodedDate(daysFromToday: 0),
        ]
    }

    /// A `WatchSnapshot` as JSON.
    private func snapshotJSON(
        isLoggedIn: Bool = true,
        lists: [(id: Int, name: String, items: [(id: Int, name: String, amount: String)])] = [],
        tasks: [(id: Int, name: String, dueInDays: Int?)] = [],
        chores: [(id: Int, name: String, dueInDays: Int?)] = []
    ) throws -> String {
        let snapshot: [String: Any] = [
            "isLoggedIn": isLoggedIn,
            "localizationKey": "en",
            "shoppingList": [
                "lists": lists.map { list in
                    [
                        "id": list.id,
                        "name": list.name,
                        "items": list.items.map { ["id": $0.id, "name": $0.name, "amount": $0.amount] },
                    ] as [String: Any]
                },
                "updated": encodedDate(daysFromToday: 0),
            ],
            "tasks": dueSummary(tasks),
            "chores": dueSummary(chores),
            "handledActionIDs": [String](),
            "updated": Date().timeIntervalSinceReferenceDate,
        ]
        let data = try JSONSerialization.data(withJSONObject: snapshot)
        return try XCTUnwrap(String(data: data, encoding: .utf8))
    }

    /// Starts the app with a snapshot, or with none for an empty string.
    private func launch(snapshot: String) {
        app = XCUIApplication()
        app.launchEnvironment["GROCY_WATCH_UITEST_SNAPSHOT"] = snapshot
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    private func button(containing text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func staticText(_ text: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Scrolls down to the footer, which a list only creates once it's on screen, and checks that check-offs wait for the iPhone.
    private func assertWaitingForIPhone() {
        let footer = staticText("Waiting for iPhone")
        for _ in 0..<4 where !footer.exists {
            app.swipeUp()
        }
        XCTAssertTrue(footer.waitForExistence(timeout: Self.timeout), "The footer doesn't say the check-off waits for the iPhone")
    }

    /// Taps an item and checks that it shows as done and can't be tapped again.
    private func checkOff(_ name: String) {
        let item = button(containing: name)
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "\(name) isn't shown")
        XCTAssertTrue(item.isEnabled)
        item.tap()
        let done = NSPredicate(format: "value == %@ AND isEnabled == false", "Done")
        expectation(for: done, evaluatedWith: item)
        waitForExpectations(timeout: Self.timeout)
    }

    // MARK: - Start

    @MainActor
    func testWithoutDataAsksToOpenTheIPhoneApp() {
        launch(snapshot: "")

        XCTAssertTrue(staticText("No data yet").waitForExistence(timeout: Self.timeout))
        attachScreenshot("No data yet")
    }

    @MainActor
    func testSignedOutAsksToSignIn() throws {
        launch(snapshot: try snapshotJSON(isLoggedIn: false))

        XCTAssertTrue(staticText("Not signed in").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(button(containing: "Shopping list").exists)
    }

    @MainActor
    func testHomeListsTheThreePlaces() throws {
        launch(snapshot: try snapshotJSON(lists: [(1, "Groceries", [(7, "Milk", "2 Packs")])]))

        XCTAssertTrue(button(containing: "Shopping list").waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(button(containing: "Tasks").exists)
        XCTAssertTrue(button(containing: "Chores").exists)
        attachScreenshot("Home")
    }

    // MARK: - Shopping list

    @MainActor
    func testShoppingListGroupsItemsByListAndChecksThemOff() throws {
        launch(
            snapshot: try snapshotJSON(lists: [
                (1, "Groceries", [(7, "Milk", "2 Packs"), (8, "Bread", "")]),
                (2, "Pharmacy", [(9, "Plasters", "1 Box")]),
                (3, "Empty list", []),
            ])
        )
        button(containing: "Shopping list").tap()

        XCTAssertTrue(staticText("Groceries").waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(staticText("Pharmacy").exists)
        XCTAssertFalse(staticText("Empty list").exists, "A list without items isn't shown")
        XCTAssertTrue(staticText("2 Packs").exists)
        attachScreenshot("Shopping list")

        checkOff("Milk")
        XCTAssertTrue(button(containing: "Bread").isEnabled, "Only the tapped item is checked off")
        assertWaitingForIPhone()
        attachScreenshot("Shopping list, Milk checked off")
    }

    @MainActor
    func testOneShoppingListHasNoSections() throws {
        launch(snapshot: try snapshotJSON(lists: [(1, "Groceries", [(7, "Milk", "2 Packs")])]))
        button(containing: "Shopping list").tap()

        XCTAssertTrue(button(containing: "Milk").waitForExistence(timeout: Self.timeout))
        XCTAssertFalse(staticText("Groceries").exists)
    }

    @MainActor
    func testEmptyShoppingList() throws {
        launch(snapshot: try snapshotJSON(lists: [(1, "Groceries", [])]))
        button(containing: "Shopping list").tap()

        XCTAssertTrue(staticText("Nothing to buy").waitForExistence(timeout: Self.timeout))
    }

    // MARK: - Tasks and chores

    @MainActor
    func testTasksShowOverdueAndAreMarkedDone() throws {
        launch(snapshot: try snapshotJSON(tasks: [(3, "Clean fridge", -2), (4, "Call plumber", 3), (5, "Sort receipts", nil)]))
        button(containing: "Tasks").tap()

        let overdue = button(containing: "Clean fridge")
        XCTAssertTrue(overdue.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(overdue.value as? String, "Overdue")
        XCTAssertTrue(button(containing: "Call plumber").exists)
        XCTAssertTrue(button(containing: "Sort receipts").exists)
        attachScreenshot("Tasks")

        checkOff("Call plumber")
        assertWaitingForIPhone()
    }

    @MainActor
    func testChoresAreTracked() throws {
        launch(snapshot: try snapshotJSON(chores: [(10, "Water plants", 0), (11, "Descale kettle", 14)]))
        button(containing: "Chores").tap()

        XCTAssertTrue(button(containing: "Water plants").waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(button(containing: "Descale kettle").exists)
        attachScreenshot("Chores")

        checkOff("Water plants")
    }

    @MainActor
    func testEmptyTasksAndChores() throws {
        launch(snapshot: try snapshotJSON())
        button(containing: "Tasks").tap()
        XCTAssertTrue(staticText("No open tasks").waitForExistence(timeout: Self.timeout))

        launch(snapshot: try snapshotJSON())
        button(containing: "Chores").tap()
        XCTAssertTrue(staticText("No chores").waitForExistence(timeout: Self.timeout))
    }
}
