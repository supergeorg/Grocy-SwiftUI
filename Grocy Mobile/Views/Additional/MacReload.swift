//
//  MacReload.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 06.12.26.
//

import SwiftUI

#if os(macOS)
    /// The Reload button of an overview or journal on the Mac, whose tables can't be pulled to refresh: ⌘R, like Safari's
    /// Reload and the app log's. Shown only while the view shows its table (`isShown`).
    /// Declare it in the view's own toolbar right before its primary actions, so it's the first trailing item, kept apart
    /// from the actions by a spacer (`separated`). The view keeps `.refreshable` with the same action for iOS.
    struct MacReloadToolbarItems: ToolbarContent {
        var isShown: Bool
        /// Whether a spacer follows, for a toolbar with actions after it.
        var separated: Bool
        let action: @Sendable () async -> Void

        init(isShown: Bool, separated: Bool = true, action: @escaping @Sendable () async -> Void) {
            self.isShown = isShown
            self.separated = separated
            self.action = action
        }

        var body: some ToolbarContent {
            if isShown {
                ToolbarItem(placement: .primaryAction) {
                    MacReloadButton(action: action)
                }
                if separated {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }
            }
        }
    }

    /// Reloads the data. Its arrows turn while it reloads (the symbol effect for an ongoing process, which the system
    /// stops with Reduce Motion), at double speed, as a turn at the default speed takes long for a short reload. When
    /// the reload ends, the arrows finish the turn they're in and stop. Pressing it again meanwhile does nothing. It isn't disabled while it reloads, as the
    /// dimmed symbol would hide the animation.
    private struct MacReloadButton: View {
        let action: @Sendable () async -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @State private var isReloading = false

        var body: some View {
            Button {
                guard !isReloading else { return }
                isReloading = true
                Task {
                    await grocyVM.refresh { await action() }
                    isReloading = false
                }
            } label: {
                Label("Reload", systemImage: MySymbols.reload)
                    .symbolEffect(.rotate.clockwise, options: .speed(2), isActive: isReloading)
                    .macHelp("Reload")
            }
            .keyboardShortcut("r", modifiers: .command)
        }
    }
#endif
