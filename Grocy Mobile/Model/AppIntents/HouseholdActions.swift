//
//  HouseholdActions.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.12.26.
//

import Foundation
import SwiftData
import WidgetKit

#if os(iOS)
    import UIKit
#endif

/// The actions behind the widgets' buttons, the Control Center controls and the household intents (check off a shopping
/// list item, track a chore, complete a task, track a battery charge). Each one acts on the server, then resyncs, so the
/// app, the widgets and the Watch show the result.
extension GrocyViewModel {
    func checkOffShoppingListItemForIntent(itemID: Int) async throws {
        try await ensureLoggedInForIntent()
        try await performForIntent("Checking off shopping list item \(itemID)") {
            try await putMDObjectWithID(object: .shopping_list, id: itemID, content: ShoppingListItemDonePUT(done: true))
        }
        // The server's change time has a resolution of one second, so a change right after the last sync could be
        // missed. Clearing the timestamp makes the reload happen in any case.
        timeStampsObjects[.shopping_list] = nil
        await requestData(objects: [.shopping_list])
    }

    /// Tracks the chore's next execution and returns its next estimated execution time.
    @discardableResult
    func trackChoreForIntent(choreID: Int, skipped: Bool = false) async throws -> Date? {
        try await ensureLoggedInForIntent()
        try await performForIntent("Tracking chore \(choreID)") {
            _ = try await executeChore(
                id: choreID,
                content: ChoreExecuteModel(trackedTime: Date().grocyDateTimeString, doneBy: nil, skipped: skipped)
            )
        }
        timeStampsAdditionalObjects[.chores] = nil
        await requestData(additionalObjects: [.chores])
        return try? modelContext.fetch(FetchDescriptor<Chore>(predicate: #Predicate { $0.choreID == choreID })).first?.nextEstimatedExecutionTime
    }

    func completeTaskForIntent(taskID: Int) async throws {
        try await ensureLoggedInForIntent()
        try await performForIntent("Completing task \(taskID)") {
            try await executeTask(taskID: taskID, content: TaskExecuteModel(doneTime: Date().grocyDateTimeString))
        }
        timeStampsObjects[.tasks] = nil
        await requestData(objects: [.tasks])
    }

    /// Tracks a charge cycle of the battery and returns when it's due next.
    @discardableResult
    func chargeBatteryForIntent(batteryID: Int) async throws -> Date? {
        try await ensureLoggedInForIntent()
        try await performForIntent("Tracking a charge cycle of battery \(batteryID)") {
            try await chargeBattery(id: batteryID, content: BatteryChargeModel(trackedTime: Date().grocyDateTimeString))
        }
        timeStampsAdditionalObjects[.batteries] = nil
        await requestData(additionalObjects: [.batteries])
        return try? modelContext.fetch(FetchDescriptor<Battery>(predicate: #Predicate { $0.batteryID == batteryID })).first?.nextEstimatedChargeTime
    }

    /// Runs a server action, logs it, and turns a server error into a message Siri and the widgets show.
    private func performForIntent(_ description: String, action: () async throws -> Void) async throws {
        do {
            try await action()
            GrocyLogger.info("\(description) from an intent was successful.")
        } catch let error as APIError {
            GrocyLogger.error("\(description) from an intent failed. \(error)")
            throw GrocyIntentError.server(message: error.displayMessage)
        }
    }
}

/// Connects the widgets' buttons and the controls (`WidgetActions`, shared with the widget extension) to the app.
enum WidgetActionHandler {
    /// Called at launch, before the system can run a widget's intent in the app.
    static func setUp(grocyVM: GrocyViewModel, deepLinkManager: DeepLinkManager) {
        WidgetActions.checkOffHandler = { checkOff, id in
            start(checkOff, id: id, grocyVM: grocyVM)
        }
        WidgetActions.open = { url in
            if let deepLink = GrocyDeepLink(url: url) {
                deepLinkManager.apply(deepLink: deepLink)
            }
        }
    }

    /// Carries out the check offs that a widget queued while the app couldn't take them (`WidgetActions.checkOff`).
    /// Called whenever the app becomes active.
    static func runQueuedActions(grocyVM: GrocyViewModel) {
        for action in WidgetSharedStore.takeQueuedActions() {
            guard let checkOff = WidgetCheckOff(widgetKind: action.kind) else { continue }
            start(checkOff, id: action.id, grocyVM: grocyVM)
        }
    }

    /// How long a checked off entry shows its check mark at least, before it goes away.
    private static let minimumCheckedOffTime: Duration = .milliseconds(1200)

    /// Carries out a check off after its intent has returned.
    ///
    /// The widget reloads when the intent returns, and the entry is already marked as checked off then, so the widget shows
    /// the check mark within a moment instead of after the server round trip. The action then runs on (on iOS with a
    /// background task, so the system doesn't suspend the app meanwhile). When it's done, the sync has written the new data;
    /// the mark is removed and the widget reloads again, so the entry goes away, moves to its next due date, or comes back
    /// if it failed.
    private static func start(_ checkOff: WidgetCheckOff, id: Int, grocyVM: GrocyViewModel) {
        let kind = checkOff.widgetKind
        let backgroundTask = BackgroundActivity.begin(name: "Widget action")
        Task { @MainActor in
            // Keeps the check mark up for a moment before the sync removes the entry, also with a fast server, so the tap
            // is seen. (The sync reloads the widget itself, so waiting afterwards wouldn't help.)
            try? await Task.sleep(for: minimumCheckedOffTime)
            do {
                switch checkOff {
                case .shoppingListItem:
                    try await grocyVM.checkOffShoppingListItemForIntent(itemID: id)
                case .chore:
                    try await grocyVM.trackChoreForIntent(choreID: id)
                case .task:
                    try await grocyVM.completeTaskForIntent(taskID: id)
                case .battery:
                    try await grocyVM.chargeBatteryForIntent(batteryID: id)
                }
            } catch {
                GrocyLogger.error("A widget's action for \(kind) \(id) failed. \(error)")
            }
            WidgetSharedStore.setPending(false, id: id, kind: kind)
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
            BackgroundActivity.end(backgroundTask)
        }
    }
}

/// Asks iOS for time to finish a widget's action after its intent returned. Does nothing on the Mac.
private enum BackgroundActivity {
    #if os(iOS)
        static func begin(name: String) -> UIBackgroundTaskIdentifier {
            UIApplication.shared.beginBackgroundTask(withName: name)
        }

        static func end(_ identifier: UIBackgroundTaskIdentifier) {
            guard identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(identifier)
        }
    #else
        static func begin(name: String) -> Int { 0 }

        static func end(_ identifier: Int) {}
    #endif
}
