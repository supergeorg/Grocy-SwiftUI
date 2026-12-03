//
//  DueFilterActionsView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.26.
//

import SwiftUI

/// The quick filters of the calendar's next up agenda: one capsule per kind (products, below min. stock, chores, tasks, batteries) with its count.
struct DueFilterActionsView: View {
    @Binding var filteredKind: DueKind?
    var kinds: [DueKind]
    var counts: [DueKind: Int]
    /// Each kind's color (`DueKind.color(in:)`), so the capsules match the calendar and the Grocy web app.
    var colors: [DueKind: Color] = [:]

    var body: some View {
        FilterCapsuleBar {
            ForEach(kinds) { kind in
                let isSelected = filteredKind == kind
                Button {
                    withAnimation {
                        filteredKind = isSelected ? nil : kind
                    }
                } label: {
                    HStack(spacing: Spacing.xSmall) {
                        Image(systemName: kind.icon)
                            // Only the symbol in the kind's color: as text, light colors (yellow) are too faint to read.
                            .foregroundStyle(colors[kind] ?? kind.color)
                        if isSelected {
                            Text("\(Text(kind.title)): \(counts[kind] ?? 0)")
                                .transition(.blurReplace)
                        } else {
                            Text(String(counts[kind] ?? 0))
                                .bold()
                                .transition(.blurReplace)
                        }
                    }
                    // Each kind's symbol in its calendar color, as the stock overview's filters; the selected one also shows its name.
                    .foregroundStyle(.primary)
                }
                // A light tint of the same color, like the calendar's events.
                .filterCapsuleStyle(tint: (colors[kind] ?? kind.color).opacity(0.2))
                .accessibilityLabel(Text(kind.title))
                .accessibilityValue(Text(String(counts[kind] ?? 0)))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

#Preview {
    @Previewable @State var filteredKind: DueKind? = nil

    DueFilterActionsView(filteredKind: $filteredKind, kinds: DueKind.allCases, counts: [.chore: 3, .task: 1, .battery: 0])
}
