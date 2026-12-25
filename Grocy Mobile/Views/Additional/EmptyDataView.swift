//
//  EmptyDataView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 24.12.26.
//

import SwiftUI

/// The "No …" message of a list without objects, shown only once the server's data is there and really empty. Until then it
/// says that the data is loading, or why it can't be loaded.
///
/// Only for a list that has no stored objects: stored data stays visible while it's reloaded.
struct EmptyDataView<Message: View>: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    /// What decides whether the list is empty.
    var objects: [ObjectEntities] = []
    var additionalObjects: [AdditionalEntities] = []
    @ViewBuilder var message: Message

    var body: some View {
        switch grocyVM.firstLoadState(objects: objects, additionalObjects: additionalObjects) {
        case .loaded:
            message
        case .failed:
            ServerProblemView()
        case .unreachable(let problem):
            ContentUnavailableView {
                Label(problem.title, systemImage: problem.symbol)
            } actions: {
                Button("Try again") {
                    Task { await grocyVM.checkServerConnection() }
                }
            }
        case .loading:
            ProgressView("Loading…")
        }
    }
}

#Preview("Loading", traits: .previewData) {
    EmptyDataView(objects: [.batteries]) {
        ContentUnavailableView("No batteries", systemImage: MySymbols.batteries)
    }
}
