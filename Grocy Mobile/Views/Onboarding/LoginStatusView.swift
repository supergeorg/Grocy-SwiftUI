//
//  LoginStatusView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.25.
//

import SwiftData
import SwiftUI

struct LoginStatusView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) var colorScheme

    var isDemoMode: Bool = false

    enum LoginState {
        case loading, success, fail, unsupportedVersion, untrustedCertificate
    }

    @AppStorage("demoServerURL") var demoServerURL: String = GrocyAPP.DemoServers.noLanguage.rawValue
    @AppStorage(ServerVersionWarning.storageKey) private var serverVersionWarningShown: String = ""

    @State private var loginState: LoginState = .loading
    @State private var errorMessage: String? = nil
    /// The app may not be allowed to access the local network, so the settings are offered (#251).
    @State private var isLocalNetworkRefused: Bool = false
    /// The certificate the system refused, which the person can choose to trust for their own server (#195).
    @State private var untrustedCertificate: UntrustedCertificate? = nil

    init(isDemoMode: Bool = false) {
        self.isDemoMode = isDemoMode
    }

    /// For the previews: starts in a state, without logging in.
    init(previewState: LoginState, errorMessage: String? = nil, untrustedCertificate: UntrustedCertificate? = nil) {
        _loginState = State(initialValue: previewState)
        _errorMessage = State(initialValue: errorMessage)
        _untrustedCertificate = State(initialValue: untrustedCertificate)
    }

    /// Explains why the server isn't supported: an outdated server should be updated, a newer one hasn't been tested yet.
    private var unsupportedVersionMessage: LocalizedStringKey {
        let serverVersion = grocyVM.systemInfo?.grocyVersion.version ?? "?"
        let supportedVersions = GrocyAPP.supportedVersions.formatted(.list(type: .or))
        switch GrocyAPP.compatibility(of: grocyVM.systemInfo?.grocyVersion.version) {
        case .outdated:
            return
                "This server runs Grocy \(serverVersion). Grocy Mobile requires Grocy \(supportedVersions). Please update your server. You can continue anyway, but many features won't work."
        case .newer:
            return
                "This server runs Grocy \(serverVersion), which hasn't been tested with Grocy Mobile yet. The app supports Grocy \(supportedVersions). You can continue anyway, but some features might not work."
        case .supported, .unknown:
            return
                "The server version \(serverVersion) is currently unsupported by the app. You can use it anyways, but there can be problems."
        }
    }

    private func tryLogin() async {
        do {
            switch try await grocyVM.login(demoServerURL: isDemoMode ? demoServerURL : nil) {
            case .success:
                loginState = .success
                await grocyVM.enterApp(demo: isDemoMode)
            case .unsupportedVersion:
                loginState = .unsupportedVersion
            case .untrustedCertificate(let certificate):
                untrustedCertificate = certificate
                loginState = .untrustedCertificate
            }
        } catch {
            // Cancelled: the view is closing.
            guard !isCancellation(error) else { return }
            loginState = .fail
            isLocalNetworkRefused = (error as? APIError) == .localNetworkRefused
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
    }

    var body: some View {
        switch loginState {
        case .loading:
            ProgressView()
                .scaleEffect(2.0, anchor: .center)
                .progressViewStyle(.circular)
                .task({
                    await tryLogin()
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaBar(
                    edge: .bottom,
                    content: {
                        Button(
                            action: {
                                grocyVM.cancelAllURLSessionTasks()
                                dismiss()
                            },
                            label: {
                                Label("Cancel", systemImage: MySymbols.cancel)
                                    .frame(maxWidth: .infinity)
                            }
                        )
                        // Cancelling isn't destructive, so it uses the standard (not a red) glass style.
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                )
        case .success:
            Label("Success", systemImage: MySymbols.success)
                .font(.title2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.green)
        case .fail:
            ContentUnavailableView(
                label: {
                    Text("Connection to server failed.")
                },
                description: {
                    Text(isDemoMode ? demoServerURL : grocyVM.selectedServerProfile?.grocyServerURL ?? "?")
                        .italic()
                    Text(errorMessage ?? "")
                },
                actions: {
                    Button(
                        action: {
                            // Logs in like the first time, so it can be cancelled and doesn't run twice.
                            loginState = .loading
                        },
                        label: {
                            Label("Try again", systemImage: MySymbols.reload)
                                .frame(maxWidth: .infinity)
                        }
                    )
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    if isLocalNetworkRefused, let settingsURL = LocalNetworkAccess.settingsURL {
                        Button(
                            action: {
                                openURL(settingsURL)
                            },
                            label: {
                                Label("Open Settings", systemImage: MySymbols.settings)
                                    .frame(maxWidth: .infinity)
                            }
                        )
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            )
            .background(.red.opacity(colorScheme == .dark ? 0.3 : 1.0))
        case .untrustedCertificate:
            ContentUnavailableView(
                label: {
                    Label("Untrusted certificate", systemImage: MySymbols.warning)
                },
                description: {
                    Text(
                        "This device doesn't trust the certificate of \(untrustedCertificate?.host ?? "?"), for example because it's self-signed. Only trust it if this is your own server and the fingerprint matches its certificate."
                    )
                    if let summary = untrustedCertificate?.summary {
                        Text(summary)
                            .bold()
                    }
                    Text("SHA-256 fingerprint")
                    Text(untrustedCertificate?.fingerprint ?? "")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                },
                actions: {
                    Button(
                        action: {
                            if let untrustedCertificate {
                                grocyVM.trustCertificate(untrustedCertificate)
                            }
                            loginState = .loading
                        },
                        label: {
                            Label("Trust this certificate", systemImage: MySymbols.success)
                                .frame(maxWidth: .infinity)
                        }
                    )
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    Button(
                        action: {
                            dismiss()
                        },
                        label: {
                            Label("Cancel", systemImage: MySymbols.cancel)
                                .frame(maxWidth: .infinity)
                        }
                    )
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.yellow.opacity(colorScheme == .dark ? 0.3 : 1.0))
        case .unsupportedVersion:
            ContentUnavailableView(
                label: {
                    Label("Incompatible server", systemImage: MySymbols.warning)
                },
                description: {
                    Text(unsupportedVersionMessage)
                },
                actions: {
                    Button(
                        action: {
                            // The user saw the warning here, so don't repeat it when the app opens.
                            serverVersionWarningShown = ServerVersionWarning.shownKey(
                                appVersion: WhatsNew.appVersion,
                                serverVersion: grocyVM.systemInfo?.grocyVersion.version ?? ""
                            )
                            Task {
                                await grocyVM.enterApp(demo: isDemoMode)
                            }
                        },
                        label: {
                            HStack(alignment: .center) {
                                Text("Continue anyway")
                                Image(systemName: MySymbols.forward)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    )
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.yellow.opacity(colorScheme == .dark ? 0.3 : 1.0))
        }
    }
}

#Preview("Loading", traits: .previewData) {
    LoginStatusView(previewState: .loading)
}

#Preview("Success", traits: .previewData) {
    LoginStatusView(previewState: .success)
}

#Preview("Fail", traits: .previewData) {
    LoginStatusView(previewState: .fail, errorMessage: "Error message")
}

#Preview("UntrustedCertificate", traits: .previewData) {
    LoginStatusView(
        previewState: .untrustedCertificate,
        untrustedCertificate: UntrustedCertificate(
            host: "grocy.local",
            fingerprint: "3F:2A:9C:11:5E:D0:47:B8:A2:6C:90:1D:E4:73:08:BB:5A:C1:FE:22:67:9D:0E:84:31:C6:7B:A5:12:F0:4E:9D",
            summary: "grocy.local"
        )
    )
}

#Preview("UnsupportedVersion", traits: .previewData) {
    LoginStatusView(previewState: .unsupportedVersion)
}
