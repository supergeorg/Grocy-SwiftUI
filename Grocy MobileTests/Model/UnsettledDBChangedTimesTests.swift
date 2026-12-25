//
//  UnsettledDBChangedTimesTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 19.12.26.
//

import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Same-second writes (db-changed-time)")
struct UnsettledDBChangedTimesTests {
    private let t1 = SystemDBChangedTime(changedTime: "2026-12-19 11:20:05")
    private let t2 = SystemDBChangedTime(changedTime: "2026-12-19 11:20:09")
    private let start = ContinuousClock.now

    @Test func firstLoadAndChangedTimestampsLoad() {
        let tracker = UnsettledDBChangedTimes<String>()
        #expect(tracker.needsReload("locations", cached: nil, current: t1))
        #expect(tracker.needsReload("locations", cached: t1, current: t2))
    }

    @Test func sameTimestampLoadsOnceMoreAfterALoad() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start + .milliseconds(50))
        // A write in the same second after the load keeps the timestamp, so the next request loads again.
        #expect(tracker.needsReload("locations", cached: t1, current: t1))
    }

    @Test func aLoadMoreThanASecondLaterSettles() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start + .milliseconds(50))
        tracker.didLoad("locations", current: t1, requested: start + .seconds(2), answered: start + .seconds(2))
        #expect(!tracker.needsReload("locations", cached: t1, current: t1))
        // A later change still loads.
        #expect(tracker.needsReload("locations", cached: t1, current: t2))
    }

    @Test func aLoadWithinTheSameSecondStaysUnsettled() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start + .milliseconds(50))
        tracker.didLoad("locations", current: t1, requested: start + .milliseconds(300), answered: start + .milliseconds(350))
        #expect(tracker.needsReload("locations", cached: t1, current: t1))
    }

    @Test func aFirstLoadLongAfterTheTimestampWasReadIsSettled() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start + .milliseconds(50))
        // Another screen's entity, loaded later at the same timestamp: no write can land in that second anymore.
        tracker.didLoad("recipes", current: t1, requested: start + .seconds(5), answered: start + .seconds(5))
        #expect(!tracker.needsReload("recipes", cached: t1, current: t1))
        #expect(tracker.needsReload("locations", cached: t1, current: t1))
    }

    @Test func aNewTimestampStartsANewWindow() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start)
        tracker.didLoad("locations", current: t2, requested: start + .seconds(4), answered: start + .seconds(4))
        #expect(tracker.needsReload("locations", cached: t2, current: t2))
    }

    @Test func entitiesAreTrackedSeparately() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.didLoad("locations", current: t1, requested: start, answered: start)
        #expect(!tracker.needsReload("products", cached: t1, current: t1))
    }

    @Test func aServerClockPastTheSecondSettlesTheFirstLoad() {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.noteServerTime("2026-12-19 11:20:06", for: t1, answered: start)
        tracker.didLoad("locations", current: t1, requested: start, answered: start)
        #expect(!tracker.needsReload("locations", cached: t1, current: t1))
    }

    @Test(arguments: ["2026-12-19 11:20:05", "2026-12-19 11:20:04", "", "x"])
    func aServerClockInTheSameSecondOrUnreadableDoesNotSettle(serverTime: String) {
        var tracker = UnsettledDBChangedTimes<String>()
        tracker.noteServerTime(serverTime, for: t1, answered: start)
        tracker.didLoad("locations", current: t1, requested: start + .milliseconds(20), answered: start)
        #expect(tracker.needsReload("locations", cached: t1, current: t1))
    }
}
