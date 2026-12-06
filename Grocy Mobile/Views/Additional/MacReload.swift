//
//  MacReload.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 06.12.26.
//

import SwiftUI

#if os(macOS)
    /// The Reload button of an overview or journal on the Mac, whose lists and tables can't be pulled to refresh: ⌘R,
    /// like Safari's Reload and the app log's. Declare it in the view's own toolbar right before its primary actions, so
    /// it's the first trailing item, kept apart from the actions by a spacer (`separated`). The view keeps `.refreshable`
    /// with the same action for iOS.
    struct MacReloadToolbarItems: ToolbarContent {
        /// Whether a spacer follows, for a toolbar with actions after it.
        var separated = true
        let action: @Sendable () async -> Void

        var body: some ToolbarContent {
            ToolbarItem(placement: .primaryAction) {
                MacReloadButton(action: action)
            }
            if separated {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
        }
    }

    /// Reloads the data. While it reloads, it shows the progress and can't be pressed again.
    private struct MacReloadButton: View {
        let action: @Sendable () async -> Void

        @State private var isReloading = false

        var body: some View {
            Button {
                isReloading = true
                Task {
                    await action()
                    isReloading = false
                }
            } label: {
                Label("Reload", systemImage: isReloading ? MySymbols.progress : MySymbols.reload)
                    .symbolEffect(.variableColor.iterative, isActive: isReloading)
                    .macHelp("Reload")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(isReloading)
        }
    }
#endif
