//
//  GrocyWebTableLayout.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// How an overview shows its items on the Mac: the list of every platform, or a table (experimental). Each overview
/// saves its choice with `@AppStorage("<View>.macLayout")`.
enum TableLayout: String {
    case list, table
}

/// A group of an overview's table, like a section of its list.
struct TableItemGroup<Item: Identifiable>: Identifiable {
    var id: AnyHashable
    /// Nil when the items aren't grouped.
    var header: Text?
    var items: [Item]
}

#if os(macOS)
    /// Switches an overview between the list and the table, like the view switcher of Finder. For the toolbar
    /// (`.navigation` placement).
    struct TableLayoutPicker: View {
        @Binding var layout: TableLayout

        var body: some View {
            Picker("Layout", selection: $layout.animation()) {
                Label("List", systemImage: MySymbols.layoutList)
                    .tag(TableLayout.list)
                Label("Table (experimental)", systemImage: MySymbols.tableColumn)
                    .tag(TableLayout.table)
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .macHelp("Layout")
        }
    }

    /// A status in a table cell: a capsule tinted like the list's rows, as a table row can't have a color of its own.
    struct TableStatusCapsule: View {
        var title: Text
        var systemImage: String
        var color: Color
        var background: Color

        var body: some View {
            HStack(spacing: Spacing.xxSmall) {
                Image(systemName: systemImage)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                title
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.hairline)
            .background(background, in: .capsule)
        }
    }

    /// The status of a product or a stock entry in a capsule tinted like the list's row background: a table can't color its
    /// rows, and a tinted row would be hard to tell apart from a selected one. Spelled out too, so color isn't the only
    /// signal.
    struct TableProductStatusCapsule: View {
        var status: ProductStatus

        var body: some View {
            TableStatusCapsule(title: Text(status.rawValue), systemImage: status.getIconName(), color: color, background: background)
        }

        /// The same colors as the rows of the stock list (`StockTableRow`).
        private var background: Color {
            switch status {
            case .expiringSoon: Color(.GrocyColors.grocyYellowBackground)
            case .expired: Color(.GrocyColors.grocyRedBackground)
            case .overdue: Color(.GrocyColors.grocyGrayBackground)
            case .belowMinStock: Color(.GrocyColors.grocyBlueBackground)
            default: .clear
            }
        }

        private var color: Color {
            switch status {
            case .expiringSoon: Color(.GrocyColors.grocyYellow)
            case .expired: Color(.GrocyColors.grocyRed)
            case .overdue: Color(.GrocyColors.grocyGray)
            case .belowMinStock: Color(.GrocyColors.grocyBlue)
            default: .secondary
            }
        }
    }

    /// The colors of a due status in a table (chores, tasks, batteries), the same as the rows of their lists:
    /// overdue red, due today blue, due soon yellow.
    enum TableStatusColors {
        static func color(overdue: Bool, today: Bool) -> Color {
            overdue ? Color(.GrocyColors.grocyRed) : today ? Color(.GrocyColors.grocyBlue) : Color(.GrocyColors.grocyYellow)
        }

        static func background(overdue: Bool, today: Bool) -> Color {
            overdue
                ? Color(.GrocyColors.grocyRedBackground)
                : today ? Color(.GrocyColors.grocyBlueBackground) : Color(.GrocyColors.grocyYellowBackground)
        }
    }

    /// A date in a table cell with its relative date, like the date columns of Grocy web's tables.
    struct TableDateText: View {
        @AppStorage("localizationKey") private var localizationKey: String = "en"

        var date: Date?
        var dateOnly: Bool = true
        /// Shown before the date, like the rescheduled icon of a chore.
        var systemImage: String?
        /// What the icon means, for VoiceOver.
        var imageLabel: LocalizedStringKey?

        var body: some View {
            if let date {
                HStack(spacing: Spacing.small) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(imageLabel.map { Text($0) } ?? Text(""))
                            .accessibilityHidden(imageLabel == nil)
                    }
                    Text(formatDateTimeAsString(date, dateOnly: dateOnly, localizationKey: localizationKey) ?? "")
                        // The date is cut last, after the relative date.
                        .layoutPriority(1)
                    Text(getRelativeDateAsText(date, localizationKey: localizationKey) ?? "")
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
    }

    /// A column of an app table that Grocy web's table has too: its index in the web table, the app column's
    /// `customizationID` and how the app sorts by it (nil if it doesn't).
    struct GrocyWebTableColumn<Row> {
        var index: Int
        var customizationID: String
        var comparator: ((SortOrder) -> KeyPathComparator<Row>)?

        init(_ index: Int, _ customizationID: String, sortedBy comparator: ((SortOrder) -> KeyPathComparator<Row>)? = nil) {
            self.index = index
            self.customizationID = customizationID
            self.comparator = comparator
        }

        init<Value: Comparable>(_ index: Int, _ customizationID: String, sortedBy keyPath: KeyPath<Row, Value> & Sendable) {
            self.init(index, customizationID) { order in KeyPathComparator(keyPath, order: order) }
        }

        init<Value: Comparable>(_ index: Int, _ customizationID: String, sortedBy keyPath: KeyPath<Row, Value?> & Sendable) {
            self.init(index, customizationID) { order in KeyPathComparator(keyPath, order: order) }
        }
    }

    /// Shares a table's visible columns and its sorted column with Grocy web's table (`GrocyWebTableState`): loads them
    /// when the table appears and saves them a moment after each change. Nothing is saved before the web's layout is
    /// loaded, so a layout that couldn't be loaded isn't overwritten.
    private struct GrocyWebTableLayoutModifier<Row: Identifiable>: ViewModifier {
        @Environment(GrocyViewModel.self) private var grocyVM

        var table: GrocyWebTable
        /// The columns the table shows (some depend on the server's features). A column that's always shown here, like
        /// the first, is left out: hiding it on the web shouldn't hide it here.
        var columns: [GrocyWebTableColumn<Row>]
        /// Columns whose sort the app has, but that are always shown (the first column).
        var sortOnlyColumns: [GrocyWebTableColumn<Row>]
        @Binding var customization: TableColumnCustomization<Row>
        @Binding var sortOrder: [KeyPathComparator<Row>]

        @State private var webState: String?
        @State private var isLoaded = false
        @State private var saveTask: Task<Void, Never>?
        /// The layout waiting to be saved, sent right away when the table goes away.
        @State private var pendingState: String?

        /// How long a change waits before it's saved, so clicking around (sorting, showing columns) saves once.
        private static var saveDelay: Duration { .seconds(10) }

        func body(content: Content) -> some View {
            content
                // Loaded again when columns come or go, like the userfields' columns once the userfields are loaded.
                .task(id: columns.map(\.customizationID)) {
                    await load()
                }
                .onChange(of: customization) {
                    save()
                }
                .onChange(of: sortOrder) {
                    save()
                }
                .onDisappear {
                    // Leaving the table doesn't drop a change that's still waiting.
                    guard let pendingState else { return }
                    saveTask?.cancel()
                    Task { await send(pendingState) }
                }
        }

        private var sortableColumns: [GrocyWebTableColumn<Row>] {
            (columns + sortOnlyColumns).filter { $0.comparator != nil }
        }

        /// The sorted column, if Grocy web has it.
        private var webSort: (column: Int, ascending: Bool)? {
            guard let first = sortOrder.first else { return nil }
            let column = sortableColumns.first { $0.comparator?(.forward).keyPath == first.keyPath }
            return column.map { ($0.index, first.order == .forward) }
        }

        private func load() async {
            do {
                // The userfields shown in tables are columns of the web table too, needed to save a new layout.
                await grocyVM.requestData(objects: [.userfields])
                let setting: GrocyUserSettingsString = try await grocyVM.getUserSettingsEntry(settingKey: table.settingKey)
                webState = setting.value
                let visibilities = GrocyWebTableState.visibilities(in: setting.value)
                for column in columns {
                    if let visible = visibilities[column.index] {
                        customization[visibility: column.customizationID] = visible ? .visible : .hidden
                    }
                }
                if let sort = GrocyWebTableState.sort(in: setting.value),
                    let comparator = sortableColumns.first(where: { $0.index == sort.column })?.comparator
                {
                    sortOrder = [comparator(sort.ascending ? .forward : .reverse)]
                }
                isLoaded = true
                GrocyLogger.info("Loading the layout of the table \(table.id) of Grocy web was successful.")
            } catch {
                GrocyLogger.error("Loading the layout of the table \(table.id) of Grocy web failed. \(error)")
            }
        }

        private func save() {
            guard isLoaded else { return }
            // Each change restarts the wait, so quick clicks are saved once. Cancelled before the check below too: a
            // change back to the saved layout drops the save that's still waiting.
            saveTask?.cancel()
            pendingState = nil
            var visibilities: [Int: Bool] = [:]
            for column in columns {
                visibilities[column.index] =
                    switch customization[visibility: column.customizationID] {
                    case .visible: true
                    case .hidden: false
                    default: table.isVisibleByDefault(column.index)
                    }
            }
            guard
                let newState = GrocyWebTableState.updated(
                    webState,
                    table: table,
                    visibilities: visibilities,
                    sort: webSort,
                    columnCount: table.columnCount(userfields: grocyVM.userfields(for:))
                ),
                !GrocyWebTableState.isEquivalent(newState, webState)
            else { return }
            pendingState = newState
            saveTask = Task {
                try? await Task.sleep(for: Self.saveDelay)
                guard !Task.isCancelled else { return }
                await send(newState)
            }
        }

        private func send(_ state: String) async {
            if pendingState == state {
                pendingState = nil
            }
            do {
                try await grocyVM.putUserSettingsEntry(settingKey: table.settingKey, content: GrocyUserSettingsString(value: state))
                webState = state
                GrocyLogger.info("Saving the layout of the table \(table.id) for Grocy web was successful.")
            } catch {
                GrocyLogger.error("Saving the layout of the table \(table.id) for Grocy web failed. \(error)")
            }
        }
    }

    extension View {
        /// Shares the table's visible columns and sort with the Grocy web table `table` (see `GrocyWebTableState`).
        func grocyWebTableLayout<Row: Identifiable>(
            _ table: GrocyWebTable,
            columns: [GrocyWebTableColumn<Row>],
            sortOnlyColumns: [GrocyWebTableColumn<Row>] = [],
            customization: Binding<TableColumnCustomization<Row>>,
            sortOrder: Binding<[KeyPathComparator<Row>]>
        ) -> some View {
            modifier(
                GrocyWebTableLayoutModifier(
                    table: table,
                    columns: columns,
                    sortOnlyColumns: sortOnlyColumns,
                    customization: customization,
                    sortOrder: sortOrder
                )
            )
        }
    }
#endif
