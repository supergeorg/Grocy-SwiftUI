//
//  StatusRowBackground.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 14.12.26.
//

import SwiftUI

extension View {
    /// A list row's background in a status color (due soon, overdue, …) that follows a switch between light and dark
    /// mode while the list is shown. With `listRowBackground(color)`, rows on screen kept the light color, with the dark
    /// mode's white text on it, until the app was relaunched or the row changed. A new background view for each color
    /// scheme is drawn again. Without a color, the row keeps the list's own background.
    func statusRowBackground(_ color: Color?) -> some View {
        modifier(StatusRowBackground(color: color))
    }
}

private struct StatusRowBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    let color: Color?

    func body(content: Content) -> some View {
        #if os(iOS)
            // Without a branch: with one, a list builds the rows of all its elements to count them (see `StockTableRow`).
            // Never nil: a background that starts as nil and gets its color later keeps it when the color scheme changes.
            // Without a status, it's the color of the list's own rows.
            content.listRowBackground(Rectangle().fill(color ?? Color(.secondarySystemGroupedBackground)).id(colorScheme))
        #else
            if let color {
                content.listRowBackground(Rectangle().fill(color).id(colorScheme))
            } else {
                content
            }
        #endif
    }
}
