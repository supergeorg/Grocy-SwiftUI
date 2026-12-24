//
//  SystemDBChangedTimeModel.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 12.10.20.
//

import Foundation

struct SystemDBChangedTime: Codable, Equatable {
    let changedTime: String

    enum CodingKeys: String, CodingKey {
        case changedTime = "changed_time"
    }
}

/// Tracks which entities were loaded at a `db-changed-time` that can't tell yet whether the data is current.
///
/// Grocy derives `changed_time` from the database file's modification time, with one-second resolution. A write in the
/// same second as a load, but after it, leaves `changed_time` unchanged, so comparing the timestamps alone misses it and
/// the app keeps showing stale data. So an entity loaded within a second after a timestamp was first read stays "unsettled"
/// and is loaded again at the next request with the same timestamp. A load that started later is settled at once, also the
/// entity's first one: by then the server's clock is past that second, so any later write changes `changed_time`.
/// The same goes when the server's own clock says that the second is over (`noteServerTime`), which is the normal case after a
/// launch. Elapsed time is measured on the device's monotonic clock, so it doesn't depend on the server's clock or time zone.
struct UnsettledDBChangedTimes<Entity: Hashable> {
    /// How long a write can still land in the second of a read `changed_time`.
    static var resolution: Duration { .seconds(1) }

    /// The entities whose last load may miss a write.
    private(set) var unsettled: Set<Entity> = []
    /// The latest timestamp, with the time from which on no write can land in its second anymore. Shared by all entities.
    private var window: (time: SystemDBChangedTime, end: ContinuousClock.Instant)?

    /// Whether an entity loaded at `cached` has to be loaded again, now that the server reports `current`.
    func needsReload(_ entity: Entity, cached: SystemDBChangedTime?, current: SystemDBChangedTime) -> Bool {
        current != cached || unsettled.contains(entity)
    }

    /// Notes a load of `entity` at `current`. `requested` and `answered` are when `current` was asked for and when it arrived.
    mutating func didLoad(
        _ entity: Entity,
        current: SystemDBChangedTime,
        requested: ContinuousClock.Instant,
        answered: ContinuousClock.Instant
    ) {
        let end: ContinuousClock.Instant
        if let window, window.time == current {
            end = window.end
        } else {
            end = answered + Self.resolution
            window = (current, end)
        }
        if requested >= end {
            unsettled.remove(entity)
        } else {
            unsettled.insert(entity)
        }
    }

    /// Whether `time` is the latest timestamp, so its window is known already.
    func knows(_ time: SystemDBChangedTime) -> Bool {
        window?.time == time
    }

    /// Notes the server's local time, which was read after `current`. If it's past the second of `current`, every later write
    /// changes `changed_time`, so loads from now on are settled. Both have the format `yyyy-MM-dd HH:mm:ss`, which sorts by time.
    mutating func noteServerTime(_ serverTime: String, for current: SystemDBChangedTime, answered: ContinuousClock.Instant) {
        guard window?.time != current else { return }
        let isOver = serverTime.count == current.changedTime.count && serverTime > current.changedTime
        window = (current, isOver ? answered : answered + Self.resolution)
    }

    mutating func removeAll() {
        unsettled.removeAll()
        window = nil
    }
}
