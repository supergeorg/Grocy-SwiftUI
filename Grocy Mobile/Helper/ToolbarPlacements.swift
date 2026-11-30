//
//  ToolbarPlacements.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

// The toolbar layout of every overview: what changes which items the list shows (filter, sort, show done, layout or
// period pickers) goes in `.navigation`, at the leading edge; what does something (create, stock actions, share, …) in
// `.primaryAction`, at the trailing edge. A journal or log button sits between them, in `.journal`.

extension ToolbarItemPlacement {
    /// The button that opens a journal or log. A Mac window shows it in the center of the toolbar, the place the HIG gives
    /// "common, useful controls", between the list's options and its actions. An iPhone or iPad bar has its title there,
    /// so it's the first trailing item, in a group of its own before the actions.
    static var journal: ToolbarItemPlacement {
        #if os(macOS)
            .principal
        #else
            .primaryAction
        #endif
    }
}
