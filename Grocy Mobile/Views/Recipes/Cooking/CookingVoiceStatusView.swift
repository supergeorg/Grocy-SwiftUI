//
//  CookingVoiceStatusView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.12.26.
//

import SwiftUI

/// Floats above the bottom of the cooking mode while the voice control is on: whether it listens or speaks, what it
/// heard, and which commands it understands. Shows why it can't run, if it can't.
struct CookingVoiceStatusView: View {
    var voiceControl: CookingVoiceControl

    var body: some View {
        if voiceControl.state != .off {
            HStack(spacing: Spacing.small) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(voiceControl.state == .unavailable ? Color(.GrocyColors.grocyRed) : Color.accentColor)
                    .symbolEffect(.variableColor.iterative, isActive: voiceControl.state == .listening || voiceControl.state == .speaking)
                    .accessibilityHidden(true)
                message
                    .font(.subheadline)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
            .frame(minHeight: Sizes.minimumHitTarget)
            .glassEffect(.regular, in: .capsule)
            .frame(maxWidth: Sizes.cookingReadableWidth)
            .padding(.horizontal)
            .padding(.top, Spacing.small)
            .accessibilityElement(children: .combine)
            .animation(.default, value: voiceControl.heard)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var symbol: String {
        switch voiceControl.state {
        case .speaking: MySymbols.readAloud
        case .unavailable: MySymbols.voiceControlUnavailable
        case .off, .starting, .listening: MySymbols.voiceControlOn
        }
    }

    @ViewBuilder
    private var message: some View {
        switch voiceControl.state {
        case .unavailable:
            if let problem = voiceControl.problem {
                Text(problem)
            } else {
                Text("Voice control isn't available.")
            }
        case .listening where !voiceControl.heard.isEmpty:
            Text(verbatim: "“\(voiceControl.heard)”")
        default:
            Text("Say “Next”, “Back”, “Repeat”, “How much …?” or “Timer”.")
                .foregroundStyle(.secondary)
        }
    }
}

#Preview(traits: .previewData) {
    CookingVoiceStatusView(voiceControl: CookingVoiceControl())
}
