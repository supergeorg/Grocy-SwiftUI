//
//  CalendarMonthView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// The month of the calendar, as the Grocy web calendar's month view. Wide enough (iPad, Mac), each day lists its
/// events by title, and a day's number opens it in the day view. Narrow (iPhone), each day shows a dot per event, and
/// the selected day's events are listed under the month, as in Calendar.
struct CalendarMonthView: View {
    /// A day of the shown month.
    var month: Date
    @Binding var selectedDay: Date
    var eventsByDay: [Date: [CalendarEvent]]
    var calendar: Calendar
    var showsWeekNumbers: Bool
    var colors: [CalendarEventKind: Color]
    var openDay: (Date) -> Void
    /// The actions of an event (right click or long press).
    var eventMenu: (CalendarEvent) -> AnyView? = { _ in nil }

    @Environment(\.locale) private var locale
    @State private var width: CGFloat = 0
    /// Grows with the text size, so the week numbers don't clip.
    @ScaledMetric(relativeTo: .caption2) private var weekNumberColumnWidth = Sizes.calendarWeekNumberWidth

    /// The most events a wide day lists by title; the others are counted.
    private let maxTitledEvents = 3
    /// The most dots a narrow day shows.
    private let maxDots = 4

    private var showsTitles: Bool {
        let weekNumberWidth = showsWeekNumbers ? weekNumberColumnWidth : 0
        return (width - weekNumberWidth) / 7 >= Sizes.calendarMonthDayTitlesMinWidth
    }

    /// The weeks of the grid: every week that has a day of the month, as whole weeks.
    private var weeks: [[Date]] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var weeks: [[Date]] = []
        var weekStart = calendar.startOfWeek(for: interval.start)
        while weekStart < interval.end {
            weeks.append(calendar.daysOfWeek(startingAt: weekStart))
            guard let next = calendar.date(byAdding: .day, value: 7, to: weekStart) else { break }
            weekStart = next
        }
        return weeks
    }

    /// The weekdays' names, starting with the calendar's first day of the week.
    private var weekdaySymbols: [String] {
        let symbols = showsTitles ? calendar.shortStandaloneWeekdaySymbols : calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var selectedDayEvents: [CalendarEvent] {
        eventsByDay[calendar.startOfDay(for: selectedDay)] ?? []
    }

    var body: some View {
        Group {
            if showsTitles {
                ScrollView {
                    grid
                        .padding(.horizontal)
                }
            } else {
                List {
                    Section {
                        grid
                            .listRowInsets(EdgeInsets(top: 0, leading: Spacing.small, bottom: 0, trailing: Spacing.small))
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        ForEach(selectedDayEvents) { event in
                            CalendarEventLink(event: event, menu: eventMenu(event)) {
                                CalendarEventRowView(event: event, color: colors[event.kind] ?? event.kind.defaultColor)
                            }
                        }
                        if selectedDayEvents.isEmpty {
                            Text("No events")
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(selectedDay, format: .dateTime.weekday(.wide).day().month(.wide).locale(locale))
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if showsWeekNumbers {
                    Color.clear
                        .frame(width: weekNumberColumnWidth, height: 0)
                }
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, Spacing.xxSmall)
            .accessibilityHidden(true)
            ForEach(weeks, id: \.first) { week in
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    if showsWeekNumbers, let weekStart = week.first {
                        Text(calendar.component(.weekOfYear, from: weekStart), format: .number)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(width: weekNumberColumnWidth)
                            .padding(.top, Spacing.xSmall)
                            .accessibilityHidden(true)
                    }
                    ForEach(week, id: \.self) { day in
                        dayCell(day)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    // MARK: - Days

    @ViewBuilder
    private func dayCell(_ day: Date) -> some View {
        let events = eventsByDay[day] ?? []
        if showsTitles {
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Button {
                    openDay(day)
                } label: {
                    dayNumber(day, isSelected: false)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dayLabel(day, eventCount: events.count))
                .accessibilityHint("Opens the day")
                ForEach(events.prefix(maxTitledEvents)) { event in
                    CalendarEventLink(event: event, menu: eventMenu(event)) {
                        CalendarEventChip(event: event, color: colors[event.kind] ?? event.kind.defaultColor, showsTime: true)
                    }
                    .buttonStyle(.plain)
                }
                if events.count > maxTitledEvents {
                    Button {
                        openDay(day)
                    } label: {
                        Text("+ \(events.count - maxTitledEvents) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Spacing.xxSmall)
            .frame(maxWidth: .infinity, minHeight: Sizes.calendarMonthDayWideHeight, alignment: .top)
            .opacity(isInMonth(day) ? 1 : 0.5)
        } else {
            let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
            Button {
                selectedDay = day
            } label: {
                VStack(spacing: Spacing.xxSmall) {
                    dayNumber(day, isSelected: isSelected)
                    HStack(spacing: Spacing.hairline) {
                        ForEach(events.prefix(maxDots)) { event in
                            Circle()
                                .fill(colors[event.kind] ?? event.kind.defaultColor)
                                .frame(width: Sizes.calendarEventDot, height: Sizes.calendarEventDot)
                        }
                    }
                    .frame(height: Sizes.calendarEventDot)
                }
                .frame(maxWidth: .infinity, minHeight: Sizes.calendarMonthDayHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(isInMonth(day) ? 1 : 0.5)
            .accessibilityLabel(dayLabel(day, eventCount: events.count))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func dayNumber(_ day: Date, isSelected: Bool) -> some View {
        let isToday = calendar.isDateInToday(day)
        return Text(calendar.component(.day, from: day), format: .number)
            .font(.callout.weight(isToday || isSelected ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(isSelected ? AnyShapeStyle(.background) : isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(minWidth: Sizes.calendarDayBadge, minHeight: Sizes.calendarDayBadge)
            .background {
                if isSelected {
                    Circle().fill(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
            }
    }

    private func isInMonth(_ day: Date) -> Bool {
        calendar.isDate(day, equalTo: month, toGranularity: .month)
    }

    private func dayLabel(_ day: Date, eventCount: Int) -> Text {
        Text("\(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).locale(locale))), \(Text("^[\(eventCount) event](inflect: true)"))")
    }
}

#Preview(traits: .previewData) {
    @Previewable @State var selectedDay = Date()
    NavigationStack {
        CalendarMonthView(
            month: Date(),
            selectedDay: $selectedDay,
            eventsByDay: [:],
            calendar: .current,
            showsWeekNumbers: true,
            colors: [:],
            openDay: { _ in }
        )
    }
}
