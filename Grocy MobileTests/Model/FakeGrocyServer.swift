//
//  FakeGrocyServer.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 24.12.26.
//

import Foundation
import Network

@testable import Grocy_Mobile

/// A tiny HTTP server on localhost that answers like Grocy, from the preview data or from `responses`. It counts the
/// requests and can delay or fail them, so tests can check what the app loads, when and how much at the same time.
@MainActor
final class FakeGrocyServer {
    /// The answers by path, such as `/objects/locations`. Without one, the preview data's fixture is used, or an empty list.
    var responses: [String: String] = [:]
    var delays: [String: Duration] = [:]
    var failingPaths: Set<String> = []
    var changedTime = "2026-12-20 10:00:00"
    var localTime = "2026-12-24 12:00:00"

    /// The requests in the order they arrived, with their query.
    private(set) var requests: [String] = []
    /// The requests for the timestamps and the login aren't counted here.
    var loads: [String] { requests.filter { !["/system/db-changed-time", "/system/time", "/system/info"].contains($0) } }
    private(set) var active = 0
    private(set) var maximumActive = 0
    private(set) var port: UInt16 = 0
    private let listener: NWListener

    var url: String { "http://127.0.0.1:\(port)" }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                connection.start(queue: .main)
                self?.receive(on: connection, buffer: Data())
            }
        }
        let listener = listener
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var resumed = false
            listener.stateUpdateHandler = { state in
                guard !resumed, state == .ready else { return }
                resumed = true
                continuation.resume()
            }
            listener.start(queue: .main)
        }
        port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    func resetRequests() {
        requests = []
        maximumActive = 0
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, let data, error == nil else {
                    connection.cancel()
                    return
                }
                let buffer = buffer + data
                guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                    self.receive(on: connection, buffer: buffer)
                    return
                }
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let target = String(head.split(separator: " ").dropFirst().first ?? "").replacingOccurrences(of: "/api/", with: "/")
                Task { await self.answer(target, on: connection) }
            }
        }
    }

    private func answer(_ target: String, on connection: NWConnection) async {
        requests.append(target)
        active += 1
        maximumActive = max(maximumActive, active)
        let path = String(target.split(separator: "?").first ?? "")
        // Read when the request arrives, like Grocy does.
        let failed = failingPaths.contains(path)
        let body = failed ? #"{"error_message": "Failed on purpose"}"# : body(for: path)
        try? await Task.sleep(for: delays[path] ?? .milliseconds(5))
        active -= 1
        let data = Data(body.utf8)
        let status = failed ? "400 Bad Request" : "200 OK"
        let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func body(for path: String) -> String {
        if let response = responses[path] { return response }
        switch path {
        case "/system/db-changed-time": return #"{"changed_time": "\#(changedTime)"}"#
        case "/system/time": return #"{"time_local": "\#(localTime)"}"#
        default:
            let fixture = path.dropFirst().replacingOccurrences(of: "/", with: "__")
            guard let url = Bundle.main.url(forResource: fixture, withExtension: "json"), let text = try? String(contentsOf: url, encoding: .utf8) else {
                return "[]"
            }
            return text
        }
    }
}
