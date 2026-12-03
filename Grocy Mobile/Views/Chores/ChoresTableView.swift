//
//  ChoresTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// One chore of the chores table, with the values its columns show and sort by (values, not the model, which a sync
/// can delete while the table still shows it).
nonisolated struct ChoresTableItem: UserfieldTableRow {
    /// The chore's ID in the chores overview (`Chore.id`).
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "chores" ? choreID : nil
    }

    /// The chore's master data ID.
    var choreID: Int
    var name: String
    var nextEstimatedTracking: Date?
    var isRescheduled: Bool
    var lastTracked: Date?
    var dateOnly: Bool
    var assignedTo: String
    /// Overdue, due today or due soon.
    var status: ChoreStatus?
    /// Orders the status column: the most urgent first.
    var statusRank: Int

    @MainActor
    init(chore: Chore, assignedTo: String, status: ChoreStatus?) {
        id = chore.id
        choreID = chore.choreID
        name = chore.choreName
        nextEstimatedTracking = chore.nextEstimatedExecutionTime
        isRescheduled = chore.isRescheduled
        lastTracked = chore.lastTrackedTime
        dateOnly = chore.trackDateOnly
        self.assignedTo = assignedTo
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
    /// The chores overview as a table on the Mac (experimental), with the filters and search of the list. The visible
    /// columns and the sorted column are shared with the table of Grocy web's chores overview
    /// (`views/choresoverview.blade.php`); the status column, the order and the widths stay on this Mac.
    struct ChoresTableView: View {
        @Environment(\.grocyFeatures) private var features

        var items: [ChoresTableItem]
        /// The chores overview's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: ChoresSortOption
        @Binding var sortOrder: SortOrder
        var onTrack: (_ id: Int, _ skipped: Bool) async -> Void
        var onOverview: (_ choreID: Int) -> Void
        var onJournal: (_ choreID: Int) -> Void
        var onEdit: (_ choreID: Int) -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @State private var userfields = TableUserfieldColumns(.choresOverview)
        @State private var selection: Set<ChoresTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<ChoresTableItem>] = []
        @SceneStorage("ChoresTableView.columns") private var columnCustomization: TableColumnCustomization<ChoresTableItem>

        private var webColumns: [GrocyWebTableColumn<ChoresTableItem>] {
            var columns: [GrocyWebTableColumn<ChoresTableItem>] = [
                GrocyWebTableColumn(2, "nextEstimatedTracking", sortedBy: \.nextEstimatedTracking),
                GrocyWebTableColumn(3, "lastTracked", sortedBy: \.lastTracked),
            ]
            if features.choreAssignments {
                columns.append(GrocyWebTableColumn(4, "assignedTo", sortedBy: \.assignedTo))
            }
            return columns + userfields.webColumns(grocyVM: grocyVM)
        }

        /// The items with the values of their userfield columns.
        private var rows: [ChoresTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Chore", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("chore")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Status", value: \.statusRank) { item in
                    if let status = item.status {
                        TableStatusCapsule(
                            title: Text(status.title),
                            systemImage: status.icon,
                            color: TableStatusColors.color(overdue: status == .overdue, today: status == .dueToday),
                            background: TableStatusColors.background(overdue: status == .overdue, today: status == .dueToday)
                        )
                    }
                }
                .customizationID("status")

                TableColumn("Next estimated tracking", sortUsing: KeyPathComparator(\ChoresTableItem.nextEstimatedTracking)) { item in
                    TableDateText(
                        date: item.nextEstimatedTracking,
                        dateOnly: item.dateOnly,
                        systemImage: item.isRescheduled ? MySymbols.choreRescheduled : nil,
                        imageLabel: "Rescheduled"
                    )
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("nextEstimatedTracking")

                TableColumn("Last tracked", sortUsing: KeyPathComparator(\ChoresTableItem.lastTracked)) { item in
                    TableDateText(date: item.lastTracked, dateOnly: item.dateOnly)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("lastTracked")

                if features.choreAssignments {
                    TableColumn("Assigned to", value: \.assignedTo) { item in
                        Text(item.assignedTo)
                    }
                    .customizationID("assignedTo")
                }

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: ChoresTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first, let item = items.first(where: { $0.id == id }) {
                    contextMenu(item)
                }
            } primaryAction: { ids in
                // A double click or Return shows the chore's overview.
                if ids.count == 1, let id = ids.first, let item = items.first(where: { $0.id == id }) {
                    onOverview(item.choreID)
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .choresOverview,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "chore", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the overview's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: ChoresSortOption? =
                    switch first.keyPath {
                    case \ChoresTableItem.name: .byName
                    case \ChoresTableItem.nextEstimatedTracking: .byNextEstimatedTracking
                    case \ChoresTableItem.lastTracked: .byLastTracked
                    case \ChoresTableItem.assignedTo: .byUser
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
        private func contextMenu(_ item: ChoresTableItem) -> some View {
            Button {
                Task { await onTrack(item.id, false) }
            } label: {
                Label("Track chore execution now", systemImage: MySymbols.choreTrackNext)
            }
            Button {
                Task { await onTrack(item.id, true) }
            } label: {
                Label("Reschedule next execution", systemImage: MySymbols.choreSkipNext)
            }
            Divider()
            Button {
                onOverview(item.choreID)
            } label: {
                Label("Chore overview", systemImage: MySymbols.info)
            }
            Button {
                onJournal(item.choreID)
            } label: {
                Label("Chore journal", systemImage: MySymbols.stockJournal)
            }
            Button {
                onEdit(item.choreID)
            } label: {
                Label("Edit chore", systemImage: MySymbols.edit)
            }
        }

        private func comparators(option: ChoresSortOption, order: SortOrder) -> [KeyPathComparator<ChoresTableItem>] {
            switch option {
            case .byName: [KeyPathComparator(\ChoresTableItem.name, order: order)]
            case .byNextEstimatedTracking: [KeyPathComparator(\ChoresTableItem.nextEstimatedTracking, order: order)]
            case .byLastTracked: [KeyPathComparator(\ChoresTableItem.lastTracked, order: order)]
            case .byUser: [KeyPathComparator(\ChoresTableItem.assignedTo, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = ChoresSortOption.byName
        @Previewable @State var sortOrder = SortOrder.forward
        NavigationStack {
            ChoresTableView(
                items: [],
                sortOption: $sortOption,
                sortOrder: $sortOrder,
                onTrack: { _, _ in },
                onOverview: { _ in },
                onJournal: { _ in },
                onEdit: { _ in }
            )
        }
    }
#endif
