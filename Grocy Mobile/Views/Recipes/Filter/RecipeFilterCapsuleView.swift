//
//  RecipeFilterCapsuleView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.02.26.
//

import SwiftData
import SwiftUI

struct RecipeFilterCapsuleView: View {
    var num: Int?
    @Binding var filteredStatus: RecipeStatus
    var ownFilteredStatus: RecipeStatus
    var color: Color
    var backgroundColor: Color

    private var isSelected: Bool {
        filteredStatus == ownFilteredStatus
    }

    var body: some View {
        Button(action: {
            withAnimation {
                if filteredStatus == ownFilteredStatus {
                    filteredStatus = .all
                } else {
                    filteredStatus = ownFilteredStatus
                }
            }
        }) {
            HStack(spacing: Spacing.xSmall) {
                Image(systemName: ownFilteredStatus.getIconName())
                    // Only the symbol in the status color: as text, the lighter colors (yellow) are too faint to read.
                    .foregroundStyle(color)
                Text(String(num ?? 0))
                    .bold()
                if isSelected {
                    // Show full text
                    Text(ownFilteredStatus.rawValue)
                        .transition(.blurReplace)
                }
            }
            .foregroundStyle(.primary)
        }
        .filterCapsuleStyle(tint: backgroundColor)
        // Without the selected text, the capsule only shows a number, so VoiceOver gets the full description.
        .accessibilityLabel(Text(ownFilteredStatus.rawValue))
        .accessibilityValue(Text(String(num ?? 0)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var filteredStatus: RecipeStatus = .all

    RecipeFilterCapsuleView(filteredStatus: $filteredStatus, ownFilteredStatus: .all, color: .white, backgroundColor: Color(.GrocyColors.grocyBlue))
}
