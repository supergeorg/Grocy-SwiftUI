//
//  ServerCompatibilityTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 23.11.26.
//

import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Server compatibility")
struct ServerCompatibilityTests {
    @Test func grocy471And48AreSupported() {
        #expect(GrocyAPP.supportedVersions == ["4.7.1", "4.8.0", "4.8.1"])
    }

    @Test("Supported versions", arguments: GrocyAPP.supportedVersions)
    func supported(version: String) {
        #expect(GrocyAPP.compatibility(of: version) == .supported)
    }

    @Test("Older servers must be updated", arguments: ["4.7.0", "4.6.0", "4.4.0", "3.3.2", "4.7.0.1"])
    func outdated(version: String) {
        #expect(GrocyAPP.compatibility(of: version) == .outdated)
    }

    @Test("Newer servers aren't tested yet", arguments: ["4.8.2", "4.9.0", "4.10.0", "5.0.0"])
    func newer(version: String) {
        #expect(GrocyAPP.compatibility(of: version) == .newer)
    }

    @Test("Unreadable versions and versions between supported ones", arguments: [nil, "", "?", "unknown", "4.7.2"] as [String?])
    func unknown(version: String?) {
        #expect(GrocyAPP.compatibility(of: version) == .unknown)
    }
}

@MainActor
@Suite("Server features")
struct ServerFeatureTests {
    @Test("Grocy 4.8.0 and newer have every feature", arguments: ["4.8.0", "4.8.1", "4.10.0", "5.0.0"])
    func newerVersionsHaveTheFeatures(version: String) {
        for feature in GrocyAPP.ServerFeature.allCases {
            #expect(GrocyAPP.version(version, supports: feature))
        }
    }

    @Test("Grocy 4.7.1 and older don't have them", arguments: ["4.7.1", "4.7.0", "4.4.0", "3.3.2"])
    func olderVersionsDontHaveTheFeatures(version: String) {
        for feature in GrocyAPP.ServerFeature.allCases {
            #expect(!GrocyAPP.version(version, supports: feature))
        }
    }

    @Test("An unreadable version has no feature", arguments: [nil, "", "?"] as [String?])
    func unreadableVersions(version: String?) {
        #expect(!GrocyAPP.version(version, supports: .copyShoppingList))
    }
}

@MainActor
@Suite("Server version warning")
struct ServerVersionWarningTests {
    @Test func warnsAboutAnOutdatedServerAfterAnUpdate() {
        #expect(ServerVersionWarning.shouldWarn(serverVersion: "4.6.0", appVersion: "4.0.0", lastShownKey: ""))
        #expect(ServerVersionWarning.shouldWarn(serverVersion: "4.6.0", appVersion: "4.0.1", lastShownKey: "4.0.0|4.6.0"))
    }

    @Test func warnsAboutANewerServer() {
        #expect(ServerVersionWarning.shouldWarn(serverVersion: "4.9.0", appVersion: "4.0.0", lastShownKey: ""))
    }

    @Test func warnsAgainWhenTheServerChanges() {
        #expect(ServerVersionWarning.shouldWarn(serverVersion: "4.5.0", appVersion: "4.0.0", lastShownKey: "4.0.0|4.6.0"))
    }

    @Test func warnsOncePerAppAndServerVersion() {
        let key = ServerVersionWarning.shownKey(appVersion: "4.0.0", serverVersion: "4.6.0")
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "4.6.0", appVersion: "4.0.0", lastShownKey: key))
    }

    @Test func neverWarnsAboutASupportedOrUnknownServer() {
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "4.7.1", appVersion: "4.0.0", lastShownKey: ""))
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "4.8.0", appVersion: "4.0.0", lastShownKey: ""))
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "4.8.1", appVersion: "4.0.0", lastShownKey: ""))
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: nil, appVersion: "4.0.0", lastShownKey: ""))
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "?", appVersion: "4.0.0", lastShownKey: ""))
        #expect(!ServerVersionWarning.shouldWarn(serverVersion: "4.6.0", appVersion: "", lastShownKey: ""))
    }
}
