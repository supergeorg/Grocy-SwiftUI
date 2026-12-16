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

/// The kinds of entry a widget's button checks off.
nonisolated enum WidgetCheckOff: String, Codable, Sendable {
    case shoppingListItem, chore, task, battery

    /// The widget kind that shows the entries, which keeps the checked off ones (`WidgetSharedStore.setPending`).
    var widgetKind: String {
        switch self {
        case .shoppingListItem: WidgetSharedStore.shoppingListKind
        case .chore: WidgetSharedStore.choresKind
        case .task: WidgetSharedStore.tasksKind
        case .battery: WidgetSharedStore.batteriesKind
        }
    }

    init?(widgetKind: String) {
        guard let checkOff = [Self.shoppingListItem, .chore, .task, .battery].first(where: { $0.widgetKind == widgetKind }) else {
            return nil
        }
        self = checkOff
    }
}

/// What the widgets' and controls' buttons do. The app sets the handlers at launch (`WidgetActionHandler.setUp`); in the
/// widget extension they stay `nil`.
@MainActor
enum WidgetActions {
    /// Carries out a check off (in the app).
    static var checkOffHandler: (@MainActor (WidgetCheckOff, Int) -> Void)?
    /// Opens a deep link (`WidgetDeepLink`) in the app.
    static var open: (@MainActor (URL) -> Void)?

    /// Shows the entry as checked off at once, then has the app carry out the action.
    ///
    /// The mark is written here, before anything else, so the widget shows the check mark when it reloads after the intent,
    /// in whichever process the system ran it. If the app's handler isn't there (the intent ran in the widget
    /// extension), the action is queued, and the app carries it out the next time it runs; the entry stays checked off.
    static func checkOff(_ checkOff: WidgetCheckOff, id: Int) {
        let handler = checkOffHandler
        WidgetSharedStore.setPending(true, id: id, kind: checkOff.widgetKind, isQueued: handler == nil)
        handler?(checkOff, id)
    }
}

#if os(iOS)
    // `LiveActivityIntent`s run in the app's process, also when a widget's button starts them, so they can use the app's
    // login. The widgets use them on iOS 26; from iOS 27 they use the plain intents further down. `perform()` marks the
    // entry as checked off and returns at once, so the widget reloads and shows the check mark; the app carries out the
    // action afterwards and reloads the widget again (`WidgetActionHandler`).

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
            WidgetActions.checkOff(.shoppingListItem, id: itemID)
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
            WidgetActions.checkOff(.chore, id: choreID)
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
            WidgetActions.checkOff(.task, id: taskID)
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
            WidgetActions.checkOff(.battery, id: batteryID)
            return .result()
        }
    }

    // Only the iOS 27 SDK (Swift 6.4, Xcode 27) has `allowedExecutionTargets`.
    #if compiler(>=6.4)
        // MARK: In the app's process (iOS 27)

        // After a `LiveActivityIntent`, iOS waits up to three seconds for the app to start a Live Activity, and the widget
        // doesn't reload meanwhile, so the check mark came late or not at all. From iOS 27 these plain intents are pinned to the
        // app's process instead (`allowedExecutionTargets`), and the widget reloads right after `perform()`. iOS 26 keeps the
        // `LiveActivityIntent`s above, the only way there to run a widget's intent in the app.

        /// The check box of an item in the shopping list widget, from iOS 27.
        @available(iOS 27, *)
        struct CheckOffShoppingListItemInAppIntent: AppIntent {
            static let title: LocalizedStringResource = "Check Off Shopping List Item"
            static let isDiscoverable = false
            static let allowedExecutionTargets: IntentExecutionTargets = [.main]

            @Parameter(title: "Item")
            var itemID: Int

            init() {}

            init(itemID: Int) {
                self.itemID = itemID
            }

            @MainActor
            func perform() async throws -> some IntentResult {
                WidgetActions.checkOff(.shoppingListItem, id: itemID)
                return .result()
            }
        }

        /// The done button of a chore in the chores widget, from iOS 27.
        @available(iOS 27, *)
        struct TrackChoreInAppIntent: AppIntent {
            static let title: LocalizedStringResource = "Track Chore"
            static let isDiscoverable = false
            static let allowedExecutionTargets: IntentExecutionTargets = [.main]

            @Parameter(title: "Chore")
            var choreID: Int

            init() {}

            init(choreID: Int) {
                self.choreID = choreID
            }

            @MainActor
            func perform() async throws -> some IntentResult {
                WidgetActions.checkOff(.chore, id: choreID)
                return .result()
            }
        }

        /// The done button of a task in the tasks widget, from iOS 27.
        @available(iOS 27, *)
        struct CompleteTaskInAppIntent: AppIntent {
            static let title: LocalizedStringResource = "Complete Task"
            static let isDiscoverable = false
            static let allowedExecutionTargets: IntentExecutionTargets = [.main]

            @Parameter(title: "Task")
            var taskID: Int

            init() {}

            init(taskID: Int) {
                self.taskID = taskID
            }

            @MainActor
            func perform() async throws -> some IntentResult {
                WidgetActions.checkOff(.task, id: taskID)
                return .result()
            }
        }

        /// The charged button of a battery in the batteries widget, from iOS 27.
        @available(iOS 27, *)
        struct ChargeBatteryInAppIntent: AppIntent {
            static let title: LocalizedStringResource = "Track Battery Charge"
            static let isDiscoverable = false
            static let allowedExecutionTargets: IntentExecutionTargets = [.main]

            @Parameter(title: "Battery")
            var batteryID: Int

            init() {}

            init(batteryID: Int) {
                self.batteryID = batteryID
            }

            @MainActor
            func perform() async throws -> some IntentResult {
                WidgetActions.checkOff(.battery, id: batteryID)
                return .result()
            }
        }
    #endif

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
