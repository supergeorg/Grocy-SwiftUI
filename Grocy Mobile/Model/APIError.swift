//
//  APIError.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 06.12.25.
//

import Foundation

public enum APIError: Error, Equatable {
    var value: String? {
        return String(describing: self).components(separatedBy: "(").first
    }
    var displayMessage: String {
        if case .errorString(let description) = self {
            return description
        }
        if case .invalidServerURL = self {
            return String(localized: "The URL is invalid. Check it for typos and make sure that it starts with http:// or https://.")
        }
        if case .localNetworkRefused = self {
            return String(
                localized:
                    "The connection was refused. If your server is in your local network, allow Grocy Mobile to access the local network in the settings."
            )
        }
        return self.localizedDescription
    }
    public static func == (lhs: APIError, rhs: APIError) -> Bool {
        lhs.value == rhs.value
    }
    case internalError
    case serverError(error: Error)
    case serverError(errorMessage: String)
    case encodingError
    case invalidResponse
    case unsuccessful(error: Error)
    case errorString(description: String)
    case timeout
    case invalidEndpoint(endpoint: String)
    case decodingError(error: Error)
    case hassError(error: Error)
    case notLoggedIn(error: Error)
    /// A proxy in front of Grocy (Home Assistant, a reverse proxy) answered 502–504 because Grocy doesn't answer.
    case serverUnavailable(statusCode: Int)
    /// The saved server address can't be used for requests, for example because `http://` is missing or it contains a space.
    case invalidServerURL
    /// The system refused the connection although the device is online, probably because the app may not access the local network.
    case localNetworkRefused
}

/// True when a request ended because its task was cancelled, for example because the view that started it went away (#167).
/// A cancelled request isn't a failed one, so it shouldn't show an error.
nonisolated func isCancellation(_ error: Error) -> Bool {
    if error is CancellationError {
        return true
    }
    if let urlError = error as? URLError, urlError.code == .cancelled {
        return true
    }
    return false
}
