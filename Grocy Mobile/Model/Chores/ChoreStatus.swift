//
//  ChoreStatus.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 11.12.25.
//

import SwiftUI

/// The status filter of the chores overview. Title, icon and the deep link name are shared with the other due filters
/// (`DueStatusFilter`); the raw value is the name used in deep links.
enum ChoreStatus: String, Identifiable, CaseIterable {
    case all
    case overdue
    case dueToday
    case dueSoon
    case assignedToMe

    var id: Self { self }

    func getDescription(amount: Int, dueSoonDays: Int? = 5) -> LocalizedStringKey {
        switch self {
        case .overdue:
            return "\(amount) chores are overdue to be done"
        case .dueToday:
            return "\(amount) chores are due to be done today"
        case .dueSoon:
            return "\(Text("\(amount) chores are due to be done")) \(Text("within the next \(dueSoonDays ?? 5) days"))"
        case .assignedToMe:
            return "\(amount) chores are assigned to me"
        case .all:
            return ""
        }
    }
}
