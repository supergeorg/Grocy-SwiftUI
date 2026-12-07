//
//  CookingModeLiveActivity.swift
//  Grocy Widget
//
//  Created by Georg Meißner on 07.12.26.
//

#if os(iOS)
    import ActivityKit
    import AppIntents
    import SwiftUI
    import WidgetKit

    /// The open cooking mode on the Lock Screen, in the Dynamic Island and in the Apple Watch's Smart Stack: the recipe,
    /// the current step and the next timer, with Back and Next buttons (`TurnCookingPageIntent`). The app starts,
    /// updates and ends it (`CookingLiveActivityController`). A running timer also has its own Live Activity
    /// (`CookingTimerLiveActivity`), which alerts; this one only shows the next one's time.
    struct CookingModeLiveActivity: Widget {
        private static let tint = Color(.GrocyColors.grocyGreen)

        var body: some WidgetConfiguration {
            ActivityConfiguration(for: CookingActivityAttributes.self) { context in
                CookingModeActivityView(attributes: context.attributes, state: context.state)
                    .environment(\.locale, WidgetSharedStore.locale)
                    .activityBackgroundTint(nil)
            } dynamicIsland: { context in
                DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        CookingModeIcon(state: context.state)
                            .font(.title2)
                            .foregroundStyle(Self.tint)
                            .padding(.leading, Spacing.xxSmall)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        if let timerEndDate = context.state.timerEndDate {
                            CookingModeTimerText(endDate: timerEndDate)
                                .font(.title3.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Self.tint)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: Sizes.cookingModeTimerWidth)
                        }
                    }
                    DynamicIslandExpandedRegion(.center) {
                        CookingModeTitle(attributes: context.attributes, state: context.state)
                            .environment(\.locale, WidgetSharedStore.locale)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        VStack(alignment: .leading, spacing: Spacing.small) {
                            CookingModeStepText(state: context.state, lineLimit: 2)
                            CookingModeButtons(state: context.state, tint: Self.tint)
                        }
                        .environment(\.locale, WidgetSharedStore.locale)
                    }
                } compactLeading: {
                    CookingModeIcon(state: context.state)
                        .foregroundStyle(Self.tint)
                } compactTrailing: {
                    CookingModeCompactTrailing(state: context.state)
                        .foregroundStyle(Self.tint)
                } minimal: {
                    CookingModeIcon(state: context.state)
                        .foregroundStyle(Self.tint)
                }
                .keylineTint(Self.tint)
            }
            .supplementalActivityFamilies([.small])
        }
    }

    // MARK: - Lock Screen and Smart Stack

    private struct CookingModeActivityView: View {
        @Environment(\.activityFamily) private var activityFamily
        @Environment(\.isLuminanceReduced) private var isLuminanceReduced

        var attributes: CookingActivityAttributes
        var state: CookingActivityAttributes.ContentState

        private let tint = Color(.GrocyColors.grocyGreen)

        var body: some View {
            switch activityFamily {
            case .small:
                // The Apple Watch's Smart Stack: no room for the step's text or buttons.
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    CookingModeTitle(attributes: attributes, state: state)
                    if let timerEndDate = state.timerEndDate {
                        Label {
                            CookingModeTimerText(endDate: timerEndDate)
                                .monospacedDigit()
                        } icon: {
                            Image(systemName: MySymbols.timer)
                        }
                        .font(.headline)
                        .foregroundStyle(tint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.small)
            default:
                VStack(alignment: .leading, spacing: Spacing.small) {
                    HStack(alignment: .firstTextBaseline) {
                        CookingModeTitle(attributes: attributes, state: state)
                        Spacer()
                        if let timerEndDate = state.timerEndDate {
                            Label {
                                CookingModeTimerText(endDate: timerEndDate)
                                    .monospacedDigit()
                                    .multilineTextAlignment(.trailing)
                            } icon: {
                                Image(systemName: MySymbols.timer)
                            }
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(tint)
                            .frame(maxWidth: Sizes.cookingModeTimerWidth, alignment: .trailing)
                        }
                    }
                    CookingModeStepText(state: state, lineLimit: 3)
                    // Always On: no buttons or progress bar, only what's needed to read the step.
                    if !isLuminanceReduced {
                        ProgressView(value: Double(state.page), total: Double(max(state.finishPage, 1)))
                            .tint(tint)
                            .accessibilityHidden(true)
                        CookingModeButtons(state: state, tint: tint)
                    }
                }
                .padding()
            }
        }
    }

    // MARK: - Parts

    /// The recipe, and the page: "Mise en place", "Step 2 of 5" or "Finished".
    private struct CookingModeTitle: View {
        var attributes: CookingActivityAttributes
        var state: CookingActivityAttributes.ContentState

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(attributes.recipeName)
                    .font(.headline)
                    .lineLimit(1)
                CookingModePageTitle(state: state)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private struct CookingModePageTitle: View {
        var state: CookingActivityAttributes.ContentState

        var body: some View {
            if state.page == 0 {
                Text("Mise en place")
            } else if state.isStep {
                Text("Step \(state.page) of \(state.stepCount)")
            } else {
                Text("Finished")
            }
        }
    }

    /// The current step's title and text, or what the mise en place and finish pages say.
    private struct CookingModeStepText: View {
        var state: CookingActivityAttributes.ContentState
        var lineLimit: Int

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                if state.isStep {
                    if let stepTitle = state.stepTitle {
                        Text(stepTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    if let stepText = state.stepText {
                        Text(stepText)
                            .font(.subheadline)
                            .lineLimit(lineLimit)
                    }
                } else if state.page == 0 {
                    Text("Get all ingredients ready before you start cooking.")
                        .font(.subheadline)
                        .lineLimit(lineLimit)
                } else {
                    Text("Enjoy your meal!")
                        .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Back and Next, which turn the page in the app (also while it's in the background).
    private struct CookingModeButtons: View {
        var state: CookingActivityAttributes.ContentState
        var tint: Color

        var body: some View {
            HStack {
                Button(intent: TurnCookingPageIntent(forward: false)) {
                    Label("Back", systemImage: MySymbols.previousStep)
                        .frame(maxWidth: .infinity)
                }
                .disabled(state.page == 0)
                Button(intent: TurnCookingPageIntent(forward: true)) {
                    Label("Next", systemImage: MySymbols.nextStep)
                        .frame(maxWidth: .infinity)
                }
                .tint(tint)
                .disabled(state.page >= state.finishPage)
            }
            .buttonStyle(.bordered)
            .font(.subheadline.weight(.semibold))
        }
    }

    /// The symbol of the page: the mise en place checklist, the pan while cooking, the plate when finished.
    private struct CookingModeIcon: View {
        var state: CookingActivityAttributes.ContentState

        var body: some View {
            Image(systemName: symbol)
                .accessibilityLabel(Text("Cooking mode"))
        }

        private var symbol: String {
            if state.page == 0 { return MySymbols.miseEnPlace }
            return state.isStep ? MySymbols.cooking : MySymbols.cookingFinished
        }
    }

    /// The next timer's time, or else the step ("2/5").
    private struct CookingModeCompactTrailing: View {
        var state: CookingActivityAttributes.ContentState

        var body: some View {
            if let timerEndDate = state.timerEndDate {
                CookingModeTimerText(endDate: timerEndDate)
                    .monospacedDigit()
                    .frame(maxWidth: Sizes.cookingTimerCompactWidth)
            } else if state.isStep {
                Text(verbatim: "\(state.page)/\(state.stepCount)")
                    .monospacedDigit()
            }
        }
    }

    /// Counts down to the timer's end; stays at zero once it's done (the timer's own Live Activity alerts).
    private struct CookingModeTimerText: View {
        var endDate: Date

        var body: some View {
            Text(timerInterval: Date.now...max(Date.now, endDate), countsDown: true)
        }
    }
#endif
