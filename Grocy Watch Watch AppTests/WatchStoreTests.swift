//
//  WatchStoreTests.swift
//  Grocy Watch Watch AppTests
//
//  Created by Georg Meißner on 20.12.26.
//

import Foundation
import Testing

@testable import Grocy_Watch_Watch_App

/// The watch's own logic: pending check-offs, the files that keep them and the last snapshot, and the counts on the home
/// screen. The shared types (`WatchSnapshot`, `WatchAction`, `WatchActionLog`) are tested in the iOS app's tests.
///
/// Every test uses a store with its own temporary folder that never activates WatchConnectivity.
@MainActor
@Suite("Watch store")
struct WatchStoreTests {
    private let directory: URL

    init() throws {
        directory = URL.temporaryDirectory.appending(path: "WatchStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func makeStore() -> WatchStore {
        WatchStore(directory: directory, usesSession: false)
    }

    private func snapshot(
        tasks: [WidgetDueSummary.Item] = [],
        chores: [WidgetDueSummary.Item] = [],
        handled: [UUID] = []
    ) -> WatchSnapshot {
        WatchSnapshot(
            isLoggedIn: true,
            localizationKey: "en",
            shoppingList: WidgetShoppingListSummary(
                lists: [.init(id: 1, name: "Groceries", items: [.init(id: 7, name: "Milk", amount: "2 Packs")])],
                updated: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            tasks: WidgetDueSummary(items: tasks, dueSoonDays: 5, updated: Date(timeIntervalSince1970: 1_700_000_000)),
            chores: WidgetDueSummary(items: chores, dueSoonDays: 5, updated: Date(timeIntervalSince1970: 1_700_000_000)),
            handledActionIDs: handled,
            updated: Date(timeIntervalSince1970: 1_700_000_500)
        )
    }

    // MARK: - Check-offs

    @Test("Each kind of check-off becomes pending, only for its own kind")
    func checkOffsBecomePending() {
        let store = makeStore()

        store.checkOff(shoppingListItemID: 7)
        store.complete(taskID: 3)
        store.trackChore(choreID: 4)

        #expect(store.pendingActions.map(\.kind) == [.shoppingListItemDone(itemID: 7), .taskDone(taskID: 3), .choreDone(choreID: 4)])
        #expect(store.isPending(shoppingListItemID: 7))
        #expect(store.isPending(taskID: 3))
        #expect(store.isPending(choreID: 4))
        // The same ID of another kind isn't pending.
        #expect(!store.isPending(taskID: 7))
        #expect(!store.isPending(choreID: 3))
        #expect(!store.isPending(shoppingListItemID: 4))
    }

    @Test("Checking off the same item twice keeps one pending action")
    func sameCheckOffTwiceStaysOne() {
        let store = makeStore()

        store.checkOff(shoppingListItemID: 7)
        store.checkOff(shoppingListItemID: 7)

        #expect(store.pendingActions.count == 1)
    }

    @Test("Due items are completed by their kind: a task is marked done, a chore is tracked")
    func dueKindsMapToTheirActions() {
        let store = makeStore()

        store.complete(.tasks, id: 3)
        store.complete(.chores, id: 4)

        #expect(store.pendingActions.map(\.kind) == [.taskDone(taskID: 3), .choreDone(choreID: 4)])
        #expect(store.isPending(.tasks, id: 3))
        #expect(store.isPending(.chores, id: 4))
        #expect(!store.isPending(.chores, id: 3))
    }

    @Test("Without WatchConnectivity, check-offs and refreshes stay on the watch")
    func withoutSessionNothingIsSent() {
        let store = makeStore()
        store.activate()
        store.requestRefresh()

        store.complete(taskID: 3)

        // Nothing reached an iPhone that could have handled it, so it stays pending.
        #expect(store.pendingActions.map(\.kind) == [.taskDone(taskID: 3)])
        #expect(!store.isPhoneReachable)
    }

    // MARK: - Snapshots

    @Test("A snapshot drops the pending actions it already reflects and keeps the others")
    func snapshotDropsHandledActions() throws {
        let store = makeStore()
        store.complete(taskID: 3)
        store.trackChore(choreID: 4)
        let handled = try #require(store.pendingActions.first)

        store.receive(snapshot(handled: [handled.id]))

        #expect(store.pendingActions.map(\.kind) == [.choreDone(choreID: 4)])
        #expect(store.snapshot?.handledActionIDs == [handled.id])
    }

    // MARK: - Files

    @Test("A new store finds the snapshot and the pending actions of the last one")
    func stateSurvivesARestart() {
        let first = makeStore()
        let received = snapshot()
        first.receive(received)
        first.checkOff(shoppingListItemID: 7)

        let second = makeStore()

        #expect(second.snapshot == received)
        #expect(second.pendingActions == first.pendingActions)
    }

    @Test("Missing files start empty")
    func missingFilesStartEmpty() {
        let store = makeStore()

        #expect(store.snapshot == nil)
        #expect(store.pendingActions.isEmpty)
    }

    @Test("Damaged files start empty")
    func damagedFilesStartEmpty() throws {
        try Data("not json".utf8).write(to: directory.appending(path: "watchSnapshot.json"))
        try Data("[{".utf8).write(to: directory.appending(path: "watchPendingActions.json"))

        let store = makeStore()

        #expect(store.snapshot == nil)
        #expect(store.pendingActions.isEmpty)
    }

    // MARK: - Home screen counts

    @Test("The home screen counts all open tasks, but only the chores due today or overdue")
    func openCounts() {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let store = makeStore()
        store.receive(
            snapshot(
                tasks: [
                    .init(id: 1, name: "Overdue task", dueDate: yesterday, assignedToMe: true),
                    .init(id: 2, name: "Task tomorrow", dueDate: tomorrow, assignedToMe: true),
                    .init(id: 3, name: "Task without date", dueDate: nil, assignedToMe: false),
                ],
                chores: [
                    .init(id: 10, name: "Overdue chore", dueDate: yesterday, assignedToMe: true),
                    .init(id: 11, name: "Chore today", dueDate: today, assignedToMe: true),
                    .init(id: 12, name: "Chore tomorrow", dueDate: tomorrow, assignedToMe: true),
                    .init(id: 13, name: "Chore without date", dueDate: nil, assignedToMe: true),
                ]
            )
        )

        #expect(store.openCount(.tasks, now: now) == 3)
        #expect(store.openCount(.chores, now: now) == 2)

        // Pending check-offs aren't open anymore.
        store.complete(taskID: 2)
        store.trackChore(choreID: 10)
        #expect(store.openCount(.tasks, now: now) == 2)
        #expect(store.openCount(.chores, now: now) == 1)
    }

    @Test("Without a snapshot, nothing is open")
    func noSnapshotNoCounts() {
        let store = makeStore()

        #expect(store.openCount(.tasks) == 0)
        #expect(store.openCount(.chores) == 0)
    }
}
