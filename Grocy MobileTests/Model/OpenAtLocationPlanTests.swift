//
//  OpenAtLocationPlanTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 19.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Opening at a location on Grocy before 4.8.0")
struct OpenAtLocationPlanTests {
    private static func day(_ day: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(day) * 86_400)
    }

    private static func candidate(_ id: String, amount: Double, due: Int, purchased: Int? = nil, isOpen: Bool = false) -> OpenAtLocationPlan.Candidate {
        OpenAtLocationPlan.Candidate(
            stockEntryID: id,
            amount: amount,
            bestBeforeDate: day(due),
            purchasedDate: purchased.map(day),
            isOpen: isOpen
        )
    }

    @Test("Opens the entry that's due first")
    func opensFirstDue() {
        let steps = OpenAtLocationPlan.steps(
            opening: 1,
            from: [Self.candidate("later", amount: 2, due: 20), Self.candidate("sooner", amount: 2, due: 10)]
        )
        #expect(steps == [OpenAtLocationPlan.Step(stockEntryID: "sooner", amount: 1)])
    }

    @Test("With the same due date, opens the entry bought first")
    func opensFirstPurchased() {
        let steps = OpenAtLocationPlan.steps(
            opening: 1,
            from: [Self.candidate("new", amount: 1, due: 10, purchased: 5), Self.candidate("old", amount: 1, due: 10, purchased: 2)]
        )
        #expect(steps.map(\.stockEntryID) == ["old"])
    }

    @Test("Spreads an amount over several entries and skips opened ones")
    func spreadsOverEntries() {
        let candidates = [
            Self.candidate("opened", amount: 5, due: 1, isOpen: true),
            Self.candidate("a", amount: 1.5, due: 2),
            Self.candidate("b", amount: 3, due: 3),
            Self.candidate("c", amount: 3, due: 4),
        ]
        let steps = OpenAtLocationPlan.steps(opening: 3, from: candidates)
        #expect(
            steps == [
                OpenAtLocationPlan.Step(stockEntryID: "a", amount: 1.5),
                OpenAtLocationPlan.Step(stockEntryID: "b", amount: 1.5),
            ]
        )
        #expect(OpenAtLocationPlan.unopenedAmount(of: candidates) == 7.5)
    }

    @Test("Opens no more than the location has")
    func opensAtMostTheLocationsStock() {
        let steps = OpenAtLocationPlan.steps(opening: 4, from: [Self.candidate("a", amount: 1, due: 2)])
        #expect(steps == [OpenAtLocationPlan.Step(stockEntryID: "a", amount: 1)])
        #expect(OpenAtLocationPlan.steps(opening: 1, from: []).isEmpty)
    }
}
