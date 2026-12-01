//
//  BatteriesTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// One battery of the batteries table, with the values its columns show and sort by (values, not the model, which a
/// sync can delete while the table still shows it).
nonisolated struct BatteriesTableItem: UserfieldTableRow {
    /// The battery's ID in the batteries overview (`Battery.id`).
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "batteries" ? batteryID : nil
    }

    /// The battery's master data ID.
    var batteryID: Int
    var name: String
    var usedIn: String
    var lastCharged: Date?
    var nextChargeCycle: Date?
    var status: BatteryStatus?
    /// Orders the status column: the most urgent first.
    var statusRank: Int

    @MainActor
    init(battery: Battery, status: BatteryStatus?) {
        id = battery.id
        batteryID = battery.batteryID
        name = battery.batteryName
        usedIn = battery.usedIn
        lastCharged = battery.lastTrackedTime
        // Without a charge interval, Grocy plans no charge cycle.
        nextChargeCycle = battery.chargeIntervalDays > 0 ? battery.nextEstimatedChargeTime : nil
        self.status = status
        statusRank =
            switch status {
            case .overdue: 0
            case .dueToday: 1
            case .dueSoon: 2
            default: 3
            }
    }
}

#if os(macOS)
    /// The batteries overview as a table on the Mac (experimental), with the filters and search of the list. The
    /// visible columns and the sorted column are shared with the table of Grocy web's batteries overview
    /// (`views/batteriesoverview.blade.php`); the status column, the order and the widths stay on this Mac.
    struct BatteriesTableView: View {
        var items: [BatteriesTableItem]
        /// The batteries overview's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: BatteriesSortOption
        @Binding var sortOrder: SortOrder
        var onTrack: (_ batteryID: Int) async -> Void
        var onTrackAt: (_ batteryID: Int) -> Void
        var onOverview: (_ batteryID: Int) -> Void
        var onJournal: (_ batteryID: Int) -> Void
        var onEdit: (_ batteryID: Int) -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @State private var userfields = TableUserfieldColumns(.batteriesOverview)
        @State private var selection: Set<BatteriesTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<BatteriesTableItem>] = []
        @SceneStorage("BatteriesTableView.columns") private var columnCustomization: TableColumnCustomization<BatteriesTableItem>

        /// The items with the values of their userfield columns.
        private var rows: [BatteriesTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Battery", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("battery")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Status", value: \.statusRank) { item in
                    if let status = item.status {
                        TableStatusCapsule(
                            title: Text(status.title),
                            systemImage: status.icon,
                            color: status.color,
                            background: status.backgroundColor ?? .clear
                        )
                    }
                }
                .customizationID("status")

                TableColumn("Used in", value: \.usedIn) { item in
                    Text(item.usedIn)
                }
                .customizationID("usedIn")

                TableColumn("Last charged", sortUsing: KeyPathComparator(\BatteriesTableItem.lastCharged)) { item in
                    if item.lastCharged != nil {
                        TableDateText(date: item.lastCharged, dateOnly: false)
                    } else {
                        Text("Never")
                            .foregroundStyle(.secondary)
                    }
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("lastCharged")

                TableColumn("Next planned charge cycle", sortUsing: KeyPathComparator(\BatteriesTableItem.nextChargeCycle)) { item in
                    TableDateText(date: item.nextChargeCycle, dateOnly: false)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("nextChargeCycle")

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: BatteriesTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first, let item = items.first(where: { $0.id == id }) {
                    contextMenu(item)
                }
            } primaryAction: { ids in
                // A double click or Return shows the battery's overview, like a click on a row of the list.
                if ids.count == 1, let id = ids.first, let item = items.first(where: { $0.id == id }) {
                    onOverview(item.batteryID)
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .batteriesOverview,
                columns: [
                    GrocyWebTableColumn(2, "usedIn", sortedBy: \.usedIn),
                    GrocyWebTableColumn(3, "lastCharged", sortedBy: \.lastCharged),
                    GrocyWebTableColumn(4, "nextChargeCycle", sortedBy: \.nextChargeCycle),
                ] + userfields.webColumns(grocyVM: grocyVM),
                sortOnlyColumns: [GrocyWebTableColumn(1, "battery", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the overview's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: BatteriesSortOption? =
                    switch first.keyPath {
                    case \BatteriesTableItem.name: .byName
                    case \BatteriesTableItem.usedIn: .byUsedIn
                    case \BatteriesTableItem.lastCharged: .byLastCharged
                    case \BatteriesTableItem.nextChargeCycle: .byNextChargeCycle
                    default: nil
                    }
                if let option {
                    sortOption = option
                    sortOrder = first.order
                }
            }
            .onChange(of: sortOption) { _, newValue in
                if tableSortOrder != comparators(option: newValue, order: sortOrder) {
                    tableSortOrder = comparators(option: newValue, order: sortOrder)
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                if tableSortOrder != comparators(option: sortOption, order: newValue) {
                    tableSortOrder = comparators(option: sortOption, order: newValue)
                }
            }
        }

        @ViewBuilder
        private func contextMenu(_ item: BatteriesTableItem) -> some View {
            Button {
                Task { await onTrack(item.batteryID) }
            } label: {
                Label("Track charge cycle", systemImage: MySymbols.batteryCharge)
            }
            Button {
                onTrackAt(item.batteryID)
            } label: {
                Label("Track charge cycle at…", systemImage: MySymbols.date)
            }
            Divider()
            Button {
                onOverview(item.batteryID)
            } label: {
                Label("Battery overview", systemImage: MySymbols.info)
            }
            Button {
                onJournal(item.batteryID)
            } label: {
                Label("Battery journal", systemImage: MySymbols.stockJournal)
            }
            Button {
                onEdit(item.batteryID)
            } label: {
                Label("Edit battery", systemImage: MySymbols.edit)
            }
        }

        private func comparators(option: BatteriesSortOption, order: SortOrder) -> [KeyPathComparator<BatteriesTableItem>] {
            switch option {
            case .byName: [KeyPathComparator(\BatteriesTableItem.name, order: order)]
            case .byUsedIn: [KeyPathComparator(\BatteriesTableItem.usedIn, order: order)]
            case .byLastCharged: [KeyPathComparator(\BatteriesTableItem.lastCharged, order: order)]
            case .byNextChargeCycle: [KeyPathComparator(\BatteriesTableItem.nextChargeCycle, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = BatteriesSortOption.byName
        @Previewable @State var sortOrder = SortOrder.forward
        NavigationStack {
            BatteriesTableView(
                items: [],
                sortOption: $sortOption,
                sortOrder: $sortOrder,
                onTrack: { _ in },
                onTrackAt: { _ in },
                onOverview: { _ in },
                onJournal: { _ in },
                onEdit: { _ in }
            )
        }
    }
#endif
