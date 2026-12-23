//
//  GrocyViewModel+Login.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import SwiftData

/// How logging in to a server ended, apart from an error.
enum LoginOutcome: Equatable {
    /// The server is supported and the user is loaded; `enterApp(demo:)` opens the app.
    case success
    /// The server runs a Grocy version the app doesn't support; the person can continue anyway.
    case unsupportedVersion
    /// The system refused the certificate of the person's own server; the person can choose to trust it (#195).
    case untrustedCertificate(UntrustedCertificate)
}

extension GrocyViewModel {
    /// Logs in to the demo server or the selected server profile: checks the server, loads the current user and keeps
    /// their name and picture in the profile, then checks the Grocy version.
    /// - Parameter demoServerURL: The demo server to use, or `nil` for the selected profile.
    /// - Throws: When the server can't be reached or refuses the login (other than by its certificate).
    func login(demoServerURL: String?) async throws -> LoginOutcome {
        do {
            if let demoServerURL {
                try await checkServer(
                    baseURL: demoServerURL,
                    apiKey: "",
                    useHassIngress: false,
                    hassToken: "",
                    isDemoMode: true,
                    customHeaders: []
                )
            } else if let profile = selectedServerProfile {
                // The first request to a server in the local network makes the system ask for the permission.
                try await LocalNetworkAccess.retrying(
                    isDeviceOnline: { isDeviceOnline },
                    operation: {
                        try await checkServer(
                            baseURL: profile.grocyServerURL,
                            apiKey: profile.grocyAPIKey,
                            useHassIngress: profile.useHassIngress,
                            hassToken: profile.hassToken,
                            isDemoMode: false,
                            customHeaders: profile.customHeaders ?? [],
                            trustedCertificateFingerprint: profile.trustedCertificateFingerprint
                        )
                    }
                )
            }
        } catch {
            // A refused certificate of the person's own server can be trusted. The demo servers have valid certificates.
            if demoServerURL == nil, error is URLError, let certificate = grocyApi.untrustedCertificate {
                return .untrustedCertificate(certificate)
            }
            throw error
        }
        await requestData(additionalObjects: [.current_user])
        try await keepCurrentUserInProfile()
        return GrocyAPP.supportedVersions.contains(systemInfo?.grocyVersion.version ?? "") ? .success : .unsupportedVersion
    }

    /// The profile shows who is logged in: their user name, display name and picture.
    private func keepCurrentUserInProfile() async throws {
        selectedServerProfile?.userName = currentUser?.username ?? ""
        selectedServerProfile?.displayName = currentUser?.displayName ?? ""
        if let pictureFileName = currentUser?.pictureFileName,
            let base64Encoded = pictureFileName.data(using: .utf8)?.base64EncodedString(options: Data.Base64EncodingOptions(rawValue: 0))
        {
            // Only for the profile list: a picture that can't be loaded mustn't stop the login.
            do {
                if let pictureData = try await getPicture(.userPictures, fileName: base64Encoded) {
                    selectedServerProfile?.profilePicture = pictureData
                }
            } catch {
                GrocyLogger.warning("Loading the user's picture for the profile failed. \(error)")
            }
        }
        try selectedServerProfile?.modelContext?.save()
    }

    /// Trusts the certificate the system refused, for the selected profile only. The next login accepts it.
    func trustCertificate(_ certificate: UntrustedCertificate) {
        selectedServerProfile?.trustedCertificateFingerprint = certificate.fingerprint
        try? selectedServerProfile?.modelContext?.save()
    }

    /// Opens the app after a login, in the demo or the normal mode.
    func enterApp(demo: Bool) async {
        if demo {
            setDemoModus()
        } else {
            await setLoginModus()
        }
    }
}
