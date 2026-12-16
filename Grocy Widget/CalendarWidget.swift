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

    /// A day of the agenda with its events, all-day ones first, then by time.
    struct AgendaDay: Identifiable {
        let day: Date
        let events: [WidgetCalendarSummary.Event]

        var id: Date { day }
    }

    /// The calendar of the app's language, with the first day of the week set in Grocy.
    var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = WidgetSharedStore.locale
        if let firstWeekday = summary?.firstWeekday, (1...7).contains(firstWeekday) {
            calendar.firstWeekday = firstWeekday
        }
        return calendar
    }

    private var today: Date { calendar.startOfDay(for: date) }

    /// Everything not done yet that was due before today. The meal plan's past days aren't in the summary.
    var overdue: [WidgetCalendarSummary.Event] {
        (summary?.events ?? []).filter { $0.start < today }
    }

    func events(on day: Date) -> [WidgetCalendarSummary.Event] {
        (summary?.events ?? []).filter { calendar.isDate($0.start, inSameDayAs: day) }.sorted(by: Self.isOrderedBefore)
    }

    var todayEvents: [WidgetCalendarSummary.Event] {
        events(on: date)
    }

    /// Today and the coming days that have events, in order. Today is always there, so the agenda starts with it.
    var agenda: [AgendaDay] {
        let upcoming = (summary?.events ?? []).filter { $0.start >= today }
        let byDay = Dictionary(grouping: upcoming) { calendar.startOfDay(for: $0.start) }
        let days = Set(byDay.keys).union([today]).sorted()
        return days.map { AgendaDay(day: $0, events: (byDay[$0] ?? []).sorted(by: Self.isOrderedBefore)) }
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
            remaining -= max(events.count, 1)
            hidden += agendaDay.events.count - events.count
            shown.append(AgendaDay(day: agendaDay.day, events: events))
        }
        return (shown, hidden)
    }

    /// The weeks of this month, with `nil` for the days before the first and after the last.
    var monthWeeks: [[Date?]] {
        guard let month = calendar.dateInterval(of: .month, for: date),
            let dayCount = calendar.range(of: .day, in: .month, for: date)?.count
        else { return [] }
        let leadingDays = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: leadingDays)
        days += (0..<dayCount).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
        while days.count % 7 != 0 {
            days.append(nil)
        }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<($0 + 7)]) }
    }

    /// The very short weekday symbols, starting with the first day of the week.
    var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// The next event that isn't overdue: what's coming up.
    var nextEvent: WidgetCalendarSummary.Event? {
        agenda.flatMap(\.events).first { $0.isAllDay || $0.start >= date }
    }

    /// All-day events first, then by time, then by title.
    private static func isOrderedBefore(_ lhs: WidgetCalendarSummary.Event, _ rhs: WidgetCalendarSummary.Event) -> Bool {
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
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
        // The app reloads the timeline after each sync. The summary holds six weeks, so entries at the next midnights move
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
                    if entry.todayEvents.isEmpty {
                        Text("Nothing due today")
                    } else {
                        ForEach(entry.todayEvents.prefix(2)) { event in
                            Text(verbatim: event.title)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        #endif
        case .systemSmall:
            // Like the Calendar app's small widget: the date, then what's next.
            VStack(alignment: .leading, spacing: 4) {
                CalendarDateHeader(date: entry.date)
                    .fixedSize(horizontal: false, vertical: true)
                agendaList(maxEvents: 3, isCompact: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .systemMedium:
            // The month on the left, the coming days' events on the right.
            HStack(alignment: .top, spacing: 14) {
                CalendarMonthGrid(entry: entry, isCompact: true)
                    .frame(width: 128)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    overdueBadge
                    agendaList(maxEvents: 3, isCompact: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        default:
            // The month, then the coming days' events.
            VStack(alignment: .leading, spacing: 6) {
                CalendarMonthGrid(entry: entry, isCompact: false)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                overdueBadge
                agendaList(maxEvents: 6, isCompact: false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// For example "2 overdue", when products, chores, tasks or batteries are overdue. A calendar shows days from today on,
    /// so the overdue ones are counted here instead.
    @ViewBuilder
    private var overdueBadge: some View {
        let count = entry.overdue.count
        if count > 0 {
            Label {
                Text("\(count) overdue")
            } icon: {
                Image(systemName: MySymbols.overdue)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color(.GrocyColors.grocyRed))
            .widgetAccentable()
        }
    }

    /// The days from today with their events, each under a header with the day: as many events as fit, at most
    /// `maxEvents`, and "+ N more" for the others.
    private func agendaList(maxEvents: Int, isCompact: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            agendaContent(maxEvents: maxEvents, isCompact: isCompact)
            agendaContent(maxEvents: max(maxEvents - 1, 1), isCompact: isCompact)
            agendaContent(maxEvents: max(maxEvents - 2, 1), isCompact: isCompact)
            agendaContent(maxEvents: max(maxEvents - 3, 1), isCompact: isCompact)
            agendaContent(maxEvents: min(maxEvents, 2), isCompact: isCompact)
            agendaContent(maxEvents: 1, isCompact: isCompact)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func agendaContent(maxEvents: Int, isCompact: Bool) -> some View {
        let agenda = entry.agenda(maxEvents: maxEvents)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(agenda.days) { agendaDay in
                if !(isCompact && Calendar.current.isDateInToday(agendaDay.day)) {
                    dayHeader(agendaDay.day)
                        .padding(.top, agendaDay.id == agenda.days.first?.id ? 0 : 2)
                }
                if agendaDay.events.isEmpty {
                    Text(agenda.days.count == 1 ? "Nothing coming up" : "Nothing due today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(agendaDay.events) { event in
                    CalendarEventRow(event: event)
                }
            }
            if agenda.hiddenCount > 0 {
                Text("+ \(agenda.hiddenCount) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func dayHeader(_ day: Date) -> some View {
        Text(verbatim: dayText(day))
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(Calendar.current.isDateInToday(day) ? Color(.GrocyColors.grocyRed) : .secondary)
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

/// The weekday and the day's number, like the Calendar app's small widget.
private struct CalendarDateHeader: View {
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(date, format: .dateTime.weekday(.wide))
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Color(.GrocyColors.grocyRed))
                .widgetAccentable()
            Text(date, format: .dateTime.day())
                .font(.title.weight(.regular))
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(.isHeader)
    }
}

/// An event like in the Calendar app: a bar in its kind's color, the title, and the time or "All-day" with the section
/// or who it's assigned to.
private struct CalendarEventRow: View {
    let event: WidgetCalendarSummary.Event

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
                subtitle
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
        .padding(.trailing, 4)
        .background {
            if renderingMode == .fullColor {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(event.color.opacity(0.12))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: event.title))
        .accessibilityValue(Text("\(Text(event.kind.title)), \(subtitle)"))
    }

    /// The time, or "All-day", then the section or the assignee.
    private var subtitle: Text {
        let time =
            event.isAllDay
            ? Text("All-day") : Text(verbatim: event.start.formatted(.dateTime.hour().minute().locale(WidgetSharedStore.locale)))
        if let detail = event.detail, !detail.isEmpty {
            return Text("\(time) · \(Text(verbatim: detail))")
        }
        return time
    }
}

/// This month, like the Calendar app's month widget: today in a red circle, and dots in the colors of each day's kinds.
private struct CalendarMonthGrid: View {
    let entry: CalendarWidgetEntry
    let isCompact: Bool

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
            Text(entry.date, format: .dateTime.month(.wide).year())
                .font((isCompact ? Font.caption : .subheadline).weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Color(.GrocyColors.grocyRed))
                .widgetAccentable()
                .accessibilityAddTraits(.isHeader)
            Grid(horizontalSpacing: 0, verticalSpacing: isCompact ? 0 : 1) {
                GridRow {
                    ForEach(Array(entry.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(verbatim: symbol)
                            .font(.system(size: isCompact ? 8 : 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                ForEach(Array(entry.monthWeeks.enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            dayCell(day)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Date?) -> some View {
        if let day {
            let calendar = entry.calendar
            let isToday = calendar.isDate(day, inSameDayAs: entry.date)
            let isPast = day < calendar.startOfDay(for: entry.date)
            let events = isPast ? [] : entry.events(on: day)
            let size: CGFloat = isCompact ? 13 : 19
            let dotSize: CGFloat = isCompact ? 2 : 3.5
            Text(day, format: .dateTime.day())
                .font(.system(size: isCompact ? 9 : 12, weight: isToday ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.white : isPast ? Color.secondary : Color.primary)
                .frame(width: size, height: size)
                .background {
                    if isToday {
                        Circle()
                            .fill(Color(.GrocyColors.grocyRed))
                            .widgetAccentable()
                    }
                }
                // The dots sit just below the number, so the grid keeps its rows close.
                .overlay(alignment: .bottom) {
                    HStack(spacing: 1.5) {
                        ForEach(Array(uniqueColors(of: events).prefix(3).enumerated()), id: \.offset) { _, color in
                            Circle()
                                .fill(renderingMode == .fullColor ? color : Color.primary)
                                .frame(width: dotSize, height: dotSize)
                        }
                    }
                    .offset(y: dotSize + 0.5)
                }
                .padding(.bottom, dotSize)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
                .accessibilityValue(Text("\(events.count) events"))
        } else {
            Color.clear
                .frame(height: 1)
                .accessibilityHidden(true)
        }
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
