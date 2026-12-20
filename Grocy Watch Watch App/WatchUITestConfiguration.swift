//
//  WatchUITestConfiguration.swift
//  Grocy Watch Watch App
//
//  Created by Georg Meißner on 20.12.26.
//

#if DEBUG
    import Foundation

    /// Starts the Watch app with a fixed snapshot for the UI tests, so they never depend on the iPhone or touch the real files.
    ///
    /// The UI tests pass the snapshot as JSON in the launch environment (`WatchSnapshot`, encoded with the default `JSONEncoder`).
    /// An empty value starts without a snapshot. The store keeps its files in a new temporary folder and never activates
    /// WatchConnectivity, so check-offs stay pending.
    enum WatchUITestConfiguration {
        static let snapshotEnvironmentKey = "GROCY_WATCH_UITEST_SNAPSHOT"

        static func makeStore(environment: [String: String] = ProcessInfo.processInfo.environment) -> WatchStore? {
            guard let json = environment[snapshotEnvironmentKey] else { return nil }
            let directory = URL.temporaryDirectory.appending(path: "WatchUITest-\(UUID().uuidString)", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let store = WatchStore(directory: directory, usesSession: false)
            if let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: Data(json.utf8)) {
                store.receive(snapshot)
            }
            return store
        }
    }
#endif
