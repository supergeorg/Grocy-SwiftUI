//
//  LoadProgress.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.12.26.
//

import Foundation

/// How far loading the data from the server is, counted in entities (products, stock, …).
///
/// An object of its own, and read only by the small status view (`ServerStatusView`), so the lists aren't redrawn while
/// it counts. Requests that overlap add up; an entity several of them wait for counts once.
@Observable
final class LoadProgress {
    /// Whether to show it: only when loading takes longer than a moment, so a quick reload doesn't flash.
    private(set) var isVisible = false
    private(set) var completed = 0
    private(set) var total = 0
    /// What is on its way, in the order it was asked for: the first one is named.
    private(set) var current: LoadedEntity?

    @ObservationIgnored private var expected = Set<LoadedEntity>()
    /// How many requests wait for each entity.
    @ObservationIgnored private var waiting: [LoadedEntity: Int] = [:]
    @ObservationIgnored private var order: [LoadedEntity] = []
    @ObservationIgnored private var visibilityTask: Task<Void, Never>?
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let minimumDuration: Duration

    init(delay: Duration = .milliseconds(500), minimumDuration: Duration = .milliseconds(700)) {
        self.delay = delay
        self.minimumDuration = minimumDuration
    }

    func begin(_ entities: [LoadedEntity]) {
        guard !entities.isEmpty else { return }
        if waiting.isEmpty {
            // A new round. If the last one is still shown for a moment, it goes on in the same bar.
            expected.removeAll()
            order.removeAll()
            setVisible(true, after: isVisible ? .zero : delay)
        }
        for entity in entities {
            expected.insert(entity)
            if waiting[entity] == nil { order.append(entity) }
            waiting[entity, default: 0] += 1
        }
        update()
    }

    /// Loaded, failed or cancelled: either way, nobody waits for it any more.
    func finish(_ entity: LoadedEntity) {
        guard let count = waiting[entity] else { return }
        waiting[entity] = count > 1 ? count - 1 : nil
        if count == 1 { order.removeAll { $0 == entity } }
        update()
        if waiting.isEmpty {
            // Shown for at least a moment, so it doesn't flicker.
            setVisible(false, after: isVisible ? minimumDuration : .zero)
        }
    }

    private func update() {
        let newCompleted = expected.count - waiting.count
        if total != expected.count { total = expected.count }
        if completed != newCompleted { completed = newCompleted }
        if current != order.first { current = order.first }
    }

    private func setVisible(_ visible: Bool, after delay: Duration) {
        visibilityTask?.cancel()
        visibilityTask = nil
        if isVisible == visible { return }
        guard delay > .zero else {
            isVisible = visible
            return
        }
        visibilityTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.isVisible = visible
        }
    }
}
