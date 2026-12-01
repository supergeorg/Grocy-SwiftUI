//
//  TasksTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// One task of the tasks table, with the values its columns show and sort by (values, not the model, which a sync
/// can delete while the table still shows it).
nonisolated struct TasksTableItem: UserfieldTableRow {
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "tasks" ? id : nil
    }

    var name: String
    var isDone: Bool
    /// Orders the done column: open tasks first.
    var doneRank: Int
    var dueDate: Date?
    var category: String
    var assignedTo: String
    /// Overdue, due today or due soon.
    var status: TaskStatus?
    /// Orders the status column: the most urgent first.
    var statusRank: Int

    @MainActor
    init(task: GrocyTask, category: String, assignedTo: String, status: TaskStatus?) {
        id = task.id
        name = task.name
        isDone = task.done
        doneRank = task.done ? 1 : 0
        dueDate = task.dueDate
        self.category = category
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
    /// The tasks as a table on the Mac (experimental), with the filters and search of the list. The visible columns and
    /// the sorted column are shared with the table of Grocy web's tasks (`views/tasks.blade.php`); the done and status
    /// columns, the order and the widths stay on this Mac.
    struct TasksTableView: View {
        var items: [TasksTableItem]
        /// The tasks by ID, for the actions of a row.
        var tasksByID: [Int: GrocyTask]
        /// The tasks' sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: TasksSortOption
        @Binding var sortOrder: SortOrder
        var onComplete: (_ id: Int) async -> Void
        var onUndo: (_ id: Int) async -> Void
        var onDelete: (GrocyTask) -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @State private var userfields = TableUserfieldColumns(.tasks)
        @State private var selection: Set<TasksTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<TasksTableItem>] = []
        @State private var openedTask: GrocyTask?
        @SceneStorage("TasksTableView.columns") private var columnCustomization: TableColumnCustomization<TasksTableItem>

        /// The items with the values of their userfield columns.
        private var rows: [TasksTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Done", value: \.doneRank) { item in
                    Toggle(
                        "Done",
                        isOn: Binding(
                            get: { item.isDone },
                            set: { isDone in
                                Task {
                                    if isDone {
                                        await onComplete(item.id)
                                    } else {
                                        await onUndo(item.id)
                                    }
                                }
                            }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                }
                .width(Sizes.macOSTableCheckboxColumnWidth)
                .customizationID("done")

                TableColumn("Task", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                        .strikethrough(item.isDone)
                        .foregroundStyle(item.isDone ? .secondary : .primary)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("task")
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

                TableColumn("Due", sortUsing: KeyPathComparator(\TasksTableItem.dueDate)) { item in
                    TableDateText(date: item.dueDate)
                }
                .width(ideal: Sizes.macOSTableDateColumnIdealWidth)
                .customizationID("due")

                TableColumn("Category", value: \.category) { item in
                    Text(item.category)
                }
                .customizationID("category")

                TableColumn("Assigned to", value: \.assignedTo) { item in
                    Text(item.assignedTo)
                }
                .customizationID("assignedTo")

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: TasksTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first, let task = tasksByID[id] {
                    contextMenu(task)
                }
            } primaryAction: { ids in
                // A double click or Return edits the task, like a click on a row of the list.
                if ids.count == 1, let id = ids.first {
                    openedTask = tasksByID[id]
                }
            }
            .navigationDestination(item: $openedTask) { task in
                TaskFormView(existingTask: task)
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .tasks,
                columns: [
                    GrocyWebTableColumn(2, "due", sortedBy: \.dueDate),
                    GrocyWebTableColumn(3, "category", sortedBy: \.category),
                    GrocyWebTableColumn(4, "assignedTo", sortedBy: \.assignedTo),
                ] + userfields.webColumns(grocyVM: grocyVM),
                sortOnlyColumns: [GrocyWebTableColumn(1, "task", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the tasks' sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: TasksSortOption? =
                    switch first.keyPath {
                    case \TasksTableItem.name: .byName
                    case \TasksTableItem.dueDate: .byDueDate
                    case \TasksTableItem.category: .byCategory
                    case \TasksTableItem.assignedTo: .byUser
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
        private func contextMenu(_ task: GrocyTask) -> some View {
            if !task.done {
                Button {
                    Task { await onComplete(task.id) }
                } label: {
                    Label("Mark task as completed", systemImage: MySymbols.done)
                }
            } else {
                Button {
                    Task { await onUndo(task.id) }
                } label: {
                    Label("Undo task", systemImage: MySymbols.undo)
                }
            }
            Button {
                openedTask = task
            } label: {
                Label("Edit", systemImage: MySymbols.edit)
            }
            Divider()
            Button(role: .destructive) {
                onDelete(task)
            } label: {
                Label("Delete this item", systemImage: MySymbols.delete)
            }
        }

        private func comparators(option: TasksSortOption, order: SortOrder) -> [KeyPathComparator<TasksTableItem>] {
            switch option {
            case .byName: [KeyPathComparator(\TasksTableItem.name, order: order)]
            case .byDueDate: [KeyPathComparator(\TasksTableItem.dueDate, order: order)]
            case .byCategory: [KeyPathComparator(\TasksTableItem.category, order: order)]
            case .byUser: [KeyPathComparator(\TasksTableItem.assignedTo, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = TasksSortOption.byDueDate
        @Previewable @State var sortOrder = SortOrder.forward
        NavigationStack {
            TasksTableView(
                items: [],
                tasksByID: [:],
                sortOption: $sortOption,
                sortOrder: $sortOrder,
                onComplete: { _ in },
                onUndo: { _ in },
                onDelete: { _ in }
            )
        }
    }
#endif
