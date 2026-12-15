//
//  WidgetActionIntents.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.12.26.
//

import AppIntents
import Foundation

// The buttons of the interactive widgets and the Control Center controls. This file is compiled into the app and the
// widget extension: the extension needs the intent types to show the buttons, and the app carries them out, because only
// the app has the login to the Grocy server. The intents are hidden from Shortcuts (`isDiscoverable = false`); Siri and
// Shortcuts have their own intents with entities (`HouseholdIntents.swift`, `StockIntents.swift`).
//
// The type names and parameter names are stored in the widgets on the Home Screen and in the controls people added.
// Don't rename them.

/// What the widgets' and controls' buttons do. The app sets these at launch (`WidgetActionHandler.setUp`); in the widget
/// extension they stay `nil`.
@MainActor
enum WidgetActions {
    /// Marks a shopping list item as done.
    static var checkOffShoppingListItem: (@MainActor (Int) async throws -> Void)?
    /// Tracks the next execution of a chore, now.
    static var trackChore: (@MainActor (Int) async throws -> Void)?
    /// Marks a task as done, now.
    static var completeTask: (@MainActor (Int) async throws -> Void)?
    /// Tracks a battery charge cycle, now.
    static var chargeBattery: (@MainActor (Int) async throws -> Void)?
    /// Opens a deep link (`WidgetDeepLink`) in the app.
    static var open: (@MainActor (URL) -> Void)?

    static func run(_ action: (@MainActor (Int) async throws -> Void)?, id: Int) async throws {
        guard let action else {
            throw WidgetActionError.appNotReady
        }
        try await action(id)
    }
}

/// Shown by the system when a widget's button can't be carried out.
nonisolated enum WidgetActionError: Error, CustomLocalizedStringResourceConvertible {
    case appNotReady

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .appNotReady:
            "Open Grocy Mobile and try again."
        }
    }
}

#if os(iOS)
    // `LiveActivityIntent`s always run in the app's process, also when a widget's button starts them, so they can use the
    // app's login. `perform()` marks the entry as pending and returns at once, so the widget reloads and shows it checked
    // off; the app carries out the action afterwards and reloads the widget again (`WidgetActionHandler`).

    /// The check box of an item in the shopping list widget.
    struct CheckOffShoppingListItemIntent: LiveActivityIntent {
        static let title: LocalizedStringResource = "Check Off Shopping List Item"
        static let isDiscoverable = false

        @Parameter(title: "Item")
        var itemID: Int

        init() {}

        init(itemID: Int) {
            self.itemID = itemID
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            try await WidgetActions.run(WidgetActions.checkOffShoppingListItem, id: itemID)
            return .result()
        }
    }

    /// The done button of a chore in the chores widget.
    struct TrackChoreFromWidgetIntent: LiveActivityIntent {
        static let title: LocalizedStringResource = "Track Chore"
        static let isDiscoverable = false

        @Parameter(title: "Chore")
        var choreID: Int

        init() {}

        init(choreID: Int) {
            self.choreID = choreID
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            try await WidgetActions.run(WidgetActions.trackChore, id: choreID)
            return .result()
        }
    }

    /// The done button of a task in the tasks widget.
    struct CompleteTaskFromWidgetIntent: LiveActivityIntent {
        static let title: LocalizedStringResource = "Complete Task"
        static let isDiscoverable = false

        @Parameter(title: "Task")
        var taskID: Int

        init() {}

        init(taskID: Int) {
            self.taskID = taskID
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            try await WidgetActions.run(WidgetActions.completeTask, id: taskID)
            return .result()
        }
    }

    /// The charged button of a battery in the batteries widget.
    struct ChargeBatteryFromWidgetIntent: LiveActivityIntent {
        static let title: LocalizedStringResource = "Track Battery Charge"
        static let isDiscoverable = false

        @Parameter(title: "Battery")
        var batteryID: Int

        init() {}

        init(batteryID: Int) {
            self.batteryID = batteryID
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            try await WidgetActions.run(WidgetActions.chargeBattery, id: batteryID)
            return .result()
        }
    }

    // MARK: - Controls

    /// The places the Control Center controls open. The raw values are stored in the controls people added; only append.
    nonisolated enum GrocyControlPlace: String, AppEnum {
        case quickScan = "quickScan"
        case shoppingList = "shoppingList"
        case calendar = "calendar"

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place"
        static let caseDisplayRepresentations: [GrocyControlPlace: DisplayRepresentation] = [
            .quickScan: "Quick Scan",
            .shoppingList: "Shopping list",
            .calendar: "Next up",
        ]

        var url: URL {
            switch self {
            case .quickScan: WidgetDeepLink.quickScan
            case .shoppingList: WidgetDeepLink.shoppingList(id: nil)
            case .calendar: WidgetDeepLink.calendar
            }
        }
    }

    /// Opens a place of the app from a control. A foreground intent compiled into the app and the extension runs in the
    /// app, which the system brings to the front first.
    struct OpenGrocyPlaceIntent: AppIntent {
        static let title: LocalizedStringResource = "Open in Grocy Mobile"
        static let isDiscoverable = false
        static let supportedModes: IntentModes = .foreground

        @Parameter(title: "Place", default: .shoppingList)
        var place: GrocyControlPlace

        init() {}

        init(place: GrocyControlPlace) {
            self.place = place
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            WidgetActions.open?(place.url)
            return .result()
        }
    }
#endif
