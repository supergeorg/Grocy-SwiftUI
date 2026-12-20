//
//  WatchStore.swift
//  Grocy Watch Watch App
//
//  Created by Georg Meißner on 25.11.26.
//

import Foundation
import Observation
import WatchConnectivity

/// The data the watch shows, and the check-offs that wait for the iPhone.
///
/// The watch gets its data from the iPhone app through WatchConnectivity (see `WatchSync` in the iOS app). It keeps the last
/// snapshot and the pending check-offs in files, so they are there after a restart and when the iPhone isn't nearby.
@Observable
final class WatchStore: NSObject {
    static let shared: WatchStore = {
        #if DEBUG
            if let store = WatchUITestConfiguration.makeStore() {
                return store
            }
        #endif
        return WatchStore()
    }()

    private(set) var snapshot: WatchSnapshot?
    private(set) var pendingActions: [WatchAction] = []
    private(set) var isPhoneReachable = false

    private let snapshotURL: URL
    private let pendingActionsURL: URL
    /// Whether the store talks to the iPhone. Off for the stores of the tests, which must never touch the real session.
    private let usesSession: Bool

    override convenience init() {
        self.init(directory: .documentsDirectory)
    }

    /// A store that keeps its files in `directory`. With `usesSession: false` it never activates WatchConnectivity.
    init(directory: URL, usesSession: Bool = true) {
        snapshotURL = directory.appending(path: "watchSnapshot.json")
        pendingActionsURL = directory.appending(path: "watchPendingActions.json")
        self.usesSession = usesSession
        super.init()
        snapshot = Self.load(WatchSnapshot.self, from: snapshotURL)
        pendingActions = Self.load([WatchAction].self, from: pendingActionsURL) ?? []
    }

    func activate() {
        guard usesSession, WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Asks the iPhone for fresh data. Only works while the iPhone is reachable; otherwise the watch keeps its last data.
    func requestRefresh() {
        guard usesSession else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(WatchRefreshMessage.message, replyHandler: nil, errorHandler: nil)
    }

    func isPending(shoppingListItemID: Int) -> Bool {
        pendingActions.contains { $0.kind == .shoppingListItemDone(itemID: shoppingListItemID) }
    }

    func isPending(taskID: Int) -> Bool {
        pendingActions.contains { $0.kind == .taskDone(taskID: taskID) }
    }

    func isPending(choreID: Int) -> Bool {
        pendingActions.contains { $0.kind == .choreDone(choreID: choreID) }
    }

    func checkOff(shoppingListItemID: Int) {
        perform(WatchAction(kind: .shoppingListItemDone(itemID: shoppingListItemID)))
    }

    func complete(taskID: Int) {
        perform(WatchAction(kind: .taskDone(taskID: taskID)))
    }

    func trackChore(choreID: Int) {
        perform(WatchAction(kind: .choreDone(choreID: choreID)))
    }

    private func perform(_ action: WatchAction) {
        guard !pendingActions.contains(where: { $0.kind == action.kind }) else { return }
        pendingActions.append(action)
        savePendingActions()
        send(action)
        transfer(action)
    }

    /// Sends an action right away while the iPhone is reachable. This also wakes the iPhone app in the background.
    ///
    /// `transferUserInfo` alone isn't enough: it waits until the system decides to deliver, and it doesn't deliver at all
    /// between simulators.
    private func send(_ action: WatchAction) {
        guard usesSession else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, let userInfo = try? action.userInfo() else { return }
        session.sendMessage(userInfo, replyHandler: nil, errorHandler: nil)
    }

    /// Sends all pending actions right away, for example when the iPhone becomes reachable again.
    private func sendPendingActions() {
        for action in pendingActions {
            send(action)
        }
    }

    private func transfer(_ action: WatchAction) {
        guard usesSession else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let userInfo = try? action.userInfo() else { return }
        session.transferUserInfo(userInfo)
    }

    /// Sends the pending actions that aren't queued in WatchConnectivity anymore, for example ones made before the session was
    /// activated. The iPhone carries out each action only once, so sending one twice does no harm.
    private func transferUnsentActions(outstanding: [WatchAction]) {
        let outstandingIDs = Set(outstanding.map(\.id))
        for action in pendingActions where !outstandingIDs.contains(action.id) {
            transfer(action)
        }
    }

    /// Shows a snapshot from the iPhone, keeps it for the next start and drops the pending actions it already reflects.
    func receive(_ snapshot: WatchSnapshot) {
        self.snapshot = snapshot
        Self.save(snapshot, to: snapshotURL)
        pendingActions = WatchActionLog.pending(pendingActions, after: snapshot)
        savePendingActions()
    }

    private func savePendingActions() {
        Self.save(pendingActions, to: pendingActionsURL)
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension WatchStore: nonisolated WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let snapshot = WatchSnapshot(applicationContext: session.receivedApplicationContext)
        let outstanding = session.outstandingUserInfoTransfers.compactMap { WatchAction(userInfo: $0.userInfo) }
        let isReachable = session.isReachable
        Task { @MainActor in
            if let snapshot {
                self.receive(snapshot)
            }
            self.isPhoneReachable = isReachable
            if activationState == .activated {
                self.transferUnsentActions(outstanding: outstanding)
                self.sendPendingActions()
                self.requestRefresh()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snapshot = WatchSnapshot(applicationContext: applicationContext) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let isReachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = isReachable
            if isReachable {
                self.sendPendingActions()
                self.requestRefresh()
            }
        }
    }
}
