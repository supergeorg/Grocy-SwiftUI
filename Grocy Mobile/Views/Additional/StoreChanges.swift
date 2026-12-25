//
//  StoreChanges.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.12.26.
//

import SwiftData
import SwiftUI

extension View {
    /// Calls `action` after objects of these types were saved, by the app or a sync.
    ///
    /// For what is computed from thousands of objects, like the stock overview. With `@Query`, the view's body would run
    /// after each save of any type and read all of them again, which blocked the app for seconds during a sync (#390).
    /// The first change is reported at once. Changes that follow are combined, the longer `action` takes the more of them, so
    /// a large household's sync leaves the app most of the time. Deletions are always reported at once.
    ///
    /// Only while the view is visible: compute the first values in `onAppear`.
    func onStoreChange(of types: [any PersistentModel.Type], perform action: @escaping () -> Void) -> some View {
        modifier(StoreChangeModifier(entityNames: Set(types.map { Schema.entityName(for: $0) }), action: action))
    }
}

private struct StoreChangeModifier: ViewModifier {
    let entityNames: Set<String>
    let action: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var scheduler = Scheduler()

    func body(content: Content) -> some View {
        content
            .onChange(of: entityNames, initial: true) { scheduler.action = action }
            .task {
                let (changes, continuation) = AsyncStream.makeStream(of: Change.self)
                // Read during the save, on its thread: later, the context or its container may be gone.
                let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) {
                    [container = modelContext.container] notification in
                    // The server profiles have a store of their own.
                    guard (notification.object as? ModelContext)?.container === container else { return }
                    continuation.yield(Change(notification))
                }
                defer { NotificationCenter.default.removeObserver(observer) }
                for await change in changes {
                    // Without names, everything of a type was deleted at once.
                    guard change.entityNames.isEmpty || !change.entityNames.isDisjoint(with: entityNames) else { continue }
                    scheduler.action = action
                    // What the view keeps may contain the deleted objects, whose attributes can't be read any more.
                    scheduler.schedule(atOnce: change.hasDeletions)
                }
            }
    }

    nonisolated private struct Change: Sendable {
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

    /// Runs the action at once if it hasn't run lately, and otherwise once after a pause.
    private final class Scheduler {
        var action: () -> Void = {}
        private var pending: Task<Void, Never>?
        private var nextRun = ContinuousClock.now

        func schedule(atOnce: Bool) {
            if atOnce {
                pending?.cancel()
                pending = nil
                run()
                return
            }
            guard pending == nil else { return }
            pending = Task {
                if nextRun > .now { try? await Task.sleep(until: nextRun, clock: .continuous) }
                guard !Task.isCancelled else { return }
                pending = nil
                run()
            }
        }

        private func run() {
            let start = ContinuousClock.now
            action()
            nextRun = .now + max(.milliseconds(200), (.now - start) * 3)
        }
    }
}
