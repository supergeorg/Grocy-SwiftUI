//
//  ServerURLTests.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 23.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Server address of a profile (#251)")
struct ServerURLTests {
    @Test(
        "Addresses with http:// or https:// can be used",
        arguments: ["http://192.168.1.5:9283", "https://grocy.example.com", "HTTP://grocy.local/", "http://[fe80::1]:9283/grocy"]
    )
    func validAddresses(address: String) {
        #expect(ServerURL.webURL(from: address) != nil)
    }

    @Test(
        "Spaces and line breaks around an address are removed",
        arguments: ["http://192.168.1.5:9283 ", " http://192.168.1.5:9283", "http://192.168.1.5:9283\n"]
    )
    func surroundingWhitespace(address: String) {
        #expect(ServerURL.trimmed(address) == "http://192.168.1.5:9283")
    }

    @Test(
        "The address field removes every space and line break",
        arguments: ["http:// 192.168.1.5:9283", " http://192.168.1.5 :9283 ", "http://192.168.1.5\n:9283", "http://192.168.1.5:9283\u{00A0}"]
    )
    func whitespaceInAddress(address: String) {
        #expect(ServerURL.withoutWhitespace(address) == "http://192.168.1.5:9283")
    }

    @Test(
        "A request to an invalid address throws instead of crashing the app",
        arguments: ["192.168.1.5:9283", "192.168.1.5", "grocy.local:9283", "http://", "http:// 192.168.1.5:9283", "http://192.168.1.5:port", " "]
    )
    func invalidAddresses(address: String) async {
        let api = GrocyApi()
        api.setLoginData(baseURL: address, apiKey: "key")
        await #expect(throws: APIError.invalidServerURL) {
            _ = try await api.getSystemInfo()
        }
    }

    @Test("An invalid address counts as a server that can't be reached")
    func connectionProblem() {
        #expect(ConnectionProblem(error: APIError.invalidServerURL) == .serverUnreachable)
    }

    @Test(arguments: [
        ("", " http://grocy ", 0), ("http://grocy", "http://grocy ", 0), ("http://grocy", "http://my grocy", 5), ("55", "55 5", 0),
        ("http://old:80", "http://new host:80", 3), ("grocy", " grocy", 5),
    ])
    func lengthAfterEdit(oldText: String, newText: String, length: Int) {
        #expect(ServerURL.lengthAfterEdit(from: oldText, to: newText) == length)
    }
}
