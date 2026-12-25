//
//  ServerClock.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 24.12.26.
//

import Foundation

/// The answer of `/system/time`: the server's clock, in the same local time as `db-changed-time`.
struct SystemTime: Codable {
    let timeLocal: String

    enum CodingKeys: String, CodingKey {
        case timeLocal = "time_local"
    }
}

/// The server's date, which decides what Grocy calls due or expired. The server may be in another time zone than the device.
struct ServerClock {
    /// How far the server's local time is ahead of UTC on the device's clock. Until it's known, the device's time zone counts.
    private var offset: TimeInterval?

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    mutating func update(with time: SystemTime, now: Date = .now) {
        guard let local = Self.formatter.date(from: time.timeLocal) else { return }
        offset = local.timeIntervalSince(now)
    }

    mutating func reset() {
        offset = nil
    }

    /// The server's date as `yyyy-MM-dd`.
    func day(now: Date = .now) -> String {
        let offset = offset ?? TimeInterval(TimeZone.current.secondsFromGMT(for: now))
        return String(Self.formatter.string(from: now.addingTimeInterval(offset)).prefix(10))
    }
}
