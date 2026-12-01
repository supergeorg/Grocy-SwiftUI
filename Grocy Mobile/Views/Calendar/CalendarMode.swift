//
//  CalendarMode.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// How the calendar shows its events. Month, week and day are the views of the Grocy web calendar; "Next up" replaces
/// its list with the app's agenda of everything due (products, chores, tasks, batteries), with its swipe actions.
enum CalendarMode: String, CaseIterable, Identifiable {
    case nextUp, month, week, day

    var id: Self { self }

    static let storageKey = "calendarMode"

    var title: LocalizedStringKey {
        switch self {
        case .nextUp: "Next up"
        case .month: "Month"
        case .week: "Week"
        case .day: "Day"
        }
    }

    var icon: String {
        switch self {
        case .nextUp: MySymbols.calendarNextUp
        case .month: MySymbols.calendarMonth
        case .week: MySymbols.calendarWeek
        case .day: MySymbols.calendarDay
        }
    }

    /// The step of the previous and next buttons; nil for "Next up", which has no period.
    var component: Calendar.Component? {
        switch self {
        case .nextUp: nil
        case .month: .month
        case .week: .weekOfYear
        case .day: .day
        }
    }

    /// The modes the server allows: without Grocy's calendar (`FEATURE_FLAG_CALENDAR`), only "Next up".
    static func available(in config: SystemConfig?) -> [CalendarMode] {
        config?.featureFlagCalendar == false ? [.nextUp] : allCases
    }
}
