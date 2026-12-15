//
//  CalendarWidget.swift
//  Grocy Widget
//
//  Created by Georg Meißner on 16.12.26.
//

import SwiftUI
import WidgetKit

// MARK: - Kinds

extension WidgetCalendarSummary.Kind {
    /// The app's own color of the kind, the same as the calendar's (`DueKind.color`), when Grocy has none.
    var defaultColor: Color {
        switch self {
        case .product: Color(.GrocyColors.grocyRed)
        case .task: Color(.GrocyColors.grocyYellow)
        case .chore: Color(.GrocyColors.grocyTurquoise)
        case .battery: Color(.GrocyColors.grocyGreen)
        case .mealPlan: Color(.GrocyColors.grocyBlue)
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .product: "Product"
        case .task: "Task"
        case .chore: "Chore"
        case .battery: "Battery"
        case .mealPlan: "Meal plan"
        }
    }
}

extension WidgetCalendarSummary.Event {
    /// The kind's color: the one chosen in Grocy, else the app's.
    var color: Color {
        colorHex.flatMap(Color.init(grocyHex:)) ?? kind.defaultColor
    }
}

// MARK: - Timeline

struct CalendarWidgetEntry: TimelineEntry {
    let date: Date
    /// `nil` when the app hasn't written the calendar yet.
    let summary: WidgetCalendarSummary?

    /// A day of the agenda: overdue events (`day == nil`), then today and the coming days.
    struct AgendaDay: Identifiable {
        let day: Date?
        let events: [WidgetCalendarSummary.Event]

        var id: Date { day ?? .distantPast }
    }

    private var calendar: Calendar { .current }

    private var today: Date { calendar.startOfDay(for: date) }

    /// Everything not done yet that was due before today. The meal plan's past days aren't in the summary.
    var overdue: [WidgetCalendarSummary.Event] {
        (summary?.events ?? []).filter { $0.start < today }
    }

    func events(on day: Date) -> [WidgetCalendarSummary.Event] {
        (summary?.events ?? []).filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    var todayEvents: [WidgetCalendarSummary.Event] {
        events(on: date)
    }

    /// The overdue events and the days from today on that have events, in order.
    var agenda: [AgendaDay] {
        var days: [AgendaDay] = []
        if !overdue.isEmpty {
            days.append(AgendaDay(day: nil, events: overdue))
        }
        let upcoming = (summary?.events ?? []).filter { $0.start >= today }
        let byDay = Dictionary(grouping: upcoming) { calendar.startOfDay(for: $0.start) }
        for day in byDay.keys.sorted() {
            days.append(AgendaDay(day: day, events: byDay[day] ?? []))
        }
        return days
    }

    /// The agenda cut to at most `maxEvents` events, keeping the days' headers.
    func agenda(maxEvents: Int) -> (days: [AgendaDay], hiddenCount: Int) {
        var remaining = maxEvents
        var shown: [AgendaDay] = []
        var hidden = 0
        for agendaDay in agenda {
            guard remaining > 0 else {
                hidden += agendaDay.events.count
                continue
            }
            let events = Array(agendaDay.events.prefix(remaining))
            remaining -= events.count
            hidden += agendaDay.events.count - events.count
            shown.append(AgendaDay(day: agendaDay.day, events: events))
        }
        return (shown, hidden)
    }

    /// The seven days from today, for the week strip.
    var week: [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// The next event that isn't overdue: what's coming up.
    var nextEvent: WidgetCalendarSummary.Event? {
        (summary?.events ?? []).first { $0.start >= today && ($0.isAllDay || $0.start >= date) }
    }
}

/// The calendar widget has no options (`CalendarWidgetIntent` has no parameters).
struct CalendarWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CalendarWidgetEntry {
        CalendarWidgetEntry(date: Date(), summary: .placeholder)
    }

    func snapshot(for configuration: CalendarWidgetIntent, in context: Context) async -> CalendarWidgetEntry {
        let summary = Self.load() ?? (context.isPreview ? .placeholder : nil)
        return CalendarWidgetEntry(date: Date(), summary: summary)
    }

    func timeline(for configuration: CalendarWidgetIntent, in context: Context) async -> Timeline<CalendarWidgetEntry> {
        // The app reloads the timeline after each sync. The summary holds two weeks, so entries at the next midnights move
        // the widget on to the next day without the app.
        let summary = Self.load()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let midnights = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let entries = ([Date()] + midnights).map { CalendarWidgetEntry(date: $0, summary: summary) }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private static func load() -> WidgetCalendarSummary? {
        WidgetSharedStore.load(WidgetCalendarSummary.self, forKey: WidgetSharedStore.calendarKey)
    }
}

extension WidgetCalendarSummary {
    static var placeholder: WidgetCalendarSummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func day(_ offset: Int, hour: Int? = nil) -> Date {
            let date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            guard let hour else { return date }
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
        }
        return WidgetCalendarSummary(
            events: [
                .init(id: "product-1", kind: .product, title: String(localized: "Milk"), start: day(-1), isAllDay: true),
                .init(id: "chore-1", kind: .chore, title: String(localized: "Water the plants"), start: day(0), isAllDay: true),
                .init(
                    id: "mealplan-1",
                    kind: .mealPlan,
                    title: String(localized: "Pizza"),
                    detail: String(localized: "Dinner"),
                    start: day(0, hour: 19),
                    isAllDay: false
                ),
                .init(id: "task-1", kind: .task, title: String(localized: "Clean the kitchen"), start: day(1), isAllDay: true),
                .init(id: "battery-1", kind: .battery, title: String(localized: "Smoke detector"), start: day(2, hour: 10), isAllDay: false),
                .init(
                    id: "mealplan-2",
                    kind: .mealPlan,
                    title: String(localized: "Lasagna"),
                    detail: String(localized: "Dinner"),
                    start: day(3, hour: 19),
                    isAllDay: false
                ),
            ],
            updated: .now
        )
    }
}

// MARK: - Views

struct CalendarWidgetView: View {
    let entry: CalendarWidgetEntry
    @Environment(\.widgetFamily) private var widgetFamily

    var body: some View {
        Group {
            if entry.summary == nil {
                WidgetNoDataView()
            } else {
                content
            }
        }
        .widgetURL(WidgetDeepLink.calendar)
        .environment(\.locale, WidgetSharedStore.locale)
    }

    @ViewBuilder
    private var content: some View {
        switch widgetFamily {
        #if os(iOS)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(entry.date, format: .dateTime.weekday(.abbreviated))
                            .font(.caption2.weight(.semibold))
                            .textCase(.uppercase)
                            .widgetAccentable()
                        Text(entry.date, format: .dateTime.day())
                            .font(.title2.weight(.semibold))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)))
                .accessibilityValue(Text("\(entry.todayEvents.count) events today"))
            case .accessoryInline:
                Label {
                    if let next = entry.nextEvent {
                        Text("\(Text(verbatim: next.title)), \(dayText(next.start))")
                    } else {
                        Text("Nothing coming up")
                    }
                } icon: {
                    Image(systemName: MySymbols.calendar)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.date, format: .dateTime.weekday(.wide).day())
                        .font(.headline)
                        .widgetAccentable()
                    if entry.todayEvents.isEmpty && entry.overdue.isEmpty {
                        Text("Nothing due today")
                    } else {
                        ForEach((entry.overdue + entry.todayEvents).prefix(2)) { event in
                            Text(verbatim: event.title)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        #endif
        case .systemSmall:
            VStack(alignment: .leading, spacing: 2) {
                CalendarDateHeader(date: entry.date, isCompact: true)
                Spacer(minLength: 4)
                agendaList(maxEvents: 3, showsDayHeaders: false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    CalendarDateHeader(date: entry.date, isCompact: false)
                    Spacer(minLength: 0)
                    dueTodaySummary
                }
                .frame(width: 84, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                agendaList(maxEvents: 4, showsDayHeaders: true)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    CalendarDateHeader(date: entry.date, isCompact: false, isInline: true)
                    Spacer(minLength: 4)
                    dueTodaySummary
                }
                CalendarWeekStrip(entry: entry)
                Divider()
                agendaList(maxEvents: 7, showsDayHeaders: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// For example "3 today".
    private var dueTodaySummary: some View {
        let count = entry.todayEvents.count + entry.overdue.count
        return Text("\(count) today")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
    }

    @ViewBuilder
    private func agendaList(maxEvents: Int, showsDayHeaders: Bool) -> some View {
        let agenda = entry.agenda(maxEvents: maxEvents)
        if agenda.days.isEmpty {
            WidgetMessageView(systemImage: MySymbols.widgetAllDone, title: "Nothing coming up")
        } else {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(agenda.days) { agendaDay in
                    if showsDayHeaders {
                        dayHeader(agendaDay.day)
                    }
                    ForEach(agendaDay.events) { event in
                        CalendarEventRow(event: event, showsTime: agendaDay.day != nil, isOverdue: agendaDay.day == nil)
                    }
                }
                if agenda.hiddenCount > 0 {
                    Text("+ \(agenda.hiddenCount) more")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func dayHeader(_ day: Date?) -> some View {
        Group {
            if let day {
                Text(verbatim: dayText(day))
                    .foregroundStyle(.secondary)
            } else {
                Text("Overdue")
                    .foregroundStyle(Color(.GrocyColors.grocyRed))
            }
        }
        .font(.caption2.weight(.semibold))
        .textCase(.uppercase)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Today", "Tomorrow", or the weekday and date.
    private func dayText(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) || calendar.isDateInTomorrow(day) {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = WidgetSharedStore.locale
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .beginningOfSentence
            return formatter.localizedString(from: DateComponents(day: calendar.isDateInToday(day) ? 0 : 1))
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(WidgetSharedStore.locale))
    }
}

/// The weekday and the day's number, like the Calendar app's widget.
private struct CalendarDateHeader: View {
    let date: Date
    let isCompact: Bool
    var isInline: Bool = false

    var body: some View {
        Group {
            if isInline {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    weekday
                    Text(date, format: .dateTime.day().month(.wide))
                        .font(.title3.weight(.semibold))
                }
            } else {
                VStack(alignment: .leading, spacing: -2) {
                    weekday
                    Text(date, format: .dateTime.day())
                        .font(isCompact ? .title.weight(.semibold) : .largeTitle.weight(.semibold))
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(.isHeader)
    }

    private var weekday: some View {
        Text(date, format: .dateTime.weekday(.wide))
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(Color(.GrocyColors.grocyRed))
            .widgetAccentable()
    }
}

/// An event with a bar in its kind's color, its title and its time, the section or who it's assigned to.
private struct CalendarEventRow: View {
    let event: WidgetCalendarSummary.Event
    let showsTime: Bool
    var isOverdue: Bool = false

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(renderingMode == .fullColor ? event.color : Color.primary)
                .frame(width: 3)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: event.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: event.title))
        .accessibilityValue(accessibilityValue)
    }

    /// The time of a timed event, then the section or the assignee.
    private var subtitle: String? {
        var parts: [String] = []
        if showsTime, !event.isAllDay {
            parts.append(event.start.formatted(.dateTime.hour().minute().locale(WidgetSharedStore.locale)))
        }
        if let detail = event.detail, !detail.isEmpty {
            parts.append(detail)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityValue: Text {
        let kind = Text(event.kind.title)
        if isOverdue {
            return Text("\(kind), \(Text("Overdue"))")
        }
        if let subtitle {
            return Text("\(kind), \(Text(verbatim: subtitle))")
        }
        return kind
    }
}

/// The seven days from today, each with dots in the colors of its events' kinds.
private struct CalendarWeekStrip: View {
    let entry: CalendarWidgetEntry

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(spacing: 0) {
            ForEach(entry.week, id: \.self) { day in
                dayCell(day)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isToday = Calendar.current.isDate(day, inSameDayAs: entry.date)
        let events = entry.events(on: day)
        let colors = uniqueColors(of: events).prefix(3)
        return VStack(spacing: 3) {
            Text(day, format: .dateTime.weekday(.narrow))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(day, format: .dateTime.day())
                .font(.subheadline.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.white : .primary)
                .frame(width: 26, height: 26)
                .background {
                    if isToday {
                        Circle()
                            .fill(Color(.GrocyColors.grocyRed))
                            .widgetAccentable()
                    }
                }
            HStack(spacing: 2) {
                ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                    Circle()
                        .fill(renderingMode == .fullColor ? color : Color.primary)
                        .frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(Text("\(events.count) events"))
    }

    /// One color per kind of the day's events, in the order of the events.
    private func uniqueColors(of events: [WidgetCalendarSummary.Event]) -> [Color] {
        var seenKinds: Set<WidgetCalendarSummary.Kind> = []
        var colors: [Color] = []
        for event in events where seenKinds.insert(event.kind).inserted {
            colors.append(event.color)
        }
        return colors
    }
}

// MARK: - Widget

struct CalendarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSharedStore.calendarKind, intent: CalendarWidgetIntent.self, provider: CalendarWidgetProvider()) { entry in
            CalendarWidgetView(entry: entry)
                .grocyWidgetBackground()
        }
        .configurationDisplayName("Calendar")
        .description("Shows what's due and planned: products, chores, tasks, batteries and the meal plan.")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(iOS)
            [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
            [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

#Preview("Small", as: .systemSmall) {
    CalendarWidget()
} timeline: {
    CalendarWidgetEntry(date: .now, summary: .placeholder)
}

#Preview("Medium", as: .systemMedium) {
    CalendarWidget()
} timeline: {
    CalendarWidgetEntry(date: .now, summary: .placeholder)
    CalendarWidgetEntry(date: .now, summary: WidgetCalendarSummary(events: [], updated: .now))
}

#Preview("Large", as: .systemLarge) {
    CalendarWidget()
} timeline: {
    CalendarWidgetEntry(date: .now, summary: .placeholder)
    CalendarWidgetEntry(date: .now, summary: nil)
}
