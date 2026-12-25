//
//  RememberedLoads.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 24.12.26.
//

import CryptoKit
import Foundation

/// Something the app loads from the server as a whole and reloads when `db-changed-time` changes.
enum LoadedEntity: Hashable {
    case object(ObjectEntities)
    case additional(AdditionalEntities)

    /// The name in the file of the remembered loads.
    var storageKey: String {
        switch self {
        case .object(let object): "object.\(object.rawValue)"
        case .additional(let additional): "additional.\(additional.rawValue)"
        }
    }

    /// Whether the next launch may use the stored data instead of loading it again. Not for what is only kept in memory,
    /// and not for the server's configuration: that comes from a file, so `db-changed-time` doesn't tell when it changes.
    var canBeRemembered: Bool {
        switch self {
        case .object(.userfields), .object(.userentities), .object(.userobjects),
            .object(.products_last_purchased), .object(.products_average_price):
            false
        case .object:
            true
        case .additional(.system_info), .additional(.system_db_changed_time), .additional(.system_config), .additional(.current_user):
            false
        case .additional:
            true
        }
    }

    /// The order in which a request loads its entities, lowest first. Only a few are loaded at a time, so with many outdated
    /// ones (a launch), the lists fill first and what only adds details to them comes last.
    var loadRank: Int {
        switch self {
        // The volatile stock waits for the settings, and they are small.
        case .additional(.user_settings), .additional(.system_config):
            0
        case .object(.stock), .object(.stock_current_locations), .object(.products_last_purchased), .object(.products_average_price),
            .object(.quantity_unit_conversions), .object(.recipes_pos_resolved), .object(.shopping_locations):
            2
        case .additional(.stock), .additional(.volatileStock), .object:
            1
        case .additional:
            1
        }
    }

    /// Whether the server's answer depends on the date (what is due, overdue or expired), so it's outdated on the next day
    /// even if nothing was written.
    var dependsOnDate: Bool {
        switch self {
        case .object(.recipes_pos_resolved), .additional(.volatileStock), .additional(.recipeFulfillments), .additional(.chores), .additional(.batteries):
            true
        default:
            false
        }
    }
}

/// The state of the server's data at which an entity was loaded.
struct RememberedLoad: Codable, Equatable {
    /// The server's `db-changed-time` at the load.
    var changedTime: String
    /// The server's date at the load (see `ServerClock`).
    var day: String
}

/// Remembers between launches at which `db-changed-time` the data in the SwiftData store was loaded, so a launch only loads
/// what changed since.
///
/// The file lies next to the store. It's only valid for the server and user, the store and the app build it was written
/// with; anything else starts empty. A load is noted after its data was saved, so when the app is killed in between, the
/// entity is loaded again. The other way round, stored data could be missing without anyone noticing.
final class RememberedLoads {
    private struct Contents: Codable {
        var context: String
        var loads: [String: RememberedLoad]
    }

    private let storeURL: URL?
    private let appBuild: String
    private let fileURL: URL?
    /// What the loads are valid for, `nil` until the server is known. Nothing is remembered until then.
    private var context: String?
    private var loads: [String: RememberedLoad] = [:]

    /// - Parameter storeURL: The SwiftData store's file, or `nil` for a store in memory, whose loads aren't remembered.
    init(storeURL: URL?, appBuild: String = RememberedLoads.currentAppBuild) {
        self.storeURL = storeURL
        self.appBuild = appBuild
        self.fileURL = storeURL.map(Self.fileURL(forStore:))
    }

    /// Reads what was remembered for this server and user. What was remembered for another one is dropped.
    func setServer(baseURL: String, apiKey: String) {
        loads = [:]
        guard let fileURL, let store = storeIdentity else {
            context = nil
            return
        }
        // A digest, so the API key isn't written to the file.
        let digest = SHA256.hash(data: Data([baseURL, apiKey, store, appBuild].joined(separator: "\n").utf8))
        let context = Data(digest).base64EncodedString()
        self.context = context
        if let data = try? Data(contentsOf: fileURL), let contents = try? JSONDecoder().decode(Contents.self, from: data), contents.context == context {
            loads = contents.loads
        } else {
            save()
        }
    }

    func load(of entity: LoadedEntity) -> RememberedLoad? {
        loads[entity.storageKey]
    }

    func remember(_ load: RememberedLoad, for entity: LoadedEntity) {
        guard entity.canBeRemembered, context != nil, loads[entity.storageKey] != load else { return }
        loads[entity.storageKey] = load
        save()
    }

    func forget(_ entity: LoadedEntity) {
        guard loads.removeValue(forKey: entity.storageKey) != nil else { return }
        save()
    }

    func removeAll() {
        loads = [:]
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
    }

    private func save() {
        guard let fileURL, let context else { return }
        do {
            try JSONEncoder().encode(Contents(context: context, loads: loads)).write(to: fileURL, options: .atomic)
        } catch {
            // An older file could claim more than what's stored, so rather none.
            try? FileManager.default.removeItem(at: fileURL)
            GrocyLogger.warning("Remembering what is loaded failed. \(error)")
        }
    }

    /// Where the loads of a store are kept.
    static func fileURL(forStore storeURL: URL) -> URL {
        storeURL.deletingPathExtension().appendingPathExtension("loads.json")
    }

    /// Tells a store from one that was deleted and created again at the same place: a new file gets a new number.
    private var storeIdentity: String? {
        storeURL.flatMap(Self.fileNumber(of:))
    }

    /// Changes with every update of the app, also when a development build keeps its version.
    static var currentAppBuild: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(version)-\(build)-\(Bundle.main.executableURL.flatMap(fileNumber(of:)) ?? "")"
    }

    /// The file's number in the file system, which isn't used again (unlike its dates, it needs no privacy manifest entry).
    private static func fileNumber(of url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path), let number = attributes[.systemFileNumber] as? NSNumber
        else { return nil }
        return number.stringValue
    }
}
