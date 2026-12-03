//
//  DueStatusFilterTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Chore and task status filters")
struct DueStatusFilterTests {
    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: Date()))!
    }

    @Test("The status follows DueUrgency.forDay")
    func statusOfDueDate() {
        #expect(ChoreStatus.status(of: day(-1), dueSoonDays: 5) == .overdue)
        #expect(ChoreStatus.status(of: day(0), dueSoonDays: 5) == .dueToday)
        #expect(ChoreStatus.status(of: day(5), dueSoonDays: 5) == .dueSoon)
        #expect(ChoreStatus.status(of: day(6), dueSoonDays: 5) == nil)
        #expect(TaskStatus.status(of: nil, dueSoonDays: 5) == nil)
    }

    @Test("Due soon includes today, as in Grocy")
    func dueSoonIncludesToday() {
        #expect(TaskStatus.dueSoon.includes(dueDate: day(0), dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
        #expect(TaskStatus.dueSoon.includes(dueDate: day(3), dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
        #expect(!TaskStatus.dueSoon.includes(dueDate: day(-1), dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
        #expect(!TaskStatus.dueToday.includes(dueDate: day(1), dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
    }

    @Test("All and assigned to me")
    func allAndAssigned() {
        #expect(ChoreStatus.all.includes(dueDate: nil, dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
        #expect(ChoreStatus.assignedToMe.includes(dueDate: nil, dueSoonDays: 5, assignedToUserID: 2, currentUserID: 2))
        #expect(!ChoreStatus.assignedToMe.includes(dueDate: nil, dueSoonDays: 5, assignedToUserID: nil, currentUserID: nil))
        #expect(!ChoreStatus.assignedToMe.includes(dueDate: nil, dueSoonDays: 5, assignedToUserID: 3, currentUserID: 2))
    }
}
