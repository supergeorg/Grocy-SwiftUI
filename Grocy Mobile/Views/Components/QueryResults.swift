//
//  QueryResults.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 24.12.26.
//

import SwiftData
import SwiftUI

/// Shows the results of a fetch descriptor that depends on the view's state (a search, filters), and follows every save.
///
/// `modelContext.fetch` in a view's body isn't observed: the view keeps what it fetched when it was last drawn, so a list
/// can stay empty after a sync. Small types are queried completely (`@Query`) and filtered in the view; this is for types
/// with many objects, like the journals, where only the matching ones should be fetched.
///
/// Use it inside a view that takes plain values, not as the root of a pushed page (see `StockEntriesDestinationView`).
struct QueryResults<Model: PersistentModel, Content: View>: View {
    @Query private var results: [Model]
    private let content: ([Model]) -> Content

    init(_ descriptor: FetchDescriptor<Model>, @ViewBuilder content: @escaping ([Model]) -> Content) {
        _results = Query(descriptor)
        self.content = content
    }

    var body: some View {
        content(results)
    }
}

extension FetchDescriptor {
    /// At most one object: whether there are any at all, without fetching the others.
    static var any: FetchDescriptor<T> {
        var descriptor = FetchDescriptor<T>()
        descriptor.fetchLimit = 1
        return descriptor
    }
}

#Preview(traits: .previewData) {
    List {
        QueryResults(FetchDescriptor<MDStore>(sortBy: [SortDescriptor(\.name)])) { stores in
            ForEach(stores) { store in
                Text(store.name)
            }
        }
    }
}
