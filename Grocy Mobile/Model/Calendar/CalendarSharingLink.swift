//
//  CalendarSharingLink.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation

/// The answer of `/calendar/ical/sharing-link`: the public URL of the calendar's iCal feed, with a secret.
struct CalendarSharingLink: Codable, Equatable {
    let url: String

    /// The feed as a `webcal://` link, which Calendar (iOS and macOS) opens as a new subscription.
    /// Nil for anything that isn't an http(s) URL.
    nonisolated static func subscriptionURL(for feedURL: URL) -> URL? {
        guard var components = URLComponents(url: feedURL, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else { return nil }
        // `webcal` only marks the link as a calendar to subscribe to; the feed itself is still fetched over http(s).
        components.scheme = "webcal"
        return components.url
    }
}
