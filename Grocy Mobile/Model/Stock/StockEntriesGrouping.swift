//
//  StockEntriesGrouping.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 27.12.26.
//

import Foundation

/// What a product's stock entries are grouped by: the columns Grocy web's stock entries table can be grouped by, without
/// the product, as the page is always of one product.
nonisolated enum StockEntriesGrouping: Hashable, RawRepresentable {
    case none, dueDate, location, store, purchasedDate
    /// A userfield of the entries that's shown in tables, by its name.
    case userfield(String)

    private static let userfieldPrefix = "userfield-"

    init?(rawValue: String) {
        switch rawValue {
        case "none": self = .none
        case "dueDate": self = .dueDate
        case "location": self = .location
        case "store": self = .store
        case "purchasedDate": self = .purchasedDate
        default:
            guard rawValue.hasPrefix(Self.userfieldPrefix) else { return nil }
            self = .userfield(String(rawValue.dropFirst(Self.userfieldPrefix.count)))
        }
    }

    var rawValue: String {
        switch self {
        case .none: "none"
        case .dueDate: "dueDate"
        case .location: "location"
        case .store: "store"
        case .purchasedDate: "purchasedDate"
        case .userfield(let name): Self.userfieldPrefix + name
        }
    }
}

/// A group of a product's stock entries, a section of the list and the table.
struct StockEntriesGroup: Identifiable {
    /// What the group's entries share. Also the order of the groups: ascending like in Grocy web, the entries without a
    /// value last.
    nonisolated enum Key: Hashable {
        /// The entries aren't grouped.
        case all
        case date(Date)
        case name(String)
        case ungrouped
    }

    var id: Key
    var entries: StockEntries

    /// The entries grouped by `key`, in their order within each group.
    static func groups(of entries: StockEntries, by key: (StockEntry) -> Key) -> [StockEntriesGroup] {
        Dictionary(grouping: entries, by: key)
            .map { StockEntriesGroup(id: $0.key, entries: $0.value) }
            .sorted { lhs, rhs in
                switch (lhs.id, rhs.id) {
                case (.date(let a), .date(let b)): a < b
                case (.name(let a), .name(let b)): a.localizedStandardCompare(b) == .orderedAscending
                case (.ungrouped, _): false
                case (_, .ungrouped): true
                default: false
                }
            }
    }
}

nonisolated extension StockEntriesGroup.Key {
    /// By day, as Grocy stores these dates without a time.
    init(day: Date?) {
        self = day.map { .date(Calendar.current.startOfDay(for: $0)) } ?? .ungrouped
    }

    init(name: String?) {
        guard let name, !name.isEmpty else {
            self = .ungrouped
            return
        }
        self = .name(name)
    }
}
