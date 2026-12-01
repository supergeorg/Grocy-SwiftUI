//
//  CalendarEventChip.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// An event as a small colored block, in the month grid and the timelines, like the Grocy web calendar's.
struct CalendarEventChip: View {
    var event: CalendarEvent
    var color: Color
    /// The time before the title, for timed events in the month grid.
    var showsTime: Bool = false
    /// Fills the height it's given (an hour of the timelines), with the title at the top; otherwise one line high.
    var fillsHeight: Bool = false

    var body: some View {
        Group {
            if showsTime, !event.isAllDay {
                Text("\(Text(event.start, format: .dateTime.hour().minute())) \(event.title)")
            } else {
                Text(event.title)
            }
        }
        .font(.caption2)
        .foregroundStyle(.primary)
        .lineLimit(fillsHeight ? nil : 1)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .padding(.leading, Sizes.calendarEventBarWidth + Spacing.xxSmall)
        // The colored edge, as high as the chip.
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: Sizes.calendarEventBarWidth / 2)
                .fill(color)
                .frame(width: Sizes.calendarEventBarWidth)
        }
        .padding(Spacing.hairline)
        .background(color.opacity(0.2), in: .rect(cornerRadius: Sizes.calendarEventCornerRadius))
        .contentShape(.rect(cornerRadius: Sizes.calendarEventCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(Text(event.kind.title)): \(event.title), \(event.timeText)"))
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
    CalendarEventChip(event: event, color: event.kind.defaultColor, showsTime: true, fillsHeight: true)
        .frame(width: Sizes.calendarMonthDayTitlesMinWidth, height: Sizes.calendarHourHeight)
}
