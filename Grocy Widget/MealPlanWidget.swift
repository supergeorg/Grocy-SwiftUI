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

struct MealPlanWidgetView: View {
    let entry: MealPlanTimelineEntry
    @Environment(\.widgetFamily) private var widgetFamily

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

    @ViewBuilder
    private var content: some View {
        switch widgetFamily {
        #if os(iOS)
            case .accessoryInline:
                Label {
                    if let first = entry.today.first(where: { !$0.done }) ?? entry.today.first {
                        Text(verbatim: first.title)
                    } else {
                        Text("Nothing planned")
                    }
                } icon: {
                    Image(systemName: MySymbols.mealPlan)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Today")
                        .font(.headline)
                        .widgetAccentable()
                    if entry.today.isEmpty {
                        Text("Nothing planned")
                    } else {
                        ForEach(entry.today.prefix(2)) { mealPlanEntry in
                            Text(verbatim: mealPlanEntry.title)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        #endif
        case .systemLarge:
            VStack(alignment: .leading, spacing: 8) {
                WidgetHeaderView(title: Text("Meal plan"), systemImage: MySymbols.mealPlan)
                daySection(title: "Today", entries: entry.today, maxEntries: 5)
                daySection(title: "Tomorrow", entries: entry.tomorrow, maxEntries: 4)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        default:
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeaderView(title: Text("Today"), systemImage: MySymbols.mealPlan)
                if entry.today.isEmpty {
                    WidgetMessageView(systemImage: MySymbols.mealPlan, title: "Nothing planned")
                } else {
                    entryList(entry.today, maxEntries: widgetFamily == .systemSmall ? 3 : 4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func daySection(title: LocalizedStringKey, entries: [WidgetMealPlanSummary.Entry], maxEntries: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if entries.isEmpty {
                Text("Nothing planned")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                entryList(entries, maxEntries: maxEntries)
            }
        }
    }

    private func entryList(_ entries: [WidgetMealPlanSummary.Entry], maxEntries: Int) -> some View {
        let shown = entries.prefix(maxEntries)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { mealPlanEntry in
                MealPlanWidgetRow(entry: mealPlanEntry, showsSection: widgetFamily != .systemSmall)
            }
            if entries.count > shown.count {
                Text("+ \(entries.count - shown.count) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// An entry with its section, for example "Dinner  Pizza". Done entries are struck through.
private struct MealPlanWidgetRow: View {
    let entry: WidgetMealPlanSummary.Entry
    let showsSection: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if showsSection, !entry.section.isEmpty {
                Text(verbatim: entry.section)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(verbatim: entry.title)
                .font(.subheadline)
                .strikethrough(entry.done)
                .foregroundStyle(entry.done ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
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
