//
//  BatteriesJournalTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// One charge cycle of the batteries journal table, with the values its columns show and sort by (values, not the
/// model, which a sync can delete while the table still shows it).
nonisolated struct BatteriesJournalTableItem: UserfieldTableRow {
    /// The charge cycle's ID, which undoing it needs.
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "battery_charge_cycles" ? id : nil
    }

    var batteryName: String
    var trackedTime: Date?
    var undone: Bool
    var undoneTime: Date?

    @MainActor
    init(chargeCycle: BatteryChargeCycle, batteryName: String?) {
        id = chargeCycle.id
        self.batteryName = batteryName ?? ""
        trackedTime = chargeCycle.trackedTime
        undone = chargeCycle.undone
        undoneTime = chargeCycle.undoneTimestamp
    }
}

#if os(macOS)
    /// The batteries journal as a table on the Mac, with the filters and search of the list. The visible columns and
    /// the sorted column are shared with the table of Grocy web's batteries journal
    /// (`views/batteriesjournal.blade.php`); the order and the widths stay on this Mac.
    struct BatteriesJournalTableView: View {
        var items: [BatteriesJournalTableItem]
        /// The journal's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: BatteriesJournalSortOption
        @Binding var sortOrder: SortOrder
        var onUndo: (_ chargeCycleIDs: [Int]) async -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @State private var userfields = TableUserfieldColumns(.batteriesJournal)
        @State private var selection: Set<BatteriesJournalTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<BatteriesJournalTableItem>] = []
        @SceneStorage("BatteriesJournalTableView.columns")
        private var columnCustomization: TableColumnCustomization<BatteriesJournalTableItem>

        /// The items with the values of their userfield columns.
        private var rows: [BatteriesJournalTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Battery", value: \.batteryName) { item in
                    JournalTableNameText(name: item.batteryName, undone: item.undone, undoneTime: item.undoneTime)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("battery")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Tracked time", sortUsing: KeyPathComparator(\BatteriesJournalTableItem.trackedTime)) { item in
                    TableDateText(date: item.trackedTime, dateOnly: false)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("trackedTime")

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: BatteriesJournalTableItem.ID.self) { ids in
                let undoable = items.filter { ids.contains($0.id) && !$0.undone }.map(\.id)
                if !undoable.isEmpty {
                    Button {
                        Task { await onUndo(undoable) }
                    } label: {
                        Label("Undo charge cycle", systemImage: MySymbols.undo)
                    }
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .batteriesJournal,
                columns: [GrocyWebTableColumn(2, "trackedTime", sortedBy: \.trackedTime)] + userfields.webColumns(grocyVM: grocyVM),
                sortOnlyColumns: [GrocyWebTableColumn(1, "battery", sortedBy: \.batteryName)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the journal's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: BatteriesJournalSortOption? =
                    switch first.keyPath {
                    case \BatteriesJournalTableItem.batteryName: .byBattery
                    case \BatteriesJournalTableItem.trackedTime: .byTrackedTime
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

        private func comparators(option: BatteriesJournalSortOption, order: SortOrder) -> [KeyPathComparator<BatteriesJournalTableItem>] {
            switch option {
            case .byBattery: [KeyPathComparator(\BatteriesJournalTableItem.batteryName, order: order)]
            case .byTrackedTime: [KeyPathComparator(\BatteriesJournalTableItem.trackedTime, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = BatteriesJournalSortOption.byTrackedTime
        @Previewable @State var sortOrder = SortOrder.reverse
        NavigationStack {
            BatteriesJournalTableView(items: [], sortOption: $sortOption, sortOrder: $sortOrder, onUndo: { _ in })
        }
    }
#endif
