//
//  HomeAssistantWebSocketURLTests.swift
//  Grocy Mobile
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Home Assistant WebSocket URL")
struct HomeAssistantWebSocketURLTests {
    @Test("Only the scheme changes, not a host or path that contains \"http\"")
    func onlySchemeChanges() {
        #expect(HomeAssistantWebSocket.webSocketURL(from: "https://http-home.example.org")?.absoluteString == "wss://http-home.example.org/api/websocket")
        #expect(HomeAssistantWebSocket.webSocketURL(from: "http://homeassistant.local:8123")?.absoluteString == "ws://homeassistant.local:8123/api/websocket")
        #expect(HomeAssistantWebSocket.webSocketURL(from: "HTTPS://ha.example.org/https")?.absoluteString == "wss://ha.example.org/https/api/websocket")
    }

    @Test("A URL without http or https isn't used")
    func otherSchemes() {
        #expect(HomeAssistantWebSocket.webSocketURL(from: "ftp://ha.example.org") == nil)
        #expect(HomeAssistantWebSocket.webSocketURL(from: "ha.example.org") == nil)
    }
}
