//
//  ClearFormPlacement.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 28.11.26.
//

import SwiftUI

extension ToolbarItemPlacement {
    /// Where the stock interaction, chore tracking and battery tracking forms put their "Clear" button: away from the action.
    /// On iOS it's the cancellation place, at the other end of the bar. A Mac sheet only shows the cancellation,
    /// destructive and confirmation places, as buttons at its bottom, so there it's the destructive place at the leading edge.
    static var clearFormAction: ToolbarItemPlacement {
        #if os(macOS)
            .destructiveAction
        #else
            .cancellationAction
        #endif
    }

    /// Where these forms put their action (purchase, consume, track, …). A Mac sheet doesn't show primary items,
    /// so there it's the confirmation place. On iOS it stays a primary item, which keeps its place in iPhone Duo's vertical bar.
    static var formCommitAction: ToolbarItemPlacement {
        #if os(macOS)
            .confirmationAction
        #else
            .primaryAction
        #endif
    }
}
