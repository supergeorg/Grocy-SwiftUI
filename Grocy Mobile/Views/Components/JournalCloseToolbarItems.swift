//
//  JournalCloseToolbarItems.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 08.12.26.
//

import SwiftUI

/// The Close button of a journal shown as a sheet. On an iPhone or iPad it's the first item at the leading edge, in a
/// group of its own, apart from the filter and sort buttons (`.listOptions`) that follow it: declared before them, in
/// the same placement, so the bar keeps this order. On a Mac, where a journal is a window, it's the cancellation action.
struct JournalCloseToolbarItems: ToolbarContent {
    let dismiss: DismissAction

    var body: some ToolbarContent {
        #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                closeButton
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        #else
            ToolbarItem(placement: .cancellationAction) {
                closeButton
            }
        #endif
    }

    private var closeButton: some View {
        Button(role: .close) {
            dismiss()
        }
        .keyboardShortcut(.cancelAction)
    }
}
