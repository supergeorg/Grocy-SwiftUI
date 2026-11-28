//
//  JournalWindowUITests.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 28.11.26.
//

import XCTest

/// On the Mac, the journals open in windows of their own instead of sheets (`AppWindow.journal`),
/// against a local Grocy test server (see `GrocyUITestCase`).
final class JournalWindowUITests: GrocyUITestCase {
    #if os(macOS)
        @MainActor
        func testStockJournalOpensInWindow() throws {
            try checkJournalOpensInWindow(overview: "Stock overview", button: "Stock journal")
        }

        @MainActor
        func testChoresJournalOpensInWindow() throws {
            try checkJournalOpensInWindow(overview: "Chores overview", button: "Chores journal")
        }

        @MainActor
        func testBatteriesJournalOpensInWindow() throws {
            try checkJournalOpensInWindow(overview: "Batteries overview", button: "Batteries journal")
        }

        @MainActor
        private func checkJournalOpensInWindow(overview: String, button: String) throws {
            let app = launchApp()
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", overview, "\(overview), ")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"\(overview)\" entry in the sidebar.")
            entry.click()

            let journalButton = app.toolbars.buttons[button].firstMatch
            XCTAssertTrue(journalButton.waitForExistence(timeout: 10), "No \"\(button)\" button.\n\(app.debugDescription)")
            let windowsBefore = app.windows.count
            journalButton.click()

            let journalWindow = app.windows[button].firstMatch
            XCTAssertTrue(journalWindow.waitForExistence(timeout: 10), "No \"\(button)\" window.\n\(app.debugDescription)")
            XCTAssertEqual(app.windows.count, windowsBefore + 1, "The journal didn't open in a window of its own.")
            XCTAssertEqual(app.sheets.count, 0, "The journal opened in a sheet.")
            let screenshot = XCTAttachment(screenshot: journalWindow.screenshot())
            screenshot.name = "\(button) window"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    #endif
}
