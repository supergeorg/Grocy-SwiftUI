//
//  PrintCommands.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import SwiftUI

/// Prints what the window shows: the shopping list (with its print options) or a recipe.
struct PrintAction {
    let action: () -> Void

    func callAsFunction() {
        action()
    }
}

extension FocusedValues {
    /// Set by the screens that can be printed, for File > Print (⌘P).
    @Entry var printAction: PrintAction?
}

/// File > Print (⌘P) on the Mac and with a keyboard on the iPad, enabled where the window shows something to print.
struct PrintCommands: Commands {
    @FocusedValue(\.printAction) private var printAction

    var body: some Commands {
        CommandGroup(replacing: .printItem) {
            Button("Print…") {
                printAction?()
            }
            .keyboardShortcut("p")
            .disabled(printAction == nil)
        }
    }
}
