//
//  CalendarEventTests.swift
//  Grocy Mobile
//

import Foundation
import SwiftUI
import Testing

@testable import Grocy_Mobile

/// The calendar shows the same events as Grocy's web calendar (`CalendarService::GetEvents`).
@MainActor
@Suite("Calendar events")
struct CalendarEventTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func events(
        tasks: [GrocyTask] = [],
        chores: [Chore] = [],
        batteries: [Battery] = [],
        mealPlan: [MealPlanEntry] = [],
        sections: [MDMealPlanSection] = []
    ) -> [CalendarEvent] {
        CalendarEvent.events(
            stock: [],
            tasks: tasks,
            chores: chores,
            batteries: batteries,
            mealPlan: mealPlan,
            mealPlanSections: sections,
            recipes: [],
            mdProducts: [],
            users: [],
            systemConfig: nil,
            calendar: calendar
        )
    }

    @Test("Open tasks are all-day events on their due date; done tasks and tasks without a date aren't shown")
    func tasks() {
        let result = events(tasks: [
            GrocyTask(id: 1, name: "Open", dueDate: date(2026, 12, 3, 14)),
            GrocyTask(id: 2, name: "Done", dueDate: date(2026, 12, 3), done: true),
            GrocyTask(id: 3, name: "No date"),
        ])
        #expect(result.map(\.title) == ["Open"])
        #expect(result.first?.isAllDay == true)
        #expect(result.first?.start == date(2026, 12, 3))
    }

    @Test("Chores tracked by date are all-day, the others at their time; batteries at their time")
    func choresAndBatteries() {
        let result = events(
            chores: [
                Chore(id: 1, choreID: 1, choreName: "By date", nextEstimatedExecutionTime: date(2026, 12, 4, 23, 59), trackDateOnly: true),
                Chore(id: 2, choreID: 2, choreName: "At a time", nextEstimatedExecutionTime: date(2026, 12, 4, 9, 30)),
                Chore(id: 3, choreID: 3, choreName: "Unscheduled"),
            ],
            batteries: [Battery(id: 1, batteryID: 1, batteryName: "Remote", chargeIntervalDays: 30, nextEstimatedChargeTime: date(2026, 12, 4, 8))]
        )
        #expect(result.map(\.title) == ["By date", "Remote", "At a time"])
        #expect(result.map(\.isAllDay) == [true, false, false])
        #expect(result.first?.start == date(2026, 12, 4))
    }

    @Test("Meal plan entries are at their section's time, or all-day when it has none")
    func mealPlan() {
        let sections = [MDMealPlanSection(id: 1, name: "Breakfast", timeInfo: "07:30"), MDMealPlanSection(id: 2, name: "Snack")]
        let result = events(
            mealPlan: [
                MealPlanEntry(id: 1, day: date(2026, 12, 5), type: .note, note: "Pancakes", sectionID: 1),
                MealPlanEntry(id: 2, day: date(2026, 12, 5), type: .note, note: "Fruit", sectionID: 2),
            ],
            sections: sections
        )
        #expect(result.map(\.title) == ["Fruit", "Pancakes"])
        #expect(result.last?.start == date(2026, 12, 5, 7, 30))
        #expect(result.last?.isAllDay == false)
        #expect(result.last?.detail == "Breakfast")
        #expect(result.first?.isAllDay == true)
    }

    @Test("Events at the same time are sorted by kind, then by title")
    func sortedTies() {
        let day = date(2026, 12, 6)
        let result = events(
            tasks: [GrocyTask(id: 1, name: "B task", dueDate: day), GrocyTask(id: 2, name: "A task", dueDate: day)],
            chores: [Chore(id: 1, choreID: 1, choreName: "A chore", nextEstimatedExecutionTime: day, trackDateOnly: true)],
            mealPlan: [MealPlanEntry(id: 1, day: day, type: .note, note: "A meal")]
        )
        #expect(result.map(\.title) == ["A task", "B task", "A chore", "A meal"])
    }

    @Test("The kinds are ordered as they're listed")
    func kindOrder() {
        #expect(CalendarEventKind.allCases.map(\.sortIndex) == Array(CalendarEventKind.allCases.indices))
    }

    @Test("Section times are read as HH:mm")
    func timeOfDay() {
        let day = date(2026, 12, 5)
        #expect(CalendarEvent.timeOfDay(of: "18:05", on: day, calendar: calendar) == date(2026, 12, 5, 18, 5))
        #expect(CalendarEvent.timeOfDay(of: "", on: day, calendar: calendar) == nil)
        #expect(CalendarEvent.timeOfDay(of: "25:00", on: day, calendar: calendar) == nil)
    }

    @Test("Events at the same time are put side by side")
    func lanes() {
        let all = events(chores: [
            Chore(id: 1, choreID: 1, choreName: "A", nextEstimatedExecutionTime: date(2026, 12, 4, 9)),
            Chore(id: 2, choreID: 2, choreName: "B", nextEstimatedExecutionTime: date(2026, 12, 4, 9, 30)),
            Chore(id: 3, choreID: 3, choreName: "C", nextEstimatedExecutionTime: date(2026, 12, 4, 10)),
        ])
        let lanes = CalendarTimelineView.lanes(of: all)
        #expect(lanes["chore-1"] == 0)
        #expect(lanes["chore-2"] == 1)
        // A starts its hour at 9, so lane 0 is free again at 10.
        #expect(lanes["chore-3"] == 0)
    }

    @Test("The iCal feed is subscribed to as a webcal link")
    func subscriptionURL() throws {
        let feed = try #require(URL(string: "https://grocy.example.com/api/calendar/ical?secret=abc"))
        #expect(CalendarSharingLink.subscriptionURL(for: feed)?.absoluteString == "webcal://grocy.example.com/api/calendar/ical?secret=abc")
        let http = try #require(URL(string: "http://192.168.1.2:9283/api/calendar/ical?secret=abc"))
        #expect(CalendarSharingLink.subscriptionURL(for: http)?.absoluteString == "webcal://192.168.1.2:9283/api/calendar/ical?secret=abc")
        let other = try #require(URL(string: "ftp://example.com/feed"))
        #expect(CalendarSharingLink.subscriptionURL(for: other) == nil)
    }

    @Test("Grocy's hex colors are read and written")
    func hexColors() {
        #expect(Color(grocyHex: "#ff0000")?.grocyHex() == "#ff0000")
        #expect(Color(grocyHex: "#0f0")?.grocyHex() == "#00ff00")
        #expect(Color(grocyHex: "") == nil)
        #expect(Color(grocyHex: "blue") == nil)
    }

    @Test("Copied events link to the app's calendar and keep their event's id")
    func deviceCalendarEventLinks() throws {
        let url = try #require(DeviceCalendarStore.eventURL(for: "mealplan-13"))
        #expect(url.absoluteString == "grocy://calendar?event=mealplan-13")
        #expect(GrocyDeepLink(url: url) == .calendar)
        #expect(DeviceCalendarStore.eventID(in: url) == "mealplan-13")
        #expect(DeviceCalendarStore.eventID(in: try #require(URL(string: "grocy://tasks"))) == nil)
    }
}
