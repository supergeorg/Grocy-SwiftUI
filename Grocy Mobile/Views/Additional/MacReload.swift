//
//  MacReload.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 06.12.26.
//

import SwiftUI

extension View {
    /// Pull to refresh on iOS, and on the Mac, whose lists and tables can't be pulled, a Reload button in the toolbar
    /// with ⌘R, like Safari's Reload and the app log's. Use it in place of `.refreshable` on the overviews and journals.
    /// Apply it where `.refreshable` was, before `.floatingTopBar` (see there).
    func refreshableWithMacReload(action: @escaping @Sendable () async -> Void) -> some View {
        #if os(macOS)
            refreshable(action: action)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        MacReloadButton(action: action)
                    }
                }
        #else
            refreshable(action: action)
        #endif
    }
}

#if os(macOS)
    /// Reloads the data of an overview. While it reloads, it shows the progress and can't be pressed again.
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
