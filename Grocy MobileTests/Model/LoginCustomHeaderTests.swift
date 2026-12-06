//
//  LoginCustomHeaderTests.swift
//  Grocy Mobile
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Custom headers of a server profile")
struct LoginCustomHeaderTests {
    @Test("Headers with the same name don't crash, the last one wins")
    func duplicateNames() {
        let headers = [
            LoginCustomHeader(headerName: "X-Token", headerValue: "first"),
            LoginCustomHeader(headerName: "X-Token", headerValue: "second"),
        ]
        #expect(LoginCustomHeader.httpHeaderFields(headers) == ["X-Token": "second"])
    }

    @Test("Headers without a name are left out")
    func emptyNames() {
        let headers = [
            LoginCustomHeader(headerName: "", headerValue: ""),
            LoginCustomHeader(headerName: "  ", headerValue: "value"),
            LoginCustomHeader(headerName: " X-Proxy ", headerValue: "on"),
        ]
        #expect(LoginCustomHeader.httpHeaderFields(headers) == ["X-Proxy": "on"])
    }
}
