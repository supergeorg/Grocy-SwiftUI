//
//  CalendarEventLink.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// Opens an event's own page, as the Grocy web calendar links each event: the product's stock entries, the chore,
/// task or battery, the planned recipe, or the meal plan's day. The destinations are registered by `CalendarView`.
struct CalendarEventLink<Label: View>: View {
    var event: CalendarEvent
    @ViewBuilder var label: () -> Label

    var body: some View {
        switch event.source {
        case .product(let productID):
            NavigationLink(value: StockEntriesDestination(productID: productID), label: label)
        case .task(let task):
            NavigationLink(value: DueDestination.task(task), label: label)
        case .chore(let choreID):
            NavigationLink(value: DueDestination.chore(choreID: choreID), label: label)
        case .battery(let batteryID):
            NavigationLink(value: DueDestination.battery(batteryID: batteryID), label: label)
        case .mealPlan(let entry, let recipe):
            if let recipe {
                NavigationLink(value: DueDestination.recipe(recipe), label: label)
            } else {
                NavigationLink(value: DueDestination.mealPlan(day: entry.day), label: label)
            }
        }
    }
}
