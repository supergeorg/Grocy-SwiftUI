//
//  JournalWindow.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 28.11.26.
//

import SwiftData
import SwiftUI

/// A journal in a window of its own on the Mac (`AppWindow.journal`): the stock, chores or batteries journal,
/// for everything or for one product, chore or battery. On iOS the journals are sheets.
enum JournalWindow: Codable, Hashable {
    case stock(productID: Int?)
    case chores(choreID: Int?)
    case batteries(batteryID: Int?)
}

/// A router that presents journals. On the Mac, it opens them with `openJournalWindow` instead of in its sheet;
/// `journalWindows(for:)` sets it. On iOS it stays nil.
protocol JournalWindowPresenting: AnyObject {
    var openJournalWindow: ((JournalWindow) -> Void)? { get set }
}

#if os(macOS)
    /// The content of a journal window.
    struct JournalWindowView: View {
        var journal: JournalWindow

        @Environment(\.modelContext) private var modelContext

        var body: some View {
            NavigationStack {
                switch journal {
                case .stock(let productID):
                    StockJournalView(productID: productID)
                        .navigationSubtitle(productName(productID))
                case .chores(let choreID):
                    ChoreLogView(choreID: choreID)
                        .navigationSubtitle(choreName(choreID))
                case .batteries(let batteryID):
                    BatteriesJournalView(batteryID: batteryID)
                        .navigationSubtitle(batteryName(batteryID))
                }
            }
            .frame(minWidth: Sizes.macOSJournalWindowMinWidth, minHeight: Sizes.macOSJournalWindowMinHeight)
        }

        // The subtitle tells the windows of one product, chore or battery apart.

        private func productName(_ id: Int?) -> String {
            guard let id else { return "" }
            return (try? modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { $0.id == id })).first?.name) ?? ""
        }

        private func choreName(_ id: Int?) -> String {
            guard let id else { return "" }
            return (try? modelContext.fetch(FetchDescriptor<MDChore>(predicate: #Predicate { $0.id == id })).first?.name) ?? ""
        }

        private func batteryName(_ id: Int?) -> String {
            guard let id else { return "" }
            return (try? modelContext.fetch(FetchDescriptor<MDBattery>(predicate: #Predicate { $0.id == id })).first?.name) ?? ""
        }
    }
#endif

extension View {
    /// On the Mac, lets the router open its journals in a window of their own instead of its sheet. Nothing on iOS.
    @ViewBuilder
    func journalWindows(for router: some JournalWindowPresenting) -> some View {
        #if os(macOS)
            modifier(JournalWindowOpener(router: router))
        #else
            self
        #endif
    }
}

#if os(macOS)
    private struct JournalWindowOpener: ViewModifier {
        var router: any JournalWindowPresenting

        @Environment(\.openWindow) private var openWindow

        func body(content: Content) -> some View {
            content
                .onAppear {
                    router.openJournalWindow = { journal in
                        openWindow(id: AppWindow.journal, value: journal)
                    }
                }
        }
    }

    #Preview(traits: .previewData) {
        JournalWindowView(journal: .stock(productID: nil))
    }
#endif
