//
//  LoadLimiter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 24.12.26.
//

import Foundation

/// Lets only a few loads talk to the server at the same time. The others wait in the order they came.
final class LoadLimiter {
    private let limit: Int
    private var active = 0
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// Waits for a free slot. Every successful call needs a `release()`.
    /// - Throws: `CancellationError` when the task is cancelled before it got one.
    func acquire() async throws {
        try Task.checkCancellation()
        if active < limit {
            active += 1
            return
        }
        let id = UUID()
        let hasSlot = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
        guard hasSlot else { throw CancellationError() }
    }

    func release() {
        if waiting.isEmpty {
            active -= 1
        } else {
            // The slot goes on to the next one, so `active` stays the same.
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}
