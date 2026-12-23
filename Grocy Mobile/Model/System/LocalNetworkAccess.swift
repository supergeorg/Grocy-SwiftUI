//
//  LocalNetworkAccess.swift
//  Grocy Mobile
//

import Foundation

#if os(iOS)
    import UIKit
#endif

/// The system's Local Network permission during the login.
///
/// The first request to a server in the local network makes the system ask for the permission, and it may fail that request
/// at once, before the person has answered (Apple's TN3179). It fails the same way when the permission is denied. In both
/// cases the error says that there's no internet connection, although the device is online (#251).
enum LocalNetworkAccess {
    /// How often the login is tried again while the person may be answering the system's question, one second apart.
    static let maxRetries = 15

    /// Whether the system may have refused the request because of the permission. There's no API to ask for the permission's
    /// state, so this is the best guess: "no internet connection" on a device that is online.
    static func mayBeRefused(_ error: Error, isDeviceOnline: Bool) -> Bool {
        isDeviceOnline && (error as? URLError)?.code == .notConnectedToInternet
    }

    /// Runs the operation, and again while the permission may be missing.
    /// - Throws: `APIError.localNetworkRefused` when it still may be missing after all retries, or the operation's other errors.
    static func retrying<T>(
        maxRetries: Int = Self.maxRetries,
        delay: Duration = .seconds(1),
        isDeviceOnline: () -> Bool,
        operation: () async throws -> T
    ) async throws -> T {
        var retries = 0
        while true {
            do {
                return try await operation()
            } catch {
                guard mayBeRefused(error, isDeviceOnline: isDeviceOnline()) else { throw error }
                guard retries < maxRetries else { throw APIError.localNetworkRefused }
                retries += 1
                // Also ends the login when the person cancels it.
                try await Task.sleep(for: delay)
            }
        }
    }

    /// The settings where the person allows the access.
    static var settingsURL: URL? {
        #if os(macOS)
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
        #else
            URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}
