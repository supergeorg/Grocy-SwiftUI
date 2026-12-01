//
//  ChoreLogTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// One execution of the chores journal table, with the values its columns show and sort by (values, not the model,
/// which a sync can delete while the table still shows it).
nonisolated struct ChoreLogTableItem: UserfieldTableRow {
    /// The log entry's ID, which undoing the execution needs.
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "chores_log" ? id : nil
    }

    var choreName: String
    var trackedTime: Date?
    var scheduledTime: Date?
    /// When the execution was tracked, Grocy web's "Time of tracking".
    var timeOfTracking: Date
    var userName: String
    var trackDateOnly: Bool
    var skipped: Bool
    var undone: Bool
    var undoneTime: Date?

    @MainActor
    init(entry: ChoreLogEntry, chore: Chore?, user: GrocyUser?) {
        id = entry.id
        choreName = chore?.choreName ?? ""
        trackedTime = entry.trackedTime
        scheduledTime = entry.scheduledExecutionTime
        timeOfTracking = entry.rowCreatedTimestamp
        userName = user?.displayName ?? ""
        trackDateOnly = chore?.trackDateOnly ?? false
        skipped = entry.skipped
        undone = entry.undone
        undoneTime = entry.undoneTimestamp
    }

    /// Like Grocy's journal: a chore that wasn't skipped and was tracked after its scheduled time.
    var isTrackedLate: Bool {
        guard !skipped, let trackedTime, let scheduledTime else { return false }
        return trackedTime > scheduledTime
    }
}

#if os(macOS)
    /// The chores journal as a table on the Mac, with the filters and search of the list. The visible columns and the
    /// sorted column are shared with the table of Grocy web's chores journal (`views/choresjournal.blade.php`); the
    /// order and the widths stay on this Mac.
    struct ChoreLogTableView: View {
        var items: [ChoreLogTableItem]
        /// The journal's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: ChoreLogSortOption
        @Binding var sortOrder: SortOrder
        var onUndo: (_ entryIDs: [Int]) async -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @Environment(\.grocyFeatures) private var features
        @State private var userfields = TableUserfieldColumns(.choresJournal)
        @State private var selection: Set<ChoreLogTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<ChoreLogTableItem>] = []
        @SceneStorage("ChoreLogTableView.columns") private var columnCustomization: TableColumnCustomization<ChoreLogTableItem>

        /// The items with the values of their userfield columns.
        private var rows: [ChoreLogTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Chore", value: \.choreName) { item in
                    JournalTableNameText(name: item.choreName, undone: item.undone, undoneTime: item.undoneTime)
                        .italic(item.skipped)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("chore")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Tracked time", sortUsing: KeyPathComparator(\ChoreLogTableItem.trackedTime)) { item in
                    HStack(spacing: Spacing.small) {
                        TableDateText(date: item.trackedTime, dateOnly: item.trackDateOnly)
                            // Tracked late, like the red rows of the list and of Grocy web.
                            .foregroundStyle(item.isTrackedLate ? Color(.GrocyColors.grocyRed) : .primary)
                        if item.skipped {
                            Text("Skipped")
                                .italic()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("trackedTime")

                TableColumn("Scheduled tracking time", sortUsing: KeyPathComparator(\ChoreLogTableItem.scheduledTime)) { item in
                    TableDateText(date: item.scheduledTime, dateOnly: item.trackDateOnly)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("scheduledTime")

                TableColumn("Time of tracking", value: \.timeOfTracking) { item in
                    TableDateText(date: item.timeOfTracking, dateOnly: false)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("timeOfTracking")
                // Hidden at first, like in Grocy web.
                .defaultVisibility(.hidden)

                if features.choreAssignments {
                    TableColumn("Done by", value: \.userName) { item in
                        Text(item.userName)
                    }
                    .customizationID("doneBy")
                }

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: ChoreLogTableItem.ID.self) { ids in
                let undoable = items.filter { ids.contains($0.id) && !$0.undone }.map(\.id)
                if !undoable.isEmpty {
                    Button {
                        Task { await onUndo(undoable) }
                    } label: {
                        Label("Undo chore execution", systemImage: MySymbols.undo)
                    }
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .choresJournal,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "chore", sortedBy: \.choreName)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the journal's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: ChoreLogSortOption? =
                    switch first.keyPath {
                    case \ChoreLogTableItem.choreName: .byChore
                    case \ChoreLogTableItem.trackedTime: .byTrackedTime
                    case \ChoreLogTableItem.scheduledTime: .byScheduledTrackingTime
                    case \ChoreLogTableItem.userName: .byUser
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

        /// The columns Grocy web's chores journal has too, without the chore column, which is always shown here.
        private var webColumns: [GrocyWebTableColumn<ChoreLogTableItem>] {
            var columns: [GrocyWebTableColumn<ChoreLogTableItem>] = [
                GrocyWebTableColumn(2, "trackedTime", sortedBy: \.trackedTime),
                GrocyWebTableColumn(3, "scheduledTime", sortedBy: \.scheduledTime),
                GrocyWebTableColumn(4, "timeOfTracking", sortedBy: \.timeOfTracking),
            ]
            if features.choreAssignments {
                columns.append(GrocyWebTableColumn(5, "doneBy", sortedBy: \.userName))
            }
            return columns + userfields.webColumns(grocyVM: grocyVM)
        }

        private func comparators(option: ChoreLogSortOption, order: SortOrder) -> [KeyPathComparator<ChoreLogTableItem>] {
            switch option {
            case .byChore: [KeyPathComparator(\ChoreLogTableItem.choreName, order: order)]
            case .byTrackedTime: [KeyPathComparator(\ChoreLogTableItem.trackedTime, order: order)]
            case .byScheduledTrackingTime: [KeyPathComparator(\ChoreLogTableItem.scheduledTime, order: order)]
            case .byUser: [KeyPathComparator(\ChoreLogTableItem.userName, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = ChoreLogSortOption.byTrackedTime
        @Previewable @State var sortOrder = SortOrder.reverse
        NavigationStack {
            ChoreLogTableView(items: [], sortOption: $sortOption, sortOrder: $sortOrder, onUndo: { _ in })
        }
    }
#endif
