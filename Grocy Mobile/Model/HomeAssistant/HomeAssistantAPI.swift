//
//  HomeAssistantAPI.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 21.08.21.
//

import Foundation

func getHomeAssistantPathFromIngress(ingressPath: String) -> String? {
    do {
        let regex = try NSRegularExpression(pattern: ".+(?=/api/hassio_ingress/.)", options: [])
        let matches = regex.matches(in: ingressPath, options: [], range: NSRange(location: 0, length: ingressPath.utf16.count))
        if let match = matches.first {
            let matchBounds = match.range(at: 0)
            if let matchRange = Range(matchBounds, in: ingressPath) {
                return String(ingressPath[matchRange])
            }
        }
        return nil
    } catch {
        return nil
    }
}

class HomeAssistantWebSocket {
    private var webSocketTask: URLSessionWebSocketTask?
    private var requestID: Int = 1
    private var timeoutInterval: Double
    private var hassToken: String
    private var socketAuthenticated: Bool = false
    private let hassURL: String
    /// One session for every connection of this socket. It trusts the certificate the person trusted for the server,
    /// like the API's session, so Ingress works with a self-signed certificate too.
    private let session: URLSession

    // Reconnection state
    private var reconnectAttempts: Int = 0
    private let maxReconnectAttempts: Int = 5

    init(hassURL: String, hassToken: String, timeoutInterval: Double, trustDelegate: ServerTrustDelegate) {
        self.hassToken = hassToken
        self.timeoutInterval = timeoutInterval
        self.hassURL = hassURL
        self.session = URLSession(configuration: .default, delegate: trustDelegate, delegateQueue: nil)
        self.webSocketTask = Self.createWebSocketTask(from: hassURL, with: timeoutInterval, in: session)
        self.webSocketTask?.resume()
    }

    deinit {
        // A session keeps its delegate until it's invalidated.
        session.invalidateAndCancel()
    }

    /// The Home Assistant WebSocket API next to the Ingress path: only the scheme changes (`https` to `wss`, `http` to `ws`).
    nonisolated static func webSocketURL(from hassURL: String) -> URL? {
        guard var components = URLComponents(string: hassURL), let scheme = components.scheme?.lowercased() else { return nil }
        switch scheme {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: return nil
        }
        components.path += "/api/websocket"
        return components.url
    }

    private static func createWebSocketTask(from hassURL: String, with timeoutInterval: Double, in session: URLSession) -> URLSessionWebSocketTask? {
        guard let url = webSocketURL(from: hassURL) else {
            GrocyLogger.error("The Home Assistant URL \(hassURL) can't be used for its WebSocket API.")
            return nil
        }
        let urlRequest = URLRequest(url: url, timeoutInterval: timeoutInterval)
        return session.webSocketTask(with: urlRequest)
    }

    // MARK: - Reconnection Logic

    private func reconnectIfNeeded() async throws {
        guard let task = webSocketTask else {
            try await performReconnect()
            return
        }

        guard task.state != .running else { return }

        try await performReconnect()
    }

    private func performReconnect() async throws {
        reconnectAttempts += 1

        guard reconnectAttempts <= maxReconnectAttempts else {
            throw APIError.hassError(error: APIError.errorString(description: "Web Socket reconnection failed after \(reconnectAttempts) attempts."))
        }

        // Exponential backoff: 1s, 2s, 4s, 8s, 16s
        let backoffDelay = pow(2.0, Double(reconnectAttempts - 1))
        let delay = min(backoffDelay, 16.0)  // Cap at 16 seconds

        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))

        // Create new WebSocket connection
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        guard let newTask = Self.createWebSocketTask(from: hassURL, with: timeoutInterval, in: session) else {
            throw APIError.hassError(error: APIError.invalidResponse)
        }
        newTask.resume()
        self.webSocketTask = newTask

        // Re-authenticate
        socketAuthenticated = false
        try await authenticateSocket()
        reconnectAttempts = 0
    }

    func authenticateSocket() async throws {
        // Ensure WebSocket is running
        try await reconnectIfNeeded()

        // 1. Get data, should show not authorized message
        let authStateMessageNonAuthorized: HomeAssistantSocketAuthState = try await self.receiveData()
        guard authStateMessageNonAuthorized.type == "auth_required" else {
            throw APIError.hassError(error: APIError.invalidResponse)
        }

        // 2. Build auth request
        let authMessage = HomeAssistantSocketAuthRequest(type: "auth", accessToken: hassToken)
        let jsonAuthMessage = try JSONEncoder().encode(authMessage)
        try await self.sendDataAsString(data: jsonAuthMessage)

        // 3. Get authentication return
        let authStateMessageAuthorized: HomeAssistantSocketAuthState = try await self.receiveData()
        guard authStateMessageAuthorized.type == "auth_ok" else {
            throw APIError.hassError(error: APIError.serverError(errorMessage: "Home Assistant not authorized, state is \(authStateMessageAuthorized.type)"))
        }
        socketAuthenticated = true
    }

    func getToken() async throws -> String {
        guard socketAuthenticated == true else {
            throw APIError.internalError
        }
        let tokenRequest = HomeAssistantSocketTokenRequest(id: self.requestID, type: "supervisor/api", endpoint: "/ingress/session", method: "post")
        self.requestID = self.requestID + 1
        let tokenRequestJSON = try JSONEncoder().encode(tokenRequest)
        try await self.sendDataAsString(data: tokenRequestJSON)
        let tokenReturn: HomeAssistantSocketTokenReturn = try await self.receiveData()
        return tokenReturn.result.session
    }

    func send(sendStr: String) async throws {
        try await webSocketTask?.send(.string(sendStr))
    }

    func receiveData<T: Codable>() async throws -> T {
        try await reconnectIfNeeded()

        guard let task = webSocketTask, task.state == .running else {
            throw APIError.hassError(error: APIError.errorString(description: "Web Socket not available."))
        }

        let webSocketResult = try await task.receive()
        switch webSocketResult {
        case .data(let data):
            let decoded = try JSONDecoder().decode(T.self, from: data)
            return decoded
        case .string(let text):
            let jsonData = text.data(using: .utf8)!
            do {
                let decoded = try JSONDecoder().decode(T.self, from: jsonData)
                return decoded
            } catch {
                let decodedError = try JSONDecoder().decode(HomeAssistantSocketAuthReturn.self, from: jsonData)
                throw APIError.serverError(errorMessage: "Socket authentication failed. \(decodedError.type): \(decodedError.message)")
            }
        @unknown default:
            throw APIError.internalError
        }
    }

    func sendDataAsString(data: Data) async throws {
        // Attempt to reconnect if necessary before sending
        try await reconnectIfNeeded()

        guard let task = webSocketTask, task.state == .running else {
            throw APIError.hassError(error: APIError.errorString(description: "Web Socket unavailable. Retrying..."))
        }
        let str = String(decoding: data, as: UTF8.self)
        try await task.send(.string(str))
    }
}

actor HomeAssistantAuthenticator {
    private var hassURL: String = ""
    private var hassToken: String
    private let trustDelegate: ServerTrustDelegate

    private var hassIngressToken: String?
    private var hassIngressTokenDate: Date?
    /// The token request that's running. Requests that need a token meanwhile wait for it, so only one of them talks to
    /// the socket at a time: two at once could read each other's answers.
    private var tokenTask: Task<String, Error>?

    private var timeoutInterval: Double = 60.0

    private var homeAssistantWebSocket: HomeAssistantWebSocket?

    init(hassURL: String, hassToken: String, trustDelegate: ServerTrustDelegate, timeoutInterval: Double = 60) {
        self.hassURL = hassURL
        self.hassToken = hassToken
        self.trustDelegate = trustDelegate
        self.timeoutInterval = timeoutInterval
    }

    func validTokenAsync(forceRefresh: Bool = false) async throws -> String {
        // The session token is still valid.
        if !forceRefresh, let hassIngressToken, let tokenDate = hassIngressTokenDate, tokenDate.distance(to: Date()) < 60 {
            return hassIngressToken
        }
        if let tokenTask {
            return try await tokenTask.value
        }
        let task = Task { try await self.requestNewToken() }
        tokenTask = task
        defer { tokenTask = nil }
        let token = try await task.value
        hassIngressToken = token
        hassIngressTokenDate = Date()
        return token
    }

    /// Asks Home Assistant for a new Ingress session, after connecting and authenticating the socket if needed.
    private func requestNewToken() async throws -> String {
        if homeAssistantWebSocket == nil {
            let socket = await HomeAssistantWebSocket(
                hassURL: hassURL,
                hassToken: hassToken,
                timeoutInterval: timeoutInterval,
                trustDelegate: trustDelegate
            )
            try await socket.authenticateSocket()
            // Kept only once authenticated, so a failed attempt starts over with the next request.
            homeAssistantWebSocket = socket
        }
        guard let socket = homeAssistantWebSocket else {
            throw APIError.hassError(error: APIError.errorString(description: "Web Socket initialization failed"))
        }
        return try await socket.getToken()
    }
}
