//
//  ActionFailureAlert.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import SwiftUI

/// An action the user started (consume, track, delete, …) that the server refused or couldn't receive.
/// Server problems while loading stay unobtrusive (`ServerStatusView`); a failed action is told, because the user
/// expects it to have happened.
struct ActionFailure: Identifiable {
    let id = UUID()
    var title: LocalizedStringKey
    var message: String

    init(_ title: LocalizedStringKey, error: Error) {
        self.title = title
        self.message = (error as? APIError)?.displayMessage ?? error.localizedDescription
    }
}

/// Reports a failed action to the nearest `actionFailureAlert()`. Views that disappear after the action
/// (swipe actions, context menus, rows) can still report: the screen around them shows the alert.
struct ReportActionFailure {
    var report: @MainActor (ActionFailure) -> Void

    @MainActor
    func callAsFunction(_ title: LocalizedStringKey, _ error: Error) {
        report(ActionFailure(title, error: error))
    }
}

extension EnvironmentValues {
    @Entry var reportActionFailure = ReportActionFailure { failure in
        GrocyLogger.warning("A failed action wasn't shown, no actionFailureAlert() above it: \(failure.message)")
    }
}

private struct ActionFailureAlertModifier: ViewModifier {
    @State private var failure: ActionFailure?

    func body(content: Content) -> some View {
        content
            .environment(\.reportActionFailure, ReportActionFailure { failure = $0 })
            .alert(
                failure?.title ?? "",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                presenting: failure
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { failure in
                Text(failure.message)
            }
            .sensoryFeedback(.error, trigger: failure?.id) { _, new in new != nil }
    }
}

extension View {
    /// Shows the failed actions that views inside report through `reportActionFailure`.
    /// Put it on each screen and sheet: an alert can't show from below a sheet.
    func actionFailureAlert() -> some View {
        modifier(ActionFailureAlertModifier())
    }
}
