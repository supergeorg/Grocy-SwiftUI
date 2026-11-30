//
//  CalendarEventRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

extension CalendarEvent {
    /// The time of the event, as the calendar shows it: "All-day", or the time of day.
    var timeText: Text {
        isAllDay ? Text("All-day") : Text(start, format: .dateTime.hour().minute())
    }
}

/// An event in a list (the selected day under the month grid, and the all-day events of the day view): its kind in its
/// color, its title, who it's assigned to or the meal plan section, and its time.
struct CalendarEventRowView: View {
    var event: CalendarEvent
    var color: Color

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: event.kind.icon)
                .foregroundStyle(color)
                .frame(width: Sizes.rowIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Text(event.title)
                    .foregroundStyle(.primary)
                HStack(spacing: Spacing.xxSmall) {
                    Text(event.kind.title)
                    if let detail = event.detail {
                        Text("·")
                            .accessibilityHidden(true)
                        Text(detail)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: Spacing.small)
            event.timeText
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview(traits: .previewData) {
    let event = CalendarEvent(
        id: "battery-1",
        kind: .battery,
        title: "Remote",
        detail: nil,
        start: Date(),
        isAllDay: false,
        source: .battery(batteryID: 1)
    )
    List {
        CalendarEventRowView(event: event, color: event.kind.defaultColor)
    }
}
