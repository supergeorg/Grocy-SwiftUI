//
//  GrocyUITestCase.swift
//  Grocy MobileUITests
//
//  Created by Georg Meißner on 13.11.26.
//

import XCTest

/// Base class for UI tests against a local Grocy test server (see `TestServer/README.md`).
///
/// The app is started with in-memory stores and logged in directly (`UITestConfiguration`),
/// so the tests never change the data or login of the app installed on this device.
/// Fixtures created with `createObject` are deleted again after each test.
/// Without `GROCY_TEST_SERVER_URL`, the tests are skipped.
class GrocyUITestCase: XCTestCase {
    private(set) var serverURL: String = ""
    private(set) var apiKey: String = ""
    private var createdObjects: [(entity: String, id: Int)] = []

    /// Unique per test, so fixture names never clash with other tests or leftovers on the server.
    let runID = String(UUID().uuidString.prefix(6))

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["GROCY_TEST_SERVER_URL"], !url.isEmpty else {
            throw XCTSkip("Set GROCY_TEST_SERVER_URL to run the UI tests against a Grocy server (see TestServer/README.md).")
        }
        serverURL = url
        apiKey = environment["GROCY_TEST_API_KEY"].flatMap { $0.isEmpty ? nil : $0 } ?? "grocy-mobile-integration-tests"
    }

    override func tearDown() async throws {
        // Newest first, so objects are deleted before the objects they depend on.
        for object in createdObjects.reversed() {
            _ = try? await URLSession.shared.data(for: request("objects/\(object.entity)/\(object.id)", method: "DELETE"))
        }
        createdObjects.removeAll()
        try await super.tearDown()
    }

    // MARK: - App

    /// The settings of the Mac overviews' list or table switch (`TableLayout`).
    static let macLayoutKeys = [
        "StockView", "StockEntriesView", "ShoppingListView", "ChoresView", "TasksView", "BatteriesView", "MDProductsView", "MDLocationsView",
        "MDQuantityUnitsView", "MDProductGroupsView", "MDStoresView", "MDTaskCategoriesView", "MDChoresView", "MDBatteriesView",
        "MDUserFieldsView", "MDUserEntitiesView", "UserObjectsView", "EquipmentView",
    ].map { "\($0).macLayout" }

    /// `macLayout` pins how the Mac overviews show their items, "list" or "table" (the app's default). As a launch
    /// argument it isn't saved, so a test never changes the layout the installed app shows.
    @MainActor
    func launchApp(
        loggedIn: Bool = true,
        phoneNavigationStyle: String = "smart",
        phoneTabs: String? = nil,
        macLayout: String = "list",
        stockEntriesGrouping: String = "none",
        stockEntriesSort: (category: String, order: String) = ("dueDate", "forward")
    ) -> XCUIApplication {
        let app = XCUIApplication()
        // Launch arguments go to UserDefaults' argument domain, which isn't persisted.
        app.launchArguments += [
            "-onboardingNeeded", "NO",
            "-isLoggedIn", loggedIn ? "YES" : "NO",
            "-isDemoModus", "NO",
            "-localizationKey", "en",
            "-AppleLanguages", "(en)",
            // Pin the iPhone layout, whatever the simulator has stored.
            "-phoneNavigationStyle", phoneNavigationStyle,
            // Always start on the first tab, whatever an earlier run left selected.
            "-phoneTabSelection", "stock",
            // Not saved either, so a test can't switch it in the app's menu.
            "-StockEntriesView.grouping", stockEntriesGrouping,
            "-StockEntriesView.sortCategory", stockEntriesSort.category,
            "-StockEntriesView.sortOrder", stockEntriesSort.order,
            // Don't restore saved window state: on macOS it can leave the app without any window.
            "-ApplePersistenceIgnoreState", "YES",
        ]
        if let phoneTabs {
            app.launchArguments += ["-phoneTabs", phoneTabs]
        }
        for key in Self.macLayoutKeys {
            app.launchArguments += ["-\(key)", macLayout]
        }
        #if os(macOS)
            // The recipes switch between a list, a gallery and the table.
            app.launchArguments += ["-RecipesView.layout", macLayout]
        #endif
        app.launchEnvironment["GROCY_UITEST_SERVER_URL"] = serverURL
        app.launchEnvironment["GROCY_UITEST_API_KEY"] = apiKey
        app.launch()
        return app
    }

    /// Opens a master data list, e.g. "Locations", from the sidebar (macOS) or the "More" tab (iPhone).
    @MainActor
    func openMasterData(_ title: String, in app: XCUIApplication) {
        // The row label may also contain the number of entries, e.g. "Locations, 3".
        let entryPredicate = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")
        #if os(macOS)
            let sidebar = app.outlines["Sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "No sidebar.")
            let entry = sidebar.buttons.matching(entryPredicate).firstMatch
            if !entry.exists {
                // The master data section starts collapsed, below the visible part of a small window.
                // Its disclosure chevron only appears while the pointer is over the header.
                sidebar.scroll(byDeltaX: 0, deltaY: -1000)
                let masterData = sidebar.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Master data")).firstMatch
                XCTAssertTrue(masterData.waitForExistence(timeout: 10), "No \"Master data\" section in the sidebar.\n\(sidebar.debugDescription)")
                masterData.hover()
                let headerRow = sidebar.outlineRows.containing(NSPredicate(format: "label == %@", "Master data")).firstMatch
                let chevron = headerRow.descendants(matching: .any).matching(
                    NSPredicate(
                        format: "elementType == %d OR elementType == %d",
                        XCUIElement.ElementType.disclosureTriangle.rawValue,
                        XCUIElement.ElementType.button.rawValue
                    )
                ).firstMatch
                if chevron.waitForExistence(timeout: 3) {
                    chevron.click()
                } else {
                    masterData.click()
                }
                // The expanded entries can reach below the window's bottom edge, where clicks miss
                // even though the element counts as hittable.
                XCTAssertTrue(entry.waitForExistence(timeout: 5), "No \"\(title)\" entry in the sidebar.\n\(sidebar.debugDescription)")
                sidebar.scroll(byDeltaX: 0, deltaY: -1000)
            }
            XCTAssertTrue(entry.waitForExistence(timeout: 5), "No \"\(title)\" entry in the sidebar.\n\(sidebar.debugDescription)")
            entry.click()
        #else
            // On iPhone, the master data lists are on the page behind the settings button in the navigation bar.
            let account = app.navigationBars.buttons["Settings"].firstMatch
            XCTAssertTrue(account.waitForExistence(timeout: 10), "No settings button.")
            account.tap()
            let entry = app.buttons.matching(entryPredicate).firstMatch
            // The last entries can be below the visible part of the page.
            for _ in 0..<3 where !(entry.waitForExistence(timeout: 3) && entry.isHittable) {
                app.collectionViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "No \"\(title)\" entry.")
            entry.tap()
        #endif
    }

    /// Types into the screen's search field, so an entry is found however many other entries the server holds
    /// (lists load lazily, so entries far down aren't in the accessibility hierarchy).
    @MainActor
    func search(for text: String, in app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        #if os(iOS)
            // The search field sits in a drawer above the list until it's pulled down.
            // The list may still be loading, so a single swipe doesn't always reveal it.
            for _ in 0..<3 where !field.waitForExistence(timeout: 3) {
                let list = app.collectionViews.firstMatch
                if list.waitForExistence(timeout: 5) {
                    list.swipeDown()
                }
            }
        #endif
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No search field.")
        press(field)
        field.typeText(text)
    }

    /// Clicks on macOS, taps elsewhere.
    @MainActor
    func press(_ element: XCUIElement) {
        #if os(macOS)
            element.click()
        #else
            element.tap()
        #endif
    }

    func element(in app: XCUIApplication, labelContaining text: String) -> XCUIElement {
        // macOS exposes static text as the value, iOS as the label.
        // Input fields are skipped: after a search, the search field's value contains the text, too.
        app.descendants(matching: .any).matching(
            NSPredicate(
                format: "(label CONTAINS %@ OR value CONTAINS %@) AND elementType != %d AND elementType != %d",
                text,
                text,
                XCUIElement.ElementType.searchField.rawValue,
                XCUIElement.ElementType.textField.rawValue
            )
        ).firstMatch
    }

    func toggle(in app: XCUIApplication, labeled title: String) -> XCUIElement {
        #if os(macOS)
            // Depending on the style, SwiftUI toggles are switches or checkboxes on macOS.
            let predicate = NSPredicate(
                format: "label == %@ AND (elementType == %d OR elementType == %d)",
                title,
                XCUIElement.ElementType.switch.rawValue,
                XCUIElement.ElementType.checkBox.rawValue
            )
            return app.descendants(matching: .any).matching(predicate).firstMatch
        #else
            return app.switches[title].firstMatch
        #endif
    }

    /// iOS reports a switch's value as the string "1", macOS as a number.
    func isOn(_ toggle: XCUIElement) -> Bool {
        if let number = toggle.value as? NSNumber {
            return number.boolValue
        }
        return (toggle.value as? String) == "1"
    }

    @MainActor
    func attachScreenshot(of app: XCUIApplication, named name: String) {
        #if os(macOS)
            let screenshot = app.windows.firstMatch.screenshot()
        #else
            let screenshot = XCUIScreen.main.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Server fixtures

    /// Creates an object through `POST /objects/{entity}` and deletes it again after the test.
    @discardableResult
    func createObject(_ entity: String, _ body: [String: Any]) async throws -> Int {
        let (data, response) = try await URLSession.shared.data(for: request("objects/\(entity)", method: "POST", body: body))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        XCTAssertEqual(status, 200, "Creating the \(entity) fixture failed: \(String(decoding: data, as: UTF8.self))")
        let id = try JSONDecoder().decode(CreatedObject.self, from: data).createdObjectID
        createdObjects.append((entity, id))
        return id
    }

    /// Calls any API endpoint, e.g. a POST to `stock/products/{id}/add` or a PUT to `user/settings/{key}`.
    /// Not cleaned up automatically.
    @discardableResult
    func callAPI(_ path: String, _ body: [String: Any]? = nil, method: String = "POST") async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request(path, method: method, body: body))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        XCTAssertTrue((200..<300).contains(status), "\(method) \(path) failed: \(String(decoding: data, as: UTF8.self))")
        return data
    }

    /// Uploads a file through `PUT /files/{group}/{fileName}`, e.g. a product picture (group `productpictures`), and
    /// deletes it again after the test.
    func uploadFile(_ data: Data, group: String, fileName: String) async throws {
        let encodedName = Data(fileName.utf8).base64EncodedString()
        var urlRequest = try request("files/\(group)/\(encodedName)", method: "PUT")
        urlRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = data
        let (responseData, response) = try await URLSession.shared.data(for: urlRequest)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        XCTAssertTrue((200..<300).contains(status), "Uploading \(fileName) failed: \(String(decoding: responseData, as: UTF8.self))")
        let deleteRequest = try request("files/\(group)/\(encodedName)", method: "DELETE")
        addTeardownBlock {
            _ = try? await URLSession.shared.data(for: deleteRequest)
        }
    }

    private struct CreatedObject: Decodable {
        let createdObjectID: Int

        enum CodingKeys: String, CodingKey {
            case createdObjectID = "created_object_id"
        }

        // Grocy returns the ID as a number or as a string, depending on the version.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let id = try? container.decode(Int.self, forKey: .createdObjectID) {
                createdObjectID = id
            } else {
                let string = try container.decode(String.self, forKey: .createdObjectID)
                guard let id = Int(string) else {
                    throw DecodingError.dataCorruptedError(forKey: .createdObjectID, in: container, debugDescription: "Not an ID: \(string)")
                }
                createdObjectID = id
            }
        }
    }

    private func request(_ path: String, method: String, body: [String: Any]? = nil) throws -> URLRequest {
        let url = try XCTUnwrap(URL(string: "\(serverURL)/api/\(path)"))
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "GROCY-API-KEY")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }
}
