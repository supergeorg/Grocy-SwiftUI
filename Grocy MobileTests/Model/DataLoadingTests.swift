//
//  DataLoadingTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 24.12.26.
//

import Foundation
import SwiftData
import Testing

@testable import Grocy_Mobile

/// What `requestData` loads, checked against a fake server and a store on disk. Another view model on the same store stands
/// for the next launch of the app.
@MainActor
@Suite("Loading data", .serialized, .timeLimit(.minutes(1)))
final class DataLoadingTests {
    private let server: FakeGrocyServer
    private let directory: URL
    private let profileContainer: ModelContainer
    private var storeURL: URL { directory.appending(component: "test.store") }

    init() async throws {
        server = try await FakeGrocyServer()
        directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        profileContainer = try ModelContainer(
            for: Schema([ServerProfile.self, LoginCustomHeader.self]),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func launch(apiKey: String = "key") async throws -> GrocyViewModel {
        let schema = Schema(Grocy_MobileApp.mainModelTypes)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none))
        let grocyVM = GrocyViewModel(modelContext: container.mainContext, profileModelContext: profileContainer.mainContext)
        try await grocyVM.checkServer(baseURL: server.url, apiKey: apiKey, isDemoMode: false)
        server.resetRequests()
        return grocyVM
    }

    private let objects: [ObjectEntities] = [.locations, .products, .quantity_units]
    private let additionalObjects: [AdditionalEntities] = [.stock, .volatileStock, .user_settings, .users]

    // MARK: - Remembering

    @Test func nextLaunchLoadsNothingThatIsUnchanged() async throws {
        let first = try await launch()
        await first.requestData(objects: objects, additionalObjects: additionalObjects)
        #expect(server.loads.count == 7)

        let second = try await launch()
        await second.requestData(objects: objects, additionalObjects: additionalObjects)
        #expect(server.loads.isEmpty)
        #expect(try second.modelContext.fetchCount(FetchDescriptor<MDLocation>()) > 0)
        // What is read from memory is there without a load.
        #expect(second.userSettings != nil)
        #expect(second.volatileStock != nil)
        #expect(!second.users.isEmpty)
    }

    @Test func nextLaunchLoadsWhatChanged() async throws {
        await (try await launch()).requestData(objects: objects)
        server.changedTime = "2026-12-24 11:00:00"
        await (try await launch()).requestData(objects: objects)
        #expect(server.loads.count == objects.count)
    }

    @Test func whatIsOnlyInMemoryAndTheConfigurationLoadAtEveryLaunch() async throws {
        let memoryObjects: [ObjectEntities] = [.userfields, .userentities, .userobjects, .products_last_purchased, .products_average_price]
        let memoryAdditional: [AdditionalEntities] = [.current_user, .system_config]
        await (try await launch()).requestData(objects: memoryObjects, additionalObjects: memoryAdditional)
        let second = try await launch()
        await second.requestData(objects: memoryObjects, additionalObjects: memoryAdditional)
        #expect(server.loads.count == 7)
        // Once per launch.
        await second.requestData(objects: memoryObjects, additionalObjects: memoryAdditional)
        #expect(server.loads.count == 7)
    }

    @Test func anotherUserLoadsEverything() async throws {
        await (try await launch()).requestData(objects: objects)
        await (try await launch(apiKey: "another key")).requestData(objects: objects)
        #expect(server.loads.count == objects.count)
        // The first user's loads are gone too: the store has the other user's data now.
        await (try await launch()).requestData(objects: objects)
        #expect(server.loads.count == objects.count)
    }

    @Test func deletedCacheLoadsEverything() async throws {
        let first = try await launch()
        await first.requestData(objects: objects)
        first.deleteAllCachedData()
        await (try await launch()).requestData(objects: objects)
        #expect(server.loads.count == objects.count)
    }

    @Test func aLoadThatMayMissAWriteIsRepeatedByTheNextLaunch() async throws {
        // The last write was in this very second, so another one could follow without a new timestamp.
        server.localTime = server.changedTime
        await (try await launch()).requestData(objects: [.locations])
        server.localTime = "2026-12-24 12:00:00"
        await (try await launch()).requestData(objects: [.locations])
        #expect(server.loads == ["/objects/locations"])
        await (try await launch()).requestData(objects: [.locations])
        #expect(server.loads.isEmpty)
    }

    @Test func whatDependsOnTheDateLoadsAgainTheNextDay() async throws {
        let dated: [AdditionalEntities] = [.volatileStock, .chores, .batteries, .recipeFulfillments]
        await (try await launch()).requestData(objects: [.locations, .recipes_pos_resolved], additionalObjects: dated)
        server.localTime = "2026-12-25 00:00:01"
        await (try await launch()).requestData(objects: [.locations, .recipes_pos_resolved], additionalObjects: dated)
        #expect(server.loads.count == 5)
        #expect(!server.loads.contains("/objects/locations"))
    }

    @Test func aFailedLoadIsNotRemembered() async throws {
        server.failingPaths = ["/objects/products"]
        let first = try await launch()
        await first.requestData(objects: objects)
        #expect(first.failedToLoadObjects == [.products])
        #expect(first.failedToLoadErrors.count == 1)
        server.failingPaths = []
        let second = try await launch()
        await second.requestData(objects: objects)
        #expect(server.loads == ["/objects/products"])
        #expect(second.failedToLoadObjects.isEmpty)
    }

    @Test func refreshingLoadsWhatAnEarlierLaunchLoaded() async throws {
        await (try await launch()).requestData(objects: objects)
        let second = try await launch()
        await second.requestData(objects: objects)
        #expect(server.loads.isEmpty)
        await second.refresh { await second.requestData(objects: self.objects) }
        #expect(server.loads.count == objects.count)
        // This launch loaded it itself now, so the timestamp is enough.
        await second.refresh { await second.requestData(objects: self.objects) }
        #expect(server.loads.count == objects.count)
    }

    // MARK: - Several at once

    @Test func atMostFourRequestsAtATime() async throws {
        let entities: [ObjectEntities] = [
            .locations, .products, .quantity_units, .shopping_list, .shopping_lists, .recipes, .tasks, .task_categories, .product_groups, .equipment,
        ]
        // Long enough that four requests also overlap on a slow CI runner, where each one takes a while to arrive.
        for entity in entities {
            server.delays["/objects/\(entity.rawValue)"] = .milliseconds(500)
        }
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: entities)
        #expect(server.maximumActive == 4)
        #expect(server.loads.count == entities.count)
        #expect(grocyVM.loadingObjectEntities.isEmpty)
    }

    @Test func theDueSoonDaysOfTheSettingsAreUsedForTheVolatileStock() async throws {
        let settings = try String(contentsOf: #require(Bundle.main.url(forResource: "user__settings", withExtension: "json")), encoding: .utf8)
        server.responses["/user/settings"] = settings.replacingOccurrences(of: #""stock_due_soon_days": 5"#, with: #""stock_due_soon_days": 9"#)
        server.delays["/user/settings"] = .milliseconds(100)
        await (try await launch()).requestData(additionalObjects: [.volatileStock, .user_settings])
        #expect(server.loads == ["/user/settings", "/stock/volatile?due_soon_days=9"])
    }

    @Test(arguments: ["/objects/products", "/stock"])
    func stockIsLinkedToItsProductsInAnyOrder(slowPath: String) async throws {
        server.delays[slowPath] = .milliseconds(150)
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: [.products], additionalObjects: [.stock])
        let stock = try grocyVM.modelContext.fetch(FetchDescriptor<StockElement>())
        let productIDs = Set(try grocyVM.modelContext.fetch(FetchDescriptor<MDProduct>()).map(\.id))
        #expect(!stock.isEmpty)
        #expect(stock.allSatisfy { !productIDs.contains($0.productID) || $0.product?.id == $0.productID })
    }

    @Test func overlappingRequestsLoadAnEntityOnce() async throws {
        server.delays["/objects/products"] = .milliseconds(150)
        let grocyVM = try await launch()
        async let first: Void = grocyVM.requestData(objects: [.products, .locations])
        async let second: Void = grocyVM.requestData(objects: [.products, .quantity_units])
        _ = await (first, second)
        #expect(server.loads.sorted() == ["/objects/locations", "/objects/products", "/objects/quantity_units"])
        #expect(server.requests.filter { $0 == "/system/time" }.count == 1)
    }

    @Test func aWriteDuringALoadIsLoadedAfterIt() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        async let first: Void = grocyVM.requestData(objects: [.locations])
        try await waitUntil { self.server.loads.count == 1 }
        server.responses["/objects/locations"] = "[]"
        server.changedTime = "2026-12-24 11:00:00"
        await grocyVM.requestData(objects: [.locations])
        await first
        #expect(server.loads.count == 2)
        #expect(try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>()) == 0)
    }

    @Test func aCancelledRequestLeavesTheLoadToTheOther() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        let cancelled = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.loads.count == 1 }
        let other = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.requests.filter { $0 == "/system/db-changed-time" }.count == 2 }
        try await Task.sleep(for: .milliseconds(50))
        cancelled.cancel()
        await other.value
        #expect(server.loads.count == 1)
        #expect(grocyVM.timeStampsObjects[.locations] != nil)
    }

    @Test func aCancelledLoadIsNoFailureAndLoadsNextTime() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        let request = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.loads.count == 1 }
        request.cancel()
        await request.value
        #expect(grocyVM.failedToLoadObjects.isEmpty)
        #expect(grocyVM.timeStampsObjects[.locations] == nil)
        await grocyVM.requestData(objects: [.locations])
        #expect(server.loads.count == 2)
        #expect(grocyVM.timeStampsObjects[.locations] != nil)
    }

    @Test func nothingIsStoredAfterTheCacheWasDeleted() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        let request = Task { await grocyVM.requestData(objects: [.locations, .products]) }
        try await waitUntil { self.server.loads.contains("/objects/locations") }
        grocyVM.deleteAllCachedData()
        await request.value
        #expect(try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>()) == 0)
        #expect(grocyVM.failedToLoadObjects.isEmpty)
        #expect(grocyVM.timeStampsObjects.isEmpty)
    }

    // MARK: - Widgets

    private var widgetItemIDs: Set<Int> {
        let summary = WidgetSharedStore.load(WidgetShoppingListSummary.self, forKey: WidgetSharedStore.shoppingListKey)
        return Set(summary?.lists.flatMap(\.items).map(\.id) ?? [])
    }

    @Test func anItemTickedOffInTheAppLeavesTheWidget() async throws {
        let list = try String(contentsOf: #require(Bundle.main.url(forResource: "objects__shopping_list", withExtension: "json")), encoding: .utf8)
        var items = try #require(JSONSerialization.jsonObject(with: Data(list.utf8)) as? [[String: Any]])
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: [.shopping_list, .shopping_lists])
        #expect(widgetItemIDs.contains(1))

        // Like the shopping list: the item is ticked off here first, then on the server, so its answer has nothing new.
        let item = try #require(grocyVM.modelContext.fetch(FetchDescriptor<ShoppingListItem>()).first { $0.id == 1 })
        item.done = true
        try grocyVM.modelContext.save()
        let index = try #require(items.firstIndex { $0["id"] as? Int == 1 })
        items[index]["done"] = 1
        server.responses["/objects/shopping_list"] = String(decoding: try JSONSerialization.data(withJSONObject: items), as: UTF8.self)
        server.changedTime = "2026-12-24 11:00:00"
        await grocyVM.requestData(objects: [.shopping_list])
        #expect(!widgetItemIDs.isEmpty)
        #expect(!widgetItemIDs.contains(1))
    }

    @Test func theWidgetIsWrittenAgainAfterTheCacheWasDeleted() async throws {
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: [.shopping_list, .shopping_lists])
        let before = widgetItemIDs
        #expect(!before.isEmpty)
        grocyVM.deleteAllCachedData()
        #expect(widgetItemIDs.isEmpty)
        await grocyVM.requestData(objects: [.shopping_list, .shopping_lists])
        #expect(widgetItemIDs == before)
    }

    // MARK: - Empty lists

    @Test func aListIsLoadingUntilItsFirstLoadIsDone() async throws {
        server.responses["/objects/locations"] = "[]"
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        // Before anything was asked for, too: the view appears before its task runs.
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loading)
        let request = Task { await grocyVM.requestData(objects: [.locations, .products]) }
        try await waitUntil { grocyVM.firstLoadState(objects: [.products]) == .loaded }
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loading)
        #expect(grocyVM.firstLoadState(objects: [.locations, .products]) == .loading)
        await request.value
        #expect(grocyVM.firstLoadState(objects: [.locations, .products]) == .loaded)
        #expect(try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>()) == 0)
    }

    @Test func aReloadDoesNotCountAsTheFirstLoad() async throws {
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: [.locations])
        server.changedTime = "2026-12-21 10:00:00"
        server.delays["/objects/locations"] = .milliseconds(200)
        let request = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.loads.count == 2 }
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loaded)
        await request.value
    }

    @Test func dataOfAnEarlierLaunchIsThere() async throws {
        await (try await launch()).requestData(objects: [.locations])
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: [.locations])
        #expect(server.loads.isEmpty)
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loaded)
    }

    @Test func aFailedOrImpossibleFirstLoadIsNotLoading() async throws {
        let grocyVM = try await launch()
        server.failingPaths = ["/objects/locations"]
        await grocyVM.requestData(objects: [.locations])
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .failed)
        server.failingPaths = ["/system/db-changed-time"]
        await grocyVM.requestData(objects: [.products])
        let problem = try #require(grocyVM.connectionProblem)
        #expect(grocyVM.firstLoadState(objects: [.products]) == .unreachable(problem))
        server.failingPaths = []
        await grocyVM.checkServerConnection()
        #expect(grocyVM.firstLoadState(objects: [.locations, .products]) == .loaded)
    }

    @Test func aCancelledFirstLoadIsStillToBeDone() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        let request = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.loads.count == 1 }
        request.cancel()
        await request.value
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loading)
        await grocyVM.requestData(objects: [.locations])
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loaded)
    }

    // MARK: - Reset cache

    @Test func resettingTheCacheLoadsEverythingAgain() async throws {
        let grocyVM = try await launch()
        await grocyVM.requestData(objects: objects, additionalObjects: additionalObjects)
        let count = try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>())
        #expect(count > 0)
        server.resetRequests()
        // Nobody else asks: the lists behind the Mac's settings window stay open.
        await grocyVM.resetCache()
        #expect(server.loads.count == objects.count + additionalObjects.count)
        #expect(try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>()) == count)
        #expect(grocyVM.firstLoadState(objects: objects, additionalObjects: additionalObjects) == .loaded)
        #expect(grocyVM.systemInfo != nil)
    }

    @Test func resettingTheCacheDuringALoadLoadsItAgain() async throws {
        server.delays["/objects/locations"] = .milliseconds(200)
        let grocyVM = try await launch()
        let request = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.loads.count == 1 }
        await grocyVM.resetCache()
        await request.value
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loaded)
        #expect(try grocyVM.modelContext.fetchCount(FetchDescriptor<MDLocation>()) > 0)
    }

    @Test func resettingTheCacheWhileTheTimestampIsOnItsWayLosesNoRequest() async throws {
        let grocyVM = try await launch()
        server.delays["/system/db-changed-time"] = .milliseconds(200)
        let request = Task { await grocyVM.requestData(objects: [.locations]) }
        try await waitUntil { self.server.requests.contains("/system/db-changed-time") }
        await grocyVM.resetCache()
        await request.value
        #expect(grocyVM.firstLoadState(objects: [.locations]) == .loaded)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
@Suite("Remembered loads")
struct RememberedLoadsTests {
    private let load = RememberedLoad(changedTime: "2026-12-24 10:00:00", day: "2026-12-24")
    private let locations = LoadedEntity.object(.locations)

    /// A folder with a file in place of the SwiftData store.
    private func withStore(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appending(component: "default.store")
        try Data("store".utf8).write(to: store)
        try body(store)
    }

    private func loads(_ store: URL?, url: String = "http://a", apiKey: String = "key", build: String = "1") -> RememberedLoads {
        let loads = RememberedLoads(storeURL: store, appBuild: build)
        loads.setServer(baseURL: url, apiKey: apiKey)
        return loads
    }

    @Test func areKeptForTheSameServerUserStoreAndBuild() throws {
        try withStore { store in
            loads(store).remember(load, for: locations)
            #expect(loads(store).load(of: locations) == load)
        }
    }

    @Test func areDroppedForAnotherServerUserOrBuild() throws {
        try withStore { store in
            loads(store).remember(load, for: locations)
            #expect(loads(store, url: "http://b").load(of: locations) == nil)
            loads(store).remember(load, for: locations)
            #expect(loads(store, apiKey: "other").load(of: locations) == nil)
            loads(store).remember(load, for: locations)
            #expect(loads(store, build: "2").load(of: locations) == nil)
        }
    }

    @Test func areDroppedWhenTheStoreWasCreatedAgain() throws {
        try withStore { store in
            loads(store).remember(load, for: locations)
            // Moved away instead of deleted, so the new file can't get the old one's number.
            try FileManager.default.moveItem(at: store, to: store.appendingPathExtension("old"))
            try Data("new".utf8).write(to: store)
            #expect(loads(store).load(of: locations) == nil)
        }
    }

    @Test func doNotContainTheAPIKey() throws {
        try withStore { store in
            loads(store, apiKey: "very-secret").remember(load, for: locations)
            let file = RememberedLoads.fileURL(forStore: store)
            let contents = try String(contentsOf: file, encoding: .utf8)
            #expect(!contents.contains("very-secret"))
        }
    }

    @Test func areNotUsedForAStoreInMemoryOrBeforeTheLogin() throws {
        let inMemory = loads(nil)
        inMemory.remember(load, for: locations)
        #expect(inMemory.load(of: locations) == nil)
        try withStore { store in
            let beforeLogin = RememberedLoads(storeURL: store, appBuild: "1")
            beforeLogin.remember(load, for: locations)
            #expect(beforeLogin.load(of: locations) == nil)
        }
    }
}

@MainActor
@Suite("Server clock")
struct ServerClockTests {
    @Test func usesTheServersDate() {
        var clock = ServerClock()
        let now = Date(timeIntervalSince1970: 1_798_113_600)  // 2026-12-24 12:00 UTC
        clock.update(with: SystemTime(timeLocal: "2026-12-25 01:00:00"), now: now)
        #expect(clock.day(now: now) == "2026-12-25")
        #expect(clock.day(now: now.addingTimeInterval(-2 * 3600)) == "2026-12-24")
        #expect(clock.day(now: now.addingTimeInterval(23 * 3600)) == "2026-12-26")
    }

    @Test func anUnreadableTimeChangesNothing() {
        var clock = ServerClock()
        let before = clock.day()
        clock.update(with: SystemTime(timeLocal: "soon"))
        #expect(clock.day() == before)
    }
}

@MainActor
@Suite("Load limiter")
struct LoadLimiterTests {
    @Test func aCancelledWaiterGivesUpItsPlace() async throws {
        let limiter = LoadLimiter(limit: 1)
        try await limiter.acquire()
        let cancelled = Task { try await limiter.acquire() }
        let next = Task { try await limiter.acquire() }
        try await Task.sleep(for: .milliseconds(20))
        cancelled.cancel()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        limiter.release()
        try await next.value
        limiter.release()
        // All slots are free again.
        try await limiter.acquire()
    }
}
