//
//  CalendarPeriodBar.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// The previous and next buttons around the shown month, week or day, like the meal plan's period bar. Away from
/// today, a "Today" capsule grows out of the next button.
struct CalendarPeriodBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var mode: CalendarMode
    var title: String
    var showsToday: Bool
    /// Where the next title comes in from.
    var moveEdge: Edge
    var move: (Int) -> Void
    var showToday: () -> Void

    private var previousTitle: LocalizedStringKey {
        switch mode {
        case .month: "Previous month"
        case .week: "Previous week"
        case .day, .nextUp: "Previous day"
        }
    }

    private var nextTitle: LocalizedStringKey {
        switch mode {
        case .month: "Next month"
        case .week: "Next week"
        case .day, .nextUp: "Next day"
        }
    }

    var body: some View {
        GlassEffectContainer(spacing: Spacing.large) {
            HStack(spacing: Spacing.small) {
                Button(action: { move(-1) }) {
                    Label(previousTitle, systemImage: MySymbols.previousWeek)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Sizes.minimumHitTarget, minHeight: Sizes.minimumHitTarget)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // The full width, so the old title slides out of the bar instead of over the new one.
                    .frame(maxWidth: .infinity)
                    .id(title)
                    .transition(.push(from: moveEdge))
                    .clipped()
                    .accessibilityAddTraits(.isHeader)

                if !showsToday {
                    Button(action: showToday) {
                        Text("Today")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, Spacing.xSmall)
                            .frame(minHeight: Sizes.minimumHitTarget)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut("t", modifiers: .command)
                    .transition(ScaleTransition(0.6, anchor: .trailing).combined(with: OpacityTransition()))
                }

                Button(action: { move(1) }) {
                    Label(nextTitle, systemImage: MySymbols.nextWeek)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Sizes.minimumHitTarget, minHeight: Sizes.minimumHitTarget)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.rightArrow, modifiers: .command)
            }
            .padding(.horizontal, Spacing.large)
        }
        .animation(reduceMotion ? nil : .snappy, value: showsToday)
    }
}

#Preview(traits: .previewData) {
    CalendarPeriodBar(mode: .month, title: "November 2026", showsToday: false, moveEdge: .trailing, move: { _ in }, showToday: {})
}
