//
//  DeviceCalendarStore.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import EventKit
import Foundation
import Observation

nonisolated enum DeviceCalendarError: LocalizedError, Equatable {
    case accessDenied
    case accessRestricted
    case noCalendarSource

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return String(localized: "Grocy Mobile doesn't have access to Calendar.")
        case .accessRestricted:
            return String(localized: "This device doesn't allow access to Calendar.")
        case .noCalendarSource:
            return String(localized: "There's no account in Calendar that can hold a new calendar.")
        }
    }
}

/// Copies the Grocy calendar's events into a calendar of its own on the device ("Grocy"), with EventKit: the
/// alternative to subscribing to Grocy's iCal feed. The copy is updated while the app runs (whenever the calendar's
/// events change), not by the system.
///
/// Each copied event links to the app's calendar (`grocy://calendar?event=<id>`), and the link carries its Grocy calendar
/// event's id, so an update changes, adds and removes only what changed. The calendar is linked by its identifier, so renaming it in Calendar keeps the link.
@Observable
final class DeviceCalendarStore {
    static let shared = DeviceCalendarStore()

    private static let calendarIdentifierKey = "deviceCalendarIdentifier"
    private static let lastCopyKey = "deviceCalendarLastCopy"

    /// The app's one event store (EventKit objects belong to the store that loaded them).
    @ObservationIgnored private var ekStore: EKEventStore { ReminderStore.shared.ekStore }
    @ObservationIgnored private let defaults: UserDefaults

    /// The identifier of the copy's calendar on the device.
    private(set) var calendarIdentifier: String? {
        didSet { defaults.set(calendarIdentifier, forKey: Self.calendarIdentifierKey) }
    }
    /// The end of the last successful copy.
    private(set) var lastCopy: Date? {
        didSet { defaults.set(lastCopy, forKey: Self.lastCopyKey) }
    }
    private(set) var isCopying: Bool = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.calendarIdentifier = defaults.string(forKey: Self.calendarIdentifierKey)
        self.lastCopy = defaults.object(forKey: Self.lastCopyKey) as? Date
    }

    /// The events are copied to the device and kept up to date.
    var isLinked: Bool { calendarIdentifier != nil }

    private var hasFullAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Asks for full access to Calendar when the user hasn't decided yet: write-only access can't add a calendar.
    private func requestAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return
        case .notDetermined:
            guard try await ekStore.requestFullAccessToEvents() else { throw DeviceCalendarError.accessDenied }
        case .restricted:
            throw DeviceCalendarError.accessRestricted
        default:
            throw DeviceCalendarError.accessDenied
        }
    }

    // MARK: - Calendar

    private func linkedCalendar() -> EKCalendar? {
        calendarIdentifier.flatMap { ekStore.calendar(withIdentifier: $0) }
    }

    private func makeCalendar() throws -> EKCalendar {
        let calendar = EKCalendar(for: .event, eventStore: ekStore)
        calendar.title = "Grocy"
        // The account new events go to (usually iCloud), so the calendar shows up on the user's other devices.
        guard let source = ekStore.defaultCalendarForNewEvents?.source ?? ekStore.sources.first(where: { $0.sourceType == .local }) else {
            throw DeviceCalendarError.noCalendarSource
        }
        calendar.source = source
        try ekStore.saveCalendar(calendar, commit: true)
        calendarIdentifier = calendar.calendarIdentifier
        GrocyLogger.info("Created the calendar \"Grocy\" on the device.")
        return calendar
    }

    // MARK: - Copying

    /// Copies the events into the device's Grocy calendar, adding the calendar first if needed. Without
    /// `requestAccess`, nothing happens unless the app already has access (an automatic update).
    func copy(_ events: [CalendarEvent], requestAccess shouldRequestAccess: Bool) async throws {
        if shouldRequestAccess {
            try await requestAccess()
        } else if !hasFullAccess {
            return
        }
        guard !isCopying else { return }
        isCopying = true
        defer { isCopying = false }

        let calendar = try linkedCalendar() ?? makeCalendar()
        // EventKit searches at most four years at once: the past year and the coming three, as Grocy plans ahead.
        let now = Date()
        let start = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let end = Calendar.current.date(byAdding: .day, value: 365 * 3, to: now) ?? now
        let existing = ekStore.events(matching: ekStore.predicateForEvents(withStart: start, end: end, calendars: [calendar]))
        var existingByID: [String: EKEvent] = [:]
        for event in existing {
            if let id = Self.eventID(of: event), existingByID[id] == nil {
                existingByID[id] = event
            } else {
                // Not one of the copied events (or a duplicate): the calendar holds only the copy.
                try ekStore.remove(event, span: .thisEvent, commit: false)
            }
        }

        var changes = 0
        for event in events where event.start >= start && event.start < end {
            let ekEvent = existingByID.removeValue(forKey: event.id) ?? EKEvent(eventStore: ekStore)
            if apply(event, to: ekEvent, calendar: calendar) {
                try ekStore.save(ekEvent, span: .thisEvent, commit: false)
                changes += 1
            }
        }
        for event in existingByID.values {
            try ekStore.remove(event, span: .thisEvent, commit: false)
            changes += 1
        }
        try ekStore.commit()
        lastCopy = Date()
        GrocyLogger.info("Copying the calendar to the device was successful (\(changes) changes).")
    }

    /// Stops updating the copy and removes the device's Grocy calendar with its events.
    func removeCopy() throws {
        if hasFullAccess, let calendar = linkedCalendar() {
            try ekStore.removeCalendar(calendar, commit: true)
        }
        calendarIdentifier = nil
        lastCopy = nil
        GrocyLogger.info("Removed the calendar \"Grocy\" from the device.")
    }

    /// Sets an event's fields from the Grocy event; true if anything changed.
    private func apply(_ event: CalendarEvent, to ekEvent: EKEvent, calendar: EKCalendar) -> Bool {
        let url = Self.eventURL(for: event.id)
        // An event without an end takes an hour, as in the Grocy web calendar.
        let endDate = event.isAllDay ? event.start : event.start.addingTimeInterval(60 * 60)
        let unchanged =
            ekEvent.calendar?.calendarIdentifier == calendar.calendarIdentifier
            && ekEvent.title == event.title
            && ekEvent.notes == event.detail
            && ekEvent.isAllDay == event.isAllDay
            && ekEvent.startDate == event.start
            // EventKit moves an all-day event's end to the end of its day.
            && (event.isAllDay || ekEvent.endDate == endDate)
            && ekEvent.url == url
        guard !unchanged else { return false }
        ekEvent.calendar = calendar
        ekEvent.title = event.title
        ekEvent.notes = event.detail
        ekEvent.isAllDay = event.isAllDay
        ekEvent.startDate = event.start
        ekEvent.endDate = endDate
        ekEvent.url = url
        return true
    }

    private static func eventID(of event: EKEvent) -> String? {
        event.url.flatMap(eventID(in:))
    }

    /// The link of a copied event: it opens the app's calendar (`GrocyDeepLink.calendar`) and names the event.
    nonisolated static func eventURL(for eventID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "grocy"
        components.host = "calendar"
        components.queryItems = [URLQueryItem(name: "event", value: eventID)]
        return components.url
    }

    /// The Grocy calendar event's id in a copied event's link.
    nonisolated static func eventID(in url: URL) -> String? {
        guard url.scheme == "grocy", url.host == "calendar" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "event" })?.value
    }
}
