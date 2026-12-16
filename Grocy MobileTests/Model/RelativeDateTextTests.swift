//
//  RelativeDateTextTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 16.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Relative dates count calendar days")
@MainActor
struct RelativeDateTextTests {
    /// A time on the day that is `days` days from today.
    private func date(inDays days: Int, hour: Int = 0, minute: Int = 0) throws -> Date {
        let calendar = Calendar.current
        let day = try #require(calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: Date())))
        return try #require(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day))
    }

    @Test("The time of day doesn't change how many days away a date is", arguments: [0, 12, 23])
    func timeOfDayDoesNotMatter(hour: Int) throws {
        let now = try date(inDays: 0, hour: hour, minute: 30)
        for (days, text) in [(-6, "6 days ago"), (-3, "3 days ago"), (-2, "2 days ago"), (2, "in 2 days"), (3, "in 3 days"), (6, "in 6 days")] {
            #expect(getRelativeDateAsText(try date(inDays: days), localizationKey: "en", now: now) == text)
        }
    }

    @Test("A date with a time counts its day, not the hours until then")
    func dateWithTime() throws {
        let morning = try date(inDays: 0, hour: 8)
        let evening = try date(inDays: 0, hour: 20)
        #expect(getRelativeDateAsText(try date(inDays: 2, hour: 6), localizationKey: "en", now: evening) == "in 2 days")
        #expect(getRelativeDateAsText(try date(inDays: -2, hour: 22), localizationKey: "en", now: morning) == "2 days ago")
    }

    @Test("Yesterday, today and tomorrow have names")
    func namedDays() throws {
        #expect(getRelativeDateAsText(try date(inDays: -1), localizationKey: "en") == "Yesterday")
        #expect(getRelativeDateAsText(try date(inDays: 0), localizationKey: "en") == "Today")
        #expect(getRelativeDateAsText(try date(inDays: 1), localizationKey: "en") == "Tomorrow")
        #expect(getRelativeDateAsText(nil, localizationKey: "en") == nil)
    }
}
