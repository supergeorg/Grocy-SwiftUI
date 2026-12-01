//
//  CalendarInteractionSheets.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

extension View {
    /// The chore interactions of a router: the journal (a window on the Mac), the chore's overview and its form.
    func choreInteractionSheets(router: ChoreInteractionNavigationRouter) -> some View {
        modifier(ChoreInteractionSheets(router: router))
    }

    /// The battery interactions of a router: the journal (a window on the Mac), the overview, tracking and the form.
    func batteryInteractionSheets(router: BatteryInteractionNavigationRouter) -> some View {
        modifier(BatteryInteractionSheets(router: router))
    }
}

private struct ChoreInteractionSheets: ViewModifier {
    @Bindable var router: ChoreInteractionNavigationRouter

    func body(content: Content) -> some View {
        content
            .environment(router)
            .journalWindows(for: router)
            .sheet(item: $router.presentedInteraction) { interaction in
                NavigationStack {
                    switch interaction {
                    case .choreLog(let choreID):
                        ChoreLogView(choreID: choreID, isPopup: true)
                    case .choreOverview(let choreID):
                        ChoreDetailsView(choreID: choreID, isPopup: true)
                    case .editChore(let mdChore):
                        MDChoreFormView(existingChore: mdChore, isPopup: true)
                    }
                }
                // The chore log is a list.
                .listSheetSize()
                .environment(router)
            }
    }
}

private struct BatteryInteractionSheets: ViewModifier {
    @Bindable var router: BatteryInteractionNavigationRouter

    func body(content: Content) -> some View {
        content
            .environment(router)
            .journalWindows(for: router)
            .sheet(item: $router.presentedInteraction) { interaction in
                NavigationStack {
                    switch interaction {
                    case .batteryJournal(let batteryID):
                        BatteriesJournalView(batteryID: batteryID, isPopup: true)
                    case .batteryOverview(let batteryID):
                        BatteryDetailsView(batteryID: batteryID, isPopup: true)
                    case .trackChargeCycle(let batteryID):
                        BatteryTrackingView(mdBatteryID: batteryID, isPopup: true)
                    case .editBattery(let mdBattery):
                        MDBatteryFormView(existingBattery: mdBattery, isPopup: true)
                    }
                }
                // The battery journal is a list.
                .listSheetSize()
                .environment(router)
            }
    }
}

/// A chore's details pushed from the calendar, with a router of its own: the calendar's sheets belong to the calendar
/// below it in the navigation stack, so the journal opened here would only show once the calendar is back on top.
struct CalendarChoreDetailsView: View {
    var choreID: Int

    @State private var router = ChoreInteractionNavigationRouter()

    var body: some View {
        ChoreDetailsView(choreID: choreID)
            .choreInteractionSheets(router: router)
    }
}

/// A battery's details pushed from the calendar, with a router of its own (see `CalendarChoreDetailsView`).
struct CalendarBatteryDetailsView: View {
    var batteryID: Int

    @State private var router = BatteryInteractionNavigationRouter()

    var body: some View {
        BatteryDetailsView(batteryID: batteryID)
            .batteryInteractionSheets(router: router)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        CalendarChoreDetailsView(choreID: 1)
    }
}
