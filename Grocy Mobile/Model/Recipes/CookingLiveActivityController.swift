//
//  CookingLiveActivityController.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 07.12.26.
//

#if os(iOS)
    import ActivityKit
    import Foundation
    import Observation

    /// Shows an open cooking mode on the Lock Screen, in the Dynamic Island and in the Apple Watch's Smart Stack:
    /// the recipe, the current step and the next timer, with Back and Next buttons. The cooking mode starts it when it
    /// appears and ends it when it closes. In between, the controller follows the session's page and the timers itself
    /// (with observation tracking, so it also updates while the app is in the background, for example after a page
    /// turned by Siri or from the Lock Screen). The widget extension draws it (`CookingModeLiveActivity`).
    final class CookingLiveActivityController {
        private weak var session: CookingSession?
        private var activity: Activity<CookingActivityAttributes>?
        private var lastState: CookingActivityAttributes.ContentState?
        private var activityStateTask: Task<Void, Never>?

        // MARK: App launch

        /// Connects the Live Activity's buttons to the cooking mode in front and ends Live Activities left over from
        /// when the app was ended while cooking. Called at launch, before a cooking mode can be open.
        static func setUp() {
            CookingLiveActivityActions.turnPage = { forward in
                guard let session = CookingSession.active else { return }
                _ = forward ? session.next() : session.previous()
            }
            guard !Activity<CookingActivityAttributes>.activities.isEmpty else { return }
            Task {
                await endActivities(withID: nil)
            }
        }

        // MARK: Lifecycle

        func start(session: CookingSession) {
            guard activity == nil else { return }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                GrocyLogger.info("Live Activities are turned off, so the cooking mode has none.")
                return
            }
            self.session = session
            let state = Self.state(for: session, timers: CookingTimerStore.shared.timers)
            do {
                let activity = try Activity.request(
                    attributes: CookingActivityAttributes(recipeID: session.recipeID, recipeName: session.recipeName),
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil
                )
                self.activity = activity
                lastState = state
                observeActivityState(of: activity)
                observeChanges()
                GrocyLogger.info("Starting the cooking Live Activity of \(session.recipeName) was successful.")
            } catch {
                GrocyLogger.error("Starting the cooking Live Activity of \(session.recipeName) failed. \(error)")
            }
        }

        func end() {
            activityStateTask?.cancel()
            activityStateTask = nil
            session = nil
            lastState = nil
            guard let activityID = activity?.id else { return }
            activity = nil
            Task {
                await Self.endActivities(withID: activityID)
            }
        }

        // MARK: Updates

        /// Sends the current state and tracks what it was built from, so the next change of the page, the steps or
        /// the timers sends it again.
        private func observeChanges() {
            guard let session, activity != nil else { return }
            let state = withObservationTracking {
                Self.state(for: session, timers: CookingTimerStore.shared.timers)
            } onChange: { [weak self] in
                // Called before the change is made: read the new values on the next turn.
                let controller = self
                Task { @MainActor in
                    controller?.observeChanges()
                }
            }
            update(state)
        }

        private func update(_ state: CookingActivityAttributes.ContentState) {
            guard let activityID = activity?.id, state != lastState else { return }
            lastState = state
            Task {
                await Self.updateActivity(withID: activityID, to: state)
            }
        }

        // MARK: ActivityKit

        // `Activity` isn't `Sendable`, so the main actor can't hand one to ActivityKit's async methods. These look the
        // activity up by its ID off the main actor instead and call them there.

        /// Ends the cooking Live Activity with the ID, or all of them.
        @concurrent
        nonisolated private static func endActivities(withID activityID: String?) async {
            for activity in Activity<CookingActivityAttributes>.activities where activityID == nil || activity.id == activityID {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }

        @concurrent
        nonisolated private static func updateActivity(withID activityID: String, to state: CookingActivityAttributes.ContentState) async {
            for activity in Activity<CookingActivityAttributes>.activities where activity.id == activityID {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }

        /// Stops updating when the cook removes the Live Activity from the Lock Screen.
        private func observeActivityState(of activity: Activity<CookingActivityAttributes>) {
            activityStateTask?.cancel()
            activityStateTask = Task { [weak self] in
                for await state in activity.activityStateUpdates where state == .dismissed || state == .ended {
                    guard let self, self.activity?.id == activity.id else { return }
                    self.activity = nil
                    self.lastState = nil
                    return
                }
            }
        }

        // MARK: State

        /// What the Live Activity shows for the cooking mode's page and the recipe's running timers.
        static func state(for session: CookingSession, timers: [CookingTimer]) -> CookingActivityAttributes.ContentState {
            let step = session.currentStep
            let title = [step?.section, step?.title].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
            let text = step.map { $0.text.replacingOccurrences(of: "\n", with: " ") }
            let nextTimerEnd = timers.compactMap { timer -> Date? in
                guard timer.recipeID == session.recipeID, case .running(let endDate) = timer.state else { return nil }
                return endDate
            }.min()
            return CookingActivityAttributes.ContentState(
                page: session.page,
                stepCount: session.steps.count,
                stepTitle: title.isEmpty ? nil : title,
                stepText: text.map(shortened),
                timerEndDate: nextTimerEnd
            )
        }

        private static func shortened(_ text: String) -> String {
            let limit = CookingActivityAttributes.maximumStepTextLength
            guard text.count > limit else { return text }
            return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
        }
    }
#endif
