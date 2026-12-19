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
/// the app keeps showing stale data. So after each load an entity stays "unsettled" and is loaded again at the next
/// request with the same timestamp. That second load settles it once it started more than a second after the first
/// timestamp was read: by then the server's clock is past that second, so any later write changes `changed_time`.
/// Elapsed time is measured on the device's monotonic clock, so it doesn't depend on the server's clock or time zone.
struct UnsettledDBChangedTimes<Entity: Hashable> {
    /// How long a write can still land in the second of a read `changed_time`.
    static var resolution: Duration { .seconds(1) }

    /// The entities whose last load isn't confirmed yet, with the time after which a load confirms it.
    private(set) var windowEnds: [Entity: ContinuousClock.Instant] = [:]

    /// Whether an entity loaded at `cached` has to be loaded again, now that the server reports `current`.
    func needsReload(_ entity: Entity, cached: SystemDBChangedTime?, current: SystemDBChangedTime) -> Bool {
        current != cached || windowEnds[entity] != nil
    }

    /// Notes a load of `entity` at `current`. `previous` is the timestamp of the load before it;
    /// `requested` and `answered` are when `current` was asked for and when it arrived.
    mutating func didLoad(
        _ entity: Entity,
        previous: SystemDBChangedTime?,
        current: SystemDBChangedTime,
        requested: ContinuousClock.Instant,
        answered: ContinuousClock.Instant
    ) {
        if current == previous, let windowEnd = windowEnds[entity], requested >= windowEnd {
            windowEnds[entity] = nil
        } else {
            windowEnds[entity] = answered + Self.resolution
        }
    }

    mutating func removeAll() {
        windowEnds.removeAll()
    }
}
