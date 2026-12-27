//
//  StockEntriesSort.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 27.12.26.
//

import Foundation

/// What a product's stock entries are sorted by, in the list and through the sort menu also in the Mac's table.
nonisolated enum StockEntriesSortCategory: String, Codable, Sendable {
    case dueDate, purchasedDate, amount, price, location, store
}

extension Array where Element == StockEntry {
    /// The entries sorted by `category`. Entries with the same value keep their order, entries without a value are last in
    /// both directions.
    func sorted(
        by category: StockEntriesSortCategory,
        order: SortOrder,
        locationNames: [Int: String],
        storeNames: [Int: String]
    ) -> StockEntries {
        switch category {
        case .dueDate: sorted(order: order, value: \.bestBeforeDate) { $0.compare($1) }
        case .purchasedDate: sorted(order: order, value: \.purchasedDate) { $0.compare($1) }
        case .amount: sorted(order: order, value: \.amount) { ComparableComparator().compare($0, $1) }
        // Grocy saves an unknown price as 0 or not at all.
        case .price: sorted(order: order, value: { $0.price.flatMap { $0 > 0 ? $0 : nil } }, compare: { ComparableComparator().compare($0, $1) })
        case .location: sorted(order: order, value: { $0.locationID.flatMap { locationNames[$0] } }, compare: { $0.localizedStandardCompare($1) })
        case .store: sorted(order: order, value: { $0.storeID.flatMap { storeNames[$0] } }, compare: { $0.localizedStandardCompare($1) })
        }
    }

    private func sorted<Value>(
        order: SortOrder,
        value: (StockEntry) -> Value?,
        compare: (Value, Value) -> ComparisonResult
    ) -> StockEntries {
        // Each value is looked up once, and the position keeps the order of equal ones.
        enumerated()
            .map { (offset: $0.offset, entry: $0.element, value: value($0.element)) }
            .sorted { lhs, rhs in
                guard let lhsValue = lhs.value, let rhsValue = rhs.value else {
                    return lhs.value == nil && rhs.value == nil ? lhs.offset < rhs.offset : lhs.value != nil
                }
                return switch compare(lhsValue, rhsValue) {
                case .orderedSame: lhs.offset < rhs.offset
                case .orderedAscending: order == .forward
                case .orderedDescending: order == .reverse
                }
            }
            .map(\.entry)
    }
}
