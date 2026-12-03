//
//  ServerStatusView.swift
//  Grocy Mobile
//

import SwiftUI

extension ConnectionProblem {
    var title: LocalizedStringKey {
        switch self {
        case .offline: "No internet connection"
        case .serverUnreachable: "Server not reachable"
        case .serverError: "Server error"
        }
    }

    var symbol: String {
        switch self {
        case .offline: MySymbols.offline
        case .serverUnreachable: MySymbols.serverUnreachable
        case .serverError: MySymbols.warning
        }
    }
}

/// Says that the server can't be used right now and how old the shown data is. Tapping it tries again.
///
/// Small and out of the way, but shown on every screen for as long as the problem lasts: in the tab bar's accessory
/// (`serverStatusAccessory()`) or at the bottom of the sidebar (`serverStatusBar()`).
/// The app also tries again by itself every 30 seconds, when the network comes back and when it becomes active.
struct ServerStatusView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @State private var isRetrying = false

    var body: some View {
        if let problem = grocyVM.connectionProblem {
            Button {
                Task {
                    isRetrying = true
                    await grocyVM.checkServerConnection()
                    isRetrying = false
                }
            } label: {
                HStack(spacing: Spacing.small) {
                    Image(systemName: problem.symbol)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(problem.title)
                            .font(.subheadline.weight(.semibold))
                        // Updates itself, so "2 minutes ago" doesn't stand still.
                        TimelineView(.everyMinute) { _ in
                            Group {
                                if let lastContact = grocyVM.lastServerContact {
                                    Text("Updated \(lastContact, format: .relative(presentation: .named))")
                                } else {
                                    Text("Showing saved data")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isRetrying ? MySymbols.progress : MySymbols.reload)
                        .symbolEffect(.variableColor.iterative, isActive: isRetrying)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Tries to reach the server again"))
        }
    }
}

extension View {
    #if os(iOS)
        /// Shows the server status in the tab bar's accessory while there's a connection problem, and nothing otherwise.
        func serverStatusAccessory(isShown: Bool) -> some View {
            tabViewBottomAccessory(isEnabled: isShown) {
                ServerStatusView()
                    .padding(.horizontal, Spacing.large)
            }
        }
    #endif

    /// Shows the server status in a glass capsule below the content while there's a connection problem,
    /// for the sidebar navigation (iPad, iPhone and Mac), which has no tab bar.
    func serverStatusBar(isShown: Bool) -> some View {
        modifier(ServerStatusBarModifier(isShown: isShown))
    }
}

private struct ServerStatusBarModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isShown: Bool

    func body(content: Content) -> some View {
        // A bar of the navigation layer, so the system draws the scroll edge effect under it.
        content.safeAreaBar(edge: .bottom) {
            if isShown {
                ServerStatusView()
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.small)
                    // Interactive: tapping the capsule tries again, so the glass reacts to the touch.
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, Spacing.large)
                    .padding(.bottom, Spacing.small)
                    // Without an animation under Reduce Motion, so it appears without moving.
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: isShown)
    }
}

#Preview(traits: .previewData) {
    ServerStatusView()
        .padding()
}
