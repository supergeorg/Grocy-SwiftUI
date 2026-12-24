//
//  QueryResultsTests.swift
//  Grocy Mobile
//

import SwiftData
import SwiftUI
import Testing

@testable import Grocy_Mobile

#if os(iOS)
    /// Lists that fetched with `modelContext.fetch` in their body, which isn't observed, stayed empty after a sync.
    @MainActor
    @Suite("Query results")
    struct QueryResultsTests {
        /// Collects what the view was last drawn with.
        private final class Recorder {
            var names: [String] = []

            func text(for stores: MDStores) -> Text {
                names = stores.map(\.name)
                return Text(verbatim: names.joined())
            }
        }

        @Test("Follows saved changes without another reason to redraw")
        func followsSaves() async throws {
            let container = try ModelContainer(for: MDStore.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
            let context = container.mainContext
            context.insert(MDStore(id: 1, name: "Bakery"))
            context.insert(MDStore(id: 2, name: "Hidden"))
            try context.save()

            let recorder = Recorder()
            let descriptor = FetchDescriptor<MDStore>(predicate: #Predicate { $0.name != "Hidden" }, sortBy: [SortDescriptor(\.name)])
            let view = QueryResults(descriptor) { stores in
                recorder.text(for: stores)
            }
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: view.modelContainer(container))
            window.isHidden = false
            defer { window.isHidden = true }

            await wait { recorder.names == ["Bakery"] }
            #expect(recorder.names == ["Bakery"])

            context.insert(MDStore(id: 3, name: "Market"))
            try context.save()
            await wait { recorder.names == ["Bakery", "Market"] }
            #expect(recorder.names == ["Bakery", "Market"])
        }

        private func wait(until condition: () -> Bool) async {
            let deadline = ContinuousClock.now + .seconds(10)
            while !condition(), ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }
#endif
