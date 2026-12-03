//
//  DueStatusFilter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The status filters of the chores and tasks overviews, which share their rule: the status comes from `DueUrgency.forDay`,
/// so the overviews, their colors and the calendar agree on what is overdue, due today and due soon.
protocol DueStatusFilter: Equatable {
    static var all: Self { get }
    static var overdue: Self { get }
    static var dueToday: Self { get }
    static var dueSoon: Self { get }
    static var assignedToMe: Self { get }
}

extension DueStatusFilter {
    /// The status of a due date (`nil` when it isn't due soon), as one of the filter's statuses.
    static func status(of dueDate: Date?, dueSoonDays: Int) -> Self? {
        switch DueUrgency.forDay(of: dueDate, dueSoonDays: dueSoonDays) {
        case .expired, .overdue: .overdue
        case .dueToday: .dueToday
        case .dueSoon: .dueSoon
        case nil: nil
        }
    }

    /// Whether an item with this due date and assignee is in the filter. "Due soon" includes today, as in Grocy's web app.
    func includes(dueDate: Date?, dueSoonDays: Int, assignedToUserID: Int?, currentUserID: Int?) -> Bool {
        if self == .all { return true }
        if self == .assignedToMe { return assignedToUserID != nil && assignedToUserID == currentUserID }
        let status = Self.status(of: dueDate, dueSoonDays: dueSoonDays)
        if self == .dueSoon { return status == .dueToday || status == .dueSoon }
        return status == self
    }
}

// Isolated conformances: the enums belong to the main actor, like the views that use them.
extension ChoreStatus: @MainActor DueStatusFilter {}
extension TaskStatus: @MainActor DueStatusFilter {}
