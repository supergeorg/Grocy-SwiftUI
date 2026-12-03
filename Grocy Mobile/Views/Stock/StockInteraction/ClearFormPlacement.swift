//
//  ClearFormPlacement.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 28.11.26.
//

import SwiftUI

extension ToolbarItemPlacement {
    /// Where the stock interaction, chore tracking and battery tracking forms put their "Clear" button: away from the action.
    /// On iOS it's the cancellation place, at the other end of the bar. A Mac window puts the cancellation and primary places
    /// next to each other, so there it's a primary item of its own, kept apart from the actions by a fixed spacer.
    /// A Mac sheet only shows the cancellation, destructive and confirmation places, so there it's the destructive place.
    static func clearFormAction(inSheet: Bool) -> ToolbarItemPlacement {
        #if os(macOS)
            inSheet ? .destructiveAction : .primaryAction
        #else
            .cancellationAction
        #endif
    }

    /// Where these forms put their actions (purchase, consume, track, …): primary items, which keep their place in
    /// iPhone Duo's vertical bar and their spacers in a Mac window. A Mac sheet doesn't show primary items,
    /// so there they're confirmation items.
    static func formCommitAction(inSheet: Bool) -> ToolbarItemPlacement {
        #if os(macOS)
            inSheet ? .confirmationAction : .primaryAction
        #else
            .primaryAction
        #endif
    }
}
