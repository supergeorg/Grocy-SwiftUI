//
//  BackgroundSyncTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 25.12.26.
//

import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import Grocy_Mobile

/// Comparing the server's answers in the background, and what the main context and the views see of it.
@MainActor
@Suite("Background synchronization", .timeLimit(.minutes(1)))
final class BackgroundSyncTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let gate = StoreGate()
    private let background: BackgroundSynchronizer
    private let sync: SwiftDataSynchronizer
    private let directory: URL

    init() throws {
        // On disk, like the app's store: contexts share an in-memory store in a different way.
        directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let schema = Schema(Grocy_MobileApp.mainModelTypes)
        container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, url: directory.appending(component: "test.store"), cloudKitDatabase: .none)
        )
        context = container.mainContext
        context.autosaveEnabled = false
        background = BackgroundSynchronizer(container: container, gate: gate)
        sync = SwiftDataSynchronizer(modelContext: context)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func locations(_ names: [Int: String]) -> Data {
        let objects = names.sorted { $0.key < $1.key }.map {
            #"{"id": \#($0.key), "name": "\#($0.value)", "active": 1, "is_freezer": 0, "row_created_timestamp": "2026-12-01 10:00:00"}"#
        }
        return Data("[\(objects.joined(separator: ","))]".utf8)
    }

    private func stock(_ amounts: [Int: Double]) -> Data {
        let objects = amounts.sorted { $0.key < $1.key }.map {
            """
            {"amount": \($0.value), "amount_aggregated": \($0.value), "value": 0, "best_before_date": "2999-12-31",
             "amount_opened": 0, "amount_opened_aggregated": 0, "is_aggregated_amount": 0, "due_type": 1, "product_id": \($0.key)}
            """
        }
        return Data("[\(objects.joined(separator: ","))]".utf8)
    }

    /// Both halves of a sync, like `GrocyViewModel` does it.
    private func syncLocations(_ names: [Int: String]) async throws {
        if case .changed(let data, let removed) = try await background.compare(MDLocation.self, with: locations(names), generation: gate.generation) {
            try sync.apply(changed: JSONDecoder().decode([MDLocation].self, from: data), removed: removed)
        }
    }

    private func syncStock(_ amounts: [Int: Double]) async throws {
        if case .changed(let data, let removed) = try await background.compareStock(with: stock(amounts), generation: gate.generation) {
            try sync.applyStock(changed: JSONDecoder().decode([StockElement].self, from: data), removed: removed)
        }
    }

    private func storedNames() throws -> [String] {
        try context.fetch(FetchDescriptor<MDLocation>(sortBy: [SortDescriptor(\.id)])).map(\.name)
    }

    // MARK: - Collections

    @Test func anEmptyTableIsFilledInTheBackground() async throws {
        let result = try await background.compare(MDLocation.self, with: locations([1: "Fridge", 2: "Pantry"]), generation: gate.generation)
        #expect(result == .filled)
        #expect(!context.hasChanges)
        #expect(try storedNames() == ["Fridge", "Pantry"])
    }

    @Test func theSameAnswerChangesNothing() async throws {
        let data = locations([1: "Fridge", 2: "Pantry"])
        _ = try await background.compare(MDLocation.self, with: data, generation: gate.generation)
        #expect(try await background.compare(MDLocation.self, with: data, generation: gate.generation) == .unchanged)
    }

    @Test func onlyWhatDiffersReachesTheMainActor() async throws {
        try await syncLocations([1: "Fridge", 2: "Pantry", 3: "Cellar"])
        let cellar = try #require(try context.fetch(FetchDescriptor<MDLocation>(predicate: #Predicate { $0.id == 3 })).first).persistentModelID
        let result = try await background.compare(MDLocation.self, with: locations([1: "Fridge", 2: "Shelf", 4: "Garage"]), generation: gate.generation)
        guard case .changed(let data, let removed) = result else {
            Issue.record("Not reported as changed")
            return
        }
        #expect(try JSONDecoder().decode([MDLocation].self, from: data).map(\.id) == [2, 4])
        #expect(removed == [cellar])
    }

    @Test func aHeldObjectGetsTheNewValue() async throws {
        try await syncLocations([1: "Fridge", 2: "Pantry"])
        let held = try #require(try context.fetch(FetchDescriptor<MDLocation>(predicate: #Predicate { $0.id == 1 })).first)
        try await syncLocations([1: "Freezer", 3: "Cellar"])
        #expect(held.name == "Freezer")
        #expect(try storedNames() == ["Freezer", "Cellar"])
    }

    @Test func aLocalChangeIsComparedToo() async throws {
        try await syncLocations([1: "Fridge"])
        let location = try #require(try context.fetch(FetchDescriptor<MDLocation>()).first)
        // What a form does: it changes the stored object and saves it, before the server refuses the change.
        location.name = "Edited"
        #expect(sync.hasUnsavedChanges(of: MDLocation.self))
        #expect(!sync.hasUnsavedChanges(of: MDStore.self))
        try context.save()
        try await syncLocations([1: "Fridge"])
        #expect(try storedNames() == ["Fridge"])
    }

    @Test func anUnreadableAnswerIsAnError() async throws {
        await #expect(throws: APIError.self) {
            try await background.compare(MDLocation.self, with: Data("{}".utf8), generation: gate.generation)
        }
    }

    // MARK: - Logout

    @Test func nothingIsStoredForAnEarlierGeneration() async throws {
        let generation = gate.generation
        gate.startNewGeneration()
        await #expect(throws: CancellationError.self) {
            try await background.compare(MDLocation.self, with: locations([1: "Fridge"]), generation: generation)
        }
        await #expect(throws: CancellationError.self) {
            try await background.compareStock(with: stock([1: 1]), generation: generation)
        }
        #expect(try context.fetchCount(FetchDescriptor<MDLocation>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<StockElement>()) == 0)
    }

    @Test func aDeletionIncludesWhatTheBackgroundStored() async throws {
        try await syncLocations([1: "Fridge"])
        try context.delete(model: MDLocation.self)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<MDLocation>()) == 0)
    }

    // MARK: - Stock

    @Test func theStockIsStoredWithItsProducts() async throws {
        context.insert(MDProduct(id: 1, name: "Milk"))
        try context.save()
        try await syncStock([1: 2, 2: 1])
        let elements = try context.fetch(FetchDescriptor<StockElement>(sortBy: [SortDescriptor(\.productID)]))
        #expect(elements.map(\.product?.name) == ["Milk", nil])
        #expect(try await background.productIDsOfUnlinkedStock().isEmpty)
        #expect(try await background.compareStock(with: stock([1: 2, 2: 1]), generation: gate.generation) == .unchanged)

        // The product arrives later.
        context.insert(MDProduct(id: 2, name: "Bread"))
        try context.save()
        let unlinked = try await background.productIDsOfUnlinkedStock()
        #expect(unlinked == [2])
        try sync.linkStockElementsToProducts(productIDs: unlinked)
        #expect(elements.map(\.product?.name) == ["Milk", "Bread"])
    }

    @Test func aHeldStockElementSurvivesAChangeAndIsMarkedWhenItsGone() async throws {
        try await syncStock([1: 2, 2: 1])
        let elements = try context.fetch(FetchDescriptor<StockElement>(sortBy: [SortDescriptor(\.productID)]))
        try await syncStock([1: 5])
        #expect(!elements[0].isRemoved)
        #expect(elements[0].amount == 5)
        #expect(elements[1].isRemoved)
        // What an open page of the product still reads.
        #expect(elements[1].productID == 2)
        #expect(elements[1].amount == 1)
        #expect(elements[1].product == nil)
    }

    // MARK: - Views

    /// Records what a view's `@Query` shows.
    private struct Names: View {
        @Query(sort: \MDLocation.id) private var locations: [MDLocation]
        let record: ([String]) -> Void

        var body: some View {
            Text(verbatim: locations.map(\.name).joined(separator: ", "))
                .onChange(of: locations.map(\.name), initial: true) { _, names in record(names) }
        }
    }

    /// Shows a view in a window until the returned closure is called.
    private func show(_ view: some View) throws -> () -> Void {
        #if os(iOS)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: view)
            window.isHidden = false
            return { window.isHidden = true }
        #else
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.isReleasedWhenClosed = false
            window.orderFront(nil)
            return { window.close() }
        #endif
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition())
    }

    @Test func aSaveRightAfterTheFirstReadIsNotMissed() async throws {
        var counts: [Int] = []
        let read = { [container, context] in
            counts.append((try? context.fetchCount(FetchDescriptor<MDLocation>())) ?? -1)
            guard counts.count == 1 else { return }
            // Like a background save between the first read and the view's task.
            let other = ModelContext(container)
            other.insert(MDLocation(id: 1, name: "Fridge"))
            try? other.save()
        }
        let close = try show(Color.clear.onStoreChange(of: [MDLocation.self], perform: read).modelContainer(container))
        defer { close() }
        try await waitUntil { counts.last == 1 }
        // Read again only because of the save.
        try await Task.sleep(for: .milliseconds(400))
        #expect(counts == [0, 1])
    }

    @Test func aDeletionIsReportedBeforeTheNextDrawing() async throws {
        try await syncStock([1: 2, 2: 1])
        var shown: [StockElement] = []
        let read = { [context] in shown = (try? context.fetch(FetchDescriptor<StockElement>())) ?? [] }
        let close = try show(Color.clear.onStoreChange(of: [StockElement.self], perform: read).modelContainer(container))
        defer { close() }
        try await waitUntil { shown.count == 2 }
        try await Task.sleep(for: .milliseconds(300))
        let changed = try await background.compareStock(with: stock([1: 2]), generation: gate.generation)
        guard case .changed(_, let removed) = changed else {
            Issue.record("Nothing changed.")
            return
        }
        try sync.applyStock(changed: [], removed: removed)
        // Without a suspension since the deletion, so nothing could be drawn in between.
        #expect(shown.map(\.productID) == [1])
    }

    @Test func aVisibleListShowsEveryKindOfChange() async throws {
        var shown: [String] = []
        let view = Names { shown = $0 }.modelContainer(container)
        let close = try show(view)
        defer { close() }

        for names in [[1: "Fridge", 2: "Pantry"], [1: "Freezer", 2: "Pantry"], [1: "Freezer", 3: "Cellar"]] {
            try await syncLocations(names)
            let expected = names.sorted { $0.key < $1.key }.map(\.value)
            let deadline = ContinuousClock.now + .seconds(5)
            while shown != expected, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(shown == expected)
        }
    }
}
