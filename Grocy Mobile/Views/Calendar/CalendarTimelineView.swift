//
//  CalendarTimelineView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// The week and the day of the calendar, as the Grocy web calendar's week and day views: the all-day events (product
/// due dates, tasks, chores tracked by date, meal plan entries without a time) above the hours, and the other events
/// at their time. An event without an end takes an hour, as in the Grocy web calendar.
struct CalendarTimelineView: View {
    /// One day (the day view) or seven (the week view).
    var days: [Date]
    var eventsByDay: [Date: [CalendarEvent]]
    var calendar: Calendar
    var colors: [CalendarEventKind: Color]
    /// Opens a day of the week in the day view.
    var openDay: (Date) -> Void
    /// The actions of an event (right click or long press).
    var eventMenu: (CalendarEvent) -> AnyView? = { _ in nil }

    @Environment(\.locale) private var locale
    /// The hours and the time column grow with the text size, so the hours and the event titles don't clip.
    @ScaledMetric(relativeTo: .caption2) private var hourHeight = Sizes.calendarHourHeight
    @ScaledMetric(relativeTo: .caption2) private var timeColumnWidth = Sizes.calendarTimeColumnWidth

    /// The most all-day events a day of the week lists; the others are counted.
    private let maxAllDayEventsInWeek = 3
    private let hours = Array(0..<24)

    private var isWeek: Bool { days.count > 1 }

    private func events(on day: Date) -> [CalendarEvent] {
        eventsByDay[calendar.startOfDay(for: day)] ?? []
    }

    private func color(of event: CalendarEvent) -> Color {
        colors[event.kind] ?? event.kind.defaultColor
    }

    /// The hour shown first: an hour before now when today is shown, else the morning.
    private var firstShownHour: Int {
        if days.contains(where: calendar.isDateInToday) {
            return max(calendar.component(.hour, from: Date()) - 1, 0)
        }
        return 7
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: isWeek ? [.sectionHeaders] : []) {
                    Section {
                        allDayEvents
                        Divider()
                        hourGrid
                    } header: {
                        if isWeek {
                            weekHeader
                        }
                    }
                }
            }
            .onAppear {
                proxy.scrollTo(firstShownHour, anchor: .top)
            }
        }
    }

    // MARK: - Header

    private var weekHeader: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: timeColumnWidth, height: 0)
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDateInToday(day)
                Button {
                    openDay(day)
                } label: {
                    VStack(spacing: Spacing.hairline) {
                        Text(day, format: .dateTime.weekday(.abbreviated).locale(locale))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(calendar.component(.day, from: day), format: .number)
                            .font(.callout.weight(isToday ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isToday ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                            .frame(minWidth: Sizes.calendarDayBadge, minHeight: Sizes.calendarDayBadge)
                            .background {
                                if isToday {
                                    Circle().fill(.tint)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity, minHeight: Sizes.minimumHitTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).locale(locale)))
                .accessibilityHint("Opens the day")
            }
        }
        .padding(.vertical, Spacing.xxSmall)
        .background(.bar)
    }

    // MARK: - All-day events

    @ViewBuilder
    private var allDayEvents: some View {
        let allDayByDay = days.map { day in events(on: day).filter(\.isAllDay) }
        if allDayByDay.contains(where: { !$0.isEmpty }) {
            HStack(alignment: .top, spacing: 0) {
                Text("All-day")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: timeColumnWidth, alignment: .leading)
                    .padding(.leading, Spacing.xxSmall)
                    .padding(.top, Spacing.xxSmall)
                    .accessibilityHidden(true)
                ForEach(days.indices, id: \.self) { index in
                    let day = days[index]
                    let events = allDayByDay[index]
                    VStack(alignment: .leading, spacing: Spacing.hairline) {
                        let shown = isWeek ? Array(events.prefix(maxAllDayEventsInWeek)) : events
                        ForEach(shown) { event in
                            CalendarEventLink(event: event, menu: eventMenu(event)) {
                                CalendarEventChip(event: event, color: color(of: event))
                            }
                            .buttonStyle(.plain)
                        }
                        if events.count > shown.count {
                            Button {
                                openDay(day)
                            } label: {
                                Text("+ \(events.count - shown.count) more")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    #if os(iOS)
                                        // Big enough to tap on a touch screen.
                                        .frame(minHeight: Sizes.minimumHitTarget)
                                        .contentShape(.rect)
                                    #endif
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(Spacing.hairline)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .padding(.vertical, Spacing.xxSmall)
        }
    }

    // MARK: - Hours

    private var hourGrid: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(hours, id: \.self) { hour in
                    Text(hourDate(hour), format: .dateTime.hour().locale(locale))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: timeColumnWidth, height: hourHeight, alignment: .topLeading)
                        .padding(.leading, Spacing.xxSmall)
                        .id(hour)
                        .accessibilityHidden(true)
                }
            }
            ForEach(days, id: \.self) { day in
                dayColumn(day)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .top) {
            VStack(spacing: 0) {
                ForEach(hours, id: \.self) { _ in
                    VStack(spacing: 0) {
                        Divider()
                        Spacer(minLength: 0)
                    }
                    .frame(height: hourHeight)
                }
            }
            .padding(.leading, timeColumnWidth)
        }
    }

    private func hourDate(_ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: days.first ?? Date()) ?? Date()
    }

    /// The vertical position of a time of day in the grid.
    private func offset(of date: Date, on day: Date) -> CGFloat {
        let minutes = date.timeIntervalSince(calendar.startOfDay(for: day)) / 60
        return CGFloat(min(max(minutes, 0), 24 * 60)) / 60 * hourHeight
    }

    private func dayColumn(_ day: Date) -> some View {
        let timed = events(on: day).filter { !$0.isAllDay }
        let lanes = CalendarTimelineView.lanes(of: timed)
        let laneCount = (lanes.values.max() ?? 0) + 1
        let gridHeight = hourHeight * CGFloat(hours.count)
        return GeometryReader { proxy in
            let laneWidth = proxy.size.width / CGFloat(laneCount)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(timed) { event in
                    CalendarEventLink(event: event, menu: eventMenu(event)) {
                        CalendarEventChip(event: event, color: color(of: event), fillsHeight: true)
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(laneWidth - Spacing.hairline, 0), height: hourHeight - Spacing.hairline)
                    .offset(
                        x: laneWidth * CGFloat(lanes[event.id] ?? 0),
                        // An event late in the day stays inside the day.
                        y: min(offset(of: event.start, on: day), gridHeight - hourHeight)
                    )
                }
                if calendar.isDateInToday(day) {
                    TimelineView(.everyMinute) { context in
                        Rectangle()
                            .fill(Color(.GrocyColors.grocyRed))
                            .frame(height: Sizes.calendarNowLineHeight)
                            .offset(y: offset(of: context.date, on: day))
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: gridHeight)
        .padding(.horizontal, Spacing.hairline)
    }

    /// Side by side lanes for events at the same time: each event takes the first lane that's free at its start.
    static func lanes(of events: [CalendarEvent], duration: TimeInterval = 60 * 60) -> [String: Int] {
        var laneEnds: [Date] = []
        var lanes: [String: Int] = [:]
        for event in events.sorted(by: { $0.start < $1.start }) {
            if let lane = laneEnds.firstIndex(where: { $0 <= event.start }) {
                laneEnds[lane] = event.start.addingTimeInterval(duration)
                lanes[event.id] = lane
            } else {
                laneEnds.append(event.start.addingTimeInterval(duration))
                lanes[event.id] = laneEnds.count - 1
            }
        }
        return lanes
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        CalendarTimelineView(
            days: Calendar.current.daysOfWeek(startingAt: Calendar.current.startOfWeek(for: Date())),
            eventsByDay: [:],
            calendar: .current,
            colors: [:],
            openDay: { _ in }
        )
    }
}
