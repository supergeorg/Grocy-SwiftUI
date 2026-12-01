//
//  CalendarEventLink.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// The page an event opens, as the Grocy web calendar links each event: the product's stock entries, the chore, task
/// or battery, the planned recipe, or the meal plan's day.
enum CalendarEventDestination: Hashable {
    case product(productID: Int)
    case due(DueDestination)

    init(_ event: CalendarEvent) {
        switch event.source {
        case .product(let productID): self = .product(productID: productID)
        case .task(let task): self = .due(.task(task))
        case .chore(let choreID): self = .due(.chore(choreID: choreID))
        case .battery(let batteryID): self = .due(.battery(batteryID: batteryID))
        case .mealPlan(let entry, let recipe): self = .due(recipe.map { .recipe($0) } ?? .mealPlan(day: entry.day))
        }
    }
}

/// The event whose page `CalendarView` pushes. One object for the calendar's lifetime: a binding or a closure in the
/// environment can't be compared, so every update of the calendar would update every view below it, the pushed pages
/// included.
@Observable
final class CalendarEventOpener {
    var openedEvent: CalendarEventDestination? = nil
}

extension EnvironmentValues {
    /// Set by `CalendarView`.
    @Entry var calendarEventOpener: CalendarEventOpener? = nil
}

/// Opens an event's own page (`CalendarEventDestination`) through `CalendarView`.
///
/// A button that sets the calendar's opened event, not a value-based `NavigationLink`: on the Mac, links in the month
/// grid and the timelines (outside a list) didn't push anything.
struct CalendarEventLink<Label: View>: View {
    var event: CalendarEvent
    /// The event's actions (right click or long press), as on its row in the next up list.
    var menu: AnyView? = nil
    @ViewBuilder var label: () -> Label

    @Environment(\.calendarEventOpener) private var opener

    var body: some View {
        let button = Button {
            opener?.openedEvent = CalendarEventDestination(event)
        } label: {
            label()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)

        if let menu {
            button.contextMenu { menu }
        } else {
            button
        }
    }
}
