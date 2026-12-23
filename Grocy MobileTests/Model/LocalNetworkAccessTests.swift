//
//  LocalNetworkAccessTests.swift
//  Grocy Mobile
//

import Foundation
import Testing

@testable import Grocy_Mobile

/// The login waits while the system asks for the Local Network permission (#251).
@MainActor
@Suite("Local network access")
struct LocalNetworkAccessTests {
    /// Fails the first requests with an error, like the system while its question is on screen.
    @MainActor
    private final class Server {
        var requests = 0
        let failures: Int
        let error: Error

        init(failures: Int, error: Error = URLError(.notConnectedToInternet)) {
            self.failures = failures
            self.error = error
        }

        func answer() async throws -> String {
            requests += 1
            if requests <= failures { throw error }
            return "4.7.1"
        }
    }

    @Test("The login goes on once the permission is given")
    func succeedsAfterPermission() async throws {
        let server = Server(failures: 2)
        let answer = try await LocalNetworkAccess.retrying(maxRetries: 3, delay: .zero, isDeviceOnline: { true }, operation: { try await server.answer() })
        #expect(answer == "4.7.1")
        #expect(server.requests == 3)
    }

    @Test("A denied permission ends with its own error")
    func denied() async {
        let server = Server(failures: .max)
        await #expect(throws: APIError.localNetworkRefused) {
            try await LocalNetworkAccess.retrying(maxRetries: 3, delay: .zero, isDeviceOnline: { true }, operation: { try await server.answer() })
        }
        #expect(server.requests == 4)
    }

    @Test("Without a network, the error shows at once")
    func offline() async {
        let server = Server(failures: .max)
        await #expect(throws: URLError.self) {
            try await LocalNetworkAccess.retrying(maxRetries: 3, delay: .zero, isDeviceOnline: { false }, operation: { try await server.answer() })
        }
        #expect(server.requests == 1)
    }

    @Test("Other errors aren't tried again")
    func otherError() async {
        let server = Server(failures: .max, error: URLError(.cannotConnectToHost))
        await #expect(throws: URLError.self) {
            try await LocalNetworkAccess.retrying(maxRetries: 3, delay: .zero, isDeviceOnline: { true }, operation: { try await server.answer() })
        }
        #expect(server.requests == 1)
    }
}
