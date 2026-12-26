//
//  StatusRowBackground.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 14.12.26.
//

import SwiftUI

extension EnvironmentValues {
    /// Whether the list row has a status color as its background. Set by `statusRowBackground`.
    @Entry var isOnStatusColor = false
}

extension View {
    /// A list row's background in a status color (due soon, overdue, …) that follows a switch between light and dark
    /// mode while the list is shown. With `listRowBackground(color)`, rows on screen kept the light color, with the dark
    /// mode's white text on it, until the app was relaunched or the row changed. A new background view for each color
    /// scheme is drawn again. Without a color, the row keeps the list's own background.
    func statusRowBackground(_ color: Color?) -> some View {
        modifier(StatusRowBackground(color: color))
    }

    /// The color of a list row's small, secondary texts: grey, but the full text color on a status color, where grey has
    /// too little contrast to read small text.
    func rowDetailForeground() -> some View {
        modifier(RowDetailForeground())
    }
}

private struct RowDetailForeground: ViewModifier {
    @Environment(\.isOnStatusColor) private var isOnStatusColor

    func body(content: Content) -> some View {
        content.foregroundStyle(isOnStatusColor ? .primary : .secondary)
    }
}

private struct StatusRowBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    let color: Color?

    func body(content: Content) -> some View {
        let content = content.environment(\.isOnStatusColor, color != nil)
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
