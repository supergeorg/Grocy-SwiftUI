//
//  StoreChanges.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.12.26.
//

import SwiftData
import SwiftUI

extension View {
    /// Calls `action` when the view appears, and after objects of these types were saved, by the app or a sync.
    ///
    /// For what is computed from thousands of objects, like the stock overview. With `@Query`, the view's body would run
    /// after each save of any type and read all of them again, which blocked the app for seconds during a sync (#390).
    /// The first change is reported at once. Changes that follow are combined, the longer `action` takes the more of them, so
    /// a large household's sync leaves the app most of the time.
    ///
    /// Deletions are reported during the save itself: what the view keeps may contain the deleted objects, whose attributes
    /// can't be read any more, so nothing may be drawn before `action` ran.
    func onStoreChange(of types: [any PersistentModel.Type], perform action: @escaping () -> Void) -> some View {
        modifier(StoreChangeModifier(entityNames: Set(types.map { Schema.entityName(for: $0) }), action: action))
    }
}

private struct StoreChangeModifier: ViewModifier {
    let entityNames: Set<String>
    let action: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var observer = StoreChangeObserver()

    func body(content: Content) -> some View {
        // The latest one, which has the view's current values.
        observer.action = action
        return
            content
            .onAppear {
                // Before the first read, so a background save right after it isn't missed.
                observer.start(container: modelContext.container, entityNames: entityNames)
                observer.run()
            }
            .onDisappear { observer.stop() }
    }
}

private final class StoreChangeObserver {
    var action: () -> Void = {}
    private var token: (any NSObjectProtocol)?
    private var pending: Task<Void, Never>?
    private var nextRun = ContinuousClock.now

    func start(container: ModelContainer, entityNames: Set<String>) {
        stop()
        // Without a queue the block runs during the save, on its thread: later, the context or its container may be gone.
        token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] notification in
            // The server profiles have a store of their own.
            guard (notification.object as? ModelContext)?.container === container else { return }
            let change = Change(notification)
            // Without names, everything of a type was deleted at once.
            guard change.entityNames.isEmpty || !change.entityNames.isDisjoint(with: entityNames) else { return }
            if change.hasDeletions, Thread.isMainThread {
                MainActor.assumeIsolated { self?.run() }
            } else {
                Task { @MainActor in self?.schedule() }
            }
        }
    }

    func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        pending?.cancel()
        pending = nil
    }

    /// Runs the action at once if it hasn't run lately, and otherwise once after a pause.
    private func schedule() {
        guard token != nil, pending == nil else { return }
        pending = Task {
            if nextRun > .now { try? await Task.sleep(until: nextRun, clock: .continuous) }
            guard !Task.isCancelled else { return }
            run()
        }
    }

    func run() {
        pending?.cancel()
        pending = nil
        let start = ContinuousClock.now
        action()
        nextRun = .now + max(.milliseconds(200), (.now - start) * 3)
    }

    isolated deinit {
        stop()
    }

    nonisolated private struct Change {
        let entityNames: Set<String>
        let hasDeletions: Bool

        init(_ notification: Notification) {
            func names(_ key: ModelContext.NotificationKey) -> Set<String> {
                Set((notification.userInfo?[key.rawValue] as? [PersistentIdentifier] ?? []).map(\.entityName))
            }
            let deleted = names(.deletedIdentifiers)
            entityNames = names(.insertedIdentifiers).union(names(.updatedIdentifiers)).union(deleted)
            hasDeletions = !deleted.isEmpty || entityNames.isEmpty
        }
    }
}
