//
//  MealPlanWidget.swift
//  Grocy Widget
//
//  Created by Georg Meißner on 15.12.26.
//

import SwiftUI
import WidgetKit

// MARK: - Timeline

struct MealPlanTimelineEntry: TimelineEntry {
    let date: Date
    /// `nil` when the app hasn't written the meal plan yet.
    let summary: WidgetMealPlanSummary?
    let showsDone: Bool

    func entries(on day: Date) -> [WidgetMealPlanSummary.Entry] {
        (summary?.entries(on: day) ?? []).filter { showsDone || !$0.done }
    }

    var today: [WidgetMealPlanSummary.Entry] {
        entries(on: date)
    }

    var tomorrow: [WidgetMealPlanSummary.Entry] {
        entries(on: Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date)
    }
}

struct MealPlanProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MealPlanTimelineEntry {
        MealPlanTimelineEntry(date: Date(), summary: .placeholder, showsDone: true)
    }

    func snapshot(for configuration: MealPlanWidgetIntent, in context: Context) async -> MealPlanTimelineEntry {
        let summary = load() ?? (context.isPreview ? .placeholder : nil)
        return MealPlanTimelineEntry(date: Date(), summary: summary, showsDone: configuration.showsDone)
    }

    func timeline(for configuration: MealPlanWidgetIntent, in context: Context) async -> Timeline<MealPlanTimelineEntry> {
        // The app reloads the timeline after each meal plan sync. The summary holds the coming days, so entries at the next
        // midnights move the widget on to the next day without the app.
        let summary = load()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let midnights = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let entries = ([Date()] + midnights).map { MealPlanTimelineEntry(date: $0, summary: summary, showsDone: configuration.showsDone) }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func load() -> WidgetMealPlanSummary? {
        WidgetSharedStore.load(WidgetMealPlanSummary.self, forKey: WidgetSharedStore.mealPlanKey)
    }
}

extension WidgetMealPlanSummary {
    static var placeholder: WidgetMealPlanSummary {
        let today = Calendar.current.startOfDay(for: .now)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        return WidgetMealPlanSummary(
            entries: [
                .init(
                    id: 1,
                    day: today,
                    title: String(localized: "Porridge"),
                    section: String(localized: "Breakfast"),
                    sectionOrder: 1,
                    isRecipe: true,
                    done: true
                ),
                .init(
                    id: 2,
                    day: today,
                    title: String(localized: "Tomato soup"),
                    section: String(localized: "Lunch"),
                    sectionOrder: 2,
                    isRecipe: true,
                    done: false
                ),
                .init(id: 3, day: today, title: String(localized: "Pizza"), section: String(localized: "Dinner"), sectionOrder: 3, isRecipe: true, done: false),
                .init(
                    id: 4,
                    day: tomorrow,
                    title: String(localized: "Pancakes"),
                    section: String(localized: "Breakfast"),
                    sectionOrder: 1,
                    isRecipe: true,
                    done: false
                ),
                .init(
                    id: 5,
                    day: tomorrow,
                    title: String(localized: "Lasagna"),
                    section: String(localized: "Dinner"),
                    sectionOrder: 3,
                    isRecipe: true,
                    done: false
                ),
            ],
            updated: .now
        )
    }
}

// MARK: - Views

extension WidgetMealPlanSummary {
    /// The meal plan's color: the one chosen in Grocy, else the calendar's blue.
    var color: Color {
        colorHex.flatMap(Color.init(grocyHex:)) ?? Color(.GrocyColors.grocyBlue)
    }
}

struct MealPlanWidgetView: View {
    let entry: MealPlanTimelineEntry
    @Environment(\.widgetFamily) private var widgetFamily

    private var tint: Color {
        entry.summary?.color ?? Color(.GrocyColors.grocyBlue)
    }

    var body: some View {
        Group {
            if entry.summary == nil {
                WidgetNoDataView()
            } else {
                content
            }
        }
        .widgetURL(WidgetDeepLink.mealPlan)
        .environment(\.locale, WidgetSharedStore.locale)
    }

    /// The next meal of today that isn't done, else the first.
    private var nextMeal: WidgetMealPlanSummary.Entry? {
        entry.today.first { !$0.done } ?? entry.today.first
    }

    @ViewBuilder
    private var content: some View {
        switch widgetFamily {
        #if os(iOS)
            case .accessoryInline:
                Label {
                    if let nextMeal {
                        Text(verbatim: nextMeal.title)
                    } else {
                        Text("Nothing planned")
                    }
                } icon: {
                    Image(systemName: MySymbols.mealPlan)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label("Today", systemImage: MySymbols.mealPlan)
                        .font(.headline)
                        .widgetAccentable()
                    if entry.today.isEmpty {
                        Text("Nothing planned")
                    } else {
                        ForEach(entry.today.prefix(2)) { mealPlanEntry in
                            Text(verbatim: mealPlanEntry.title)
                                .strikethrough(mealPlanEntry.done)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        #endif
        case .systemSmall:
            VStack(alignment: .leading, spacing: 4) {
                MealPlanDayHeader(title: "Today", date: entry.date, tint: tint, showsDate: false)
                Spacer(minLength: 0)
                if let nextMeal {
                    nextMealHero(nextMeal)
                } else {
                    emptyDay
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                daySection(title: "Today", date: entry.date, entries: entry.today, maxEntries: 4)
                daySection(
                    title: "Tomorrow",
                    date: Calendar.current.date(byAdding: .day, value: 1, to: entry.date) ?? entry.date,
                    entries: entry.tomorrow,
                    maxEntries: 3
                )
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                MealPlanDayHeader(title: "Today", date: entry.date, tint: tint, showsDate: true)
                if entry.today.isEmpty {
                    emptyDay
                } else {
                    entryGrid(entry.today, maxEntries: 4)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The small widget: the next meal, large.
    private func nextMealHero(_ meal: WidgetMealPlanSummary.Entry) -> some View {
        let remaining = entry.today.count - 1
        return VStack(alignment: .leading, spacing: 2) {
            if !meal.section.isEmpty {
                Text(verbatim: meal.section)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(tint)
                    .widgetAccentable()
            }
            Text(verbatim: meal.title)
                .font(.title3.weight(.bold))
                .strikethrough(meal.done)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            if remaining > 0 {
                Text("+ \(remaining) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var emptyDay: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: MySymbols.mealPlan)
                .font(.title2)
                .foregroundStyle(tint.opacity(0.6))
                .widgetAccentable()
                .accessibilityHidden(true)
            Text("Nothing planned")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func daySection(title: LocalizedStringKey, date: Date, entries: [WidgetMealPlanSummary.Entry], maxEntries: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MealPlanDayHeader(title: title, date: date, tint: tint, showsDate: true)
            if entries.isEmpty {
                Text("Nothing planned")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                entryGrid(entries, maxEntries: maxEntries)
            }
        }
    }

    /// The entries as tiles in two columns, each with its section and a bar in the meal plan's color.
    private func entryGrid(_ entries: [WidgetMealPlanSummary.Entry], maxEntries: Int) -> some View {
        let shown = Array(entries.prefix(maxEntries))
        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
        return VStack(alignment: .leading, spacing: 4) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(shown) { mealPlanEntry in
                    MealPlanWidgetTile(entry: mealPlanEntry, tint: tint)
                }
            }
            if entries.count > shown.count {
                Text("+ \(entries.count - shown.count) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// "Today" with the date and the meal plan's symbol in its color.
private struct MealPlanDayHeader: View {
    let title: LocalizedStringKey
    let date: Date
    let tint: Color
    let showsDate: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: MySymbols.mealPlan)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(tint, in: Circle())
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Spacer(minLength: 4)
            if showsDate {
                Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A meal plan entry as a tile: the section above the title, on a light background in the meal plan's color.
/// Done entries are struck through, with a check mark.
private struct MealPlanWidgetTile: View {
    let entry: WidgetMealPlanSummary.Entry
    let tint: Color

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Capsule()
                .fill(renderingMode == .fullColor ? tint : Color.primary)
                .frame(width: 3)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                if !entry.section.isEmpty {
                    Text(verbatim: entry.section)
                        .font(.caption2.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(verbatim: entry.title)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(entry.done)
                    .foregroundStyle(entry.done ? .secondary : .primary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if entry.done {
                Image(systemName: MySymbols.widgetCheckedOff)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(renderingMode == .fullColor ? 0.12 : 0), in: ContainerRelativeShape())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: entry.section.isEmpty ? entry.title : "\(entry.section), \(entry.title)"))
        .accessibilityValue(entry.done ? Text("Done") : Text(verbatim: ""))
    }
}

// MARK: - Widget

struct MealPlanWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSharedStore.mealPlanKind, intent: MealPlanWidgetIntent.self, provider: MealPlanProvider()) { entry in
            MealPlanWidgetView(entry: entry)
                .grocyWidgetBackground()
        }
        .configurationDisplayName("Meal plan")
        .description("Shows what's planned for today.")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(iOS)
            [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline]
        #else
            [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

#Preview("Small", as: .systemSmall) {
    MealPlanWidget()
} timeline: {
    MealPlanTimelineEntry(date: .now, summary: .placeholder, showsDone: true)
}

#Preview("Medium", as: .systemMedium) {
    MealPlanWidget()
} timeline: {
    MealPlanTimelineEntry(date: .now, summary: .placeholder, showsDone: true)
    MealPlanTimelineEntry(date: .now, summary: WidgetMealPlanSummary(entries: [], updated: .now), showsDone: true)
}

#Preview("Large", as: .systemLarge) {
    MealPlanWidget()
} timeline: {
    MealPlanTimelineEntry(date: .now, summary: .placeholder, showsDone: false)
    MealPlanTimelineEntry(date: .now, summary: nil, showsDone: true)
}
