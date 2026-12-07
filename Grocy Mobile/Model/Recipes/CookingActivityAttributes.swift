//
//  CookingActivityAttributes.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 07.12.26.
//

#if os(iOS)
    import ActivityKit
    import AppIntents
    import Foundation

    /// The Live Activity of an open cooking mode: the recipe, where in it the cook is and the next timer.
    /// Compiled into the app, which starts, updates and ends it (`CookingLiveActivityController`), and the widget
    /// extension, which draws it (`CookingModeLiveActivity`).
    ///
    /// `ContentState` keeps the default `Codable` keys, and the step text is shortened, so attributes and state stay
    /// far below ActivityKit's 4 KB.
    nonisolated struct CookingActivityAttributes: ActivityAttributes {
        nonisolated struct ContentState: Codable, Hashable {
            /// The cooking mode's page: 0 is the mise en place, then one page per step, then the finish page.
            var page: Int
            var stepCount: Int
            /// The current step's section and title, if it has one.
            var stepTitle: String?
            /// The current step's text, shortened.
            var stepText: String?
            /// When the next running timer of this recipe is done.
            var timerEndDate: Date?

            var finishPage: Int { stepCount + 1 }
            var isStep: Bool { page > 0 && page < finishPage }
        }

        var recipeID: Int
        var recipeName: String

        /// Longest step text sent to the Live Activity, which shows at most a few lines of it.
        static let maximumStepTextLength = 240
    }

    /// What the Live Activity's buttons do. The app sets it at launch; in the widget extension it stays `nil`.
    @MainActor
    enum CookingLiveActivityActions {
        /// Turns the open cooking mode's page forward (`true`) or back.
        static var turnPage: (@MainActor (Bool) -> Void)?
    }

    /// The Back and Next buttons of the cooking mode's Live Activity. Compiled into the widget extension, which shows
    /// the buttons, and the app; as a `LiveActivityIntent`, it always runs in the app, which turns the page.
    struct TurnCookingPageIntent: LiveActivityIntent {
        static let title: LocalizedStringResource = "Turn Cooking Page"
        static let isDiscoverable = false

        @Parameter(title: "Forward", default: true)
        var forward: Bool

        init() {}

        init(forward: Bool) {
            self.forward = forward
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            CookingLiveActivityActions.turnPage?(forward)
            return .result()
        }
    }
#endif
