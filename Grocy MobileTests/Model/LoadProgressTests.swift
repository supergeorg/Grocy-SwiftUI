//
//  LoadProgressTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 25.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Loading progress")
struct LoadProgressTests {
    private let products = LoadedEntity.object(.products)
    private let locations = LoadedEntity.object(.locations)
    private let stock = LoadedEntity.additional(.stock)

    @Test func countsWhatIsDone() {
        let progress = LoadProgress()
        progress.begin([products, locations])
        #expect(progress.total == 2)
        #expect(progress.completed == 0)
        #expect(progress.current == products)
        progress.finish(products)
        #expect(progress.completed == 1)
        #expect(progress.current == locations)
    }

    @Test func overlappingRequestsAddUpAndShareAnEntity() {
        let progress = LoadProgress()
        progress.begin([products, locations])
        progress.begin([products, stock])
        #expect(progress.total == 3)
        progress.finish(products)
        // The other request still waits for it.
        #expect(progress.completed == 0)
        progress.finish(products)
        #expect(progress.completed == 1)
    }

    @Test func aNewRoundStartsAtZero() {
        let progress = LoadProgress()
        progress.begin([products, locations])
        progress.finish(products)
        progress.finish(locations)
        progress.begin([stock])
        #expect(progress.total == 1)
        #expect(progress.completed == 0)
    }

    @Test func aQuickLoadIsNotShown() async throws {
        let progress = LoadProgress(delay: .milliseconds(50), minimumDuration: .zero)
        progress.begin([products])
        progress.finish(products)
        try await Task.sleep(for: .milliseconds(150))
        #expect(!progress.isVisible)
    }

    @Test func aLongLoadIsShownUntilItsDone() async throws {
        let progress = LoadProgress(delay: .milliseconds(20), minimumDuration: .zero)
        progress.begin([products])
        #expect(!progress.isVisible)
        for _ in 0..<100 where !progress.isVisible {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(progress.isVisible)
        progress.finish(products)
        #expect(!progress.isVisible)
    }

    @Test func listsLoadBeforeTheirDetails() {
        #expect(LoadedEntity.additional(.user_settings).loadRank < stock.loadRank)
        #expect(products.loadRank < LoadedEntity.object(.stock).loadRank)
    }
}
