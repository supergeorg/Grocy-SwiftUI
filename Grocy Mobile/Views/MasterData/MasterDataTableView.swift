//
//  MasterDataTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// A value of a master data table's column, sorted by its kind.
nonisolated enum MasterDataTableValue: Comparable, Sendable {
    case text(String)
    case number(Double)
    /// A key of the String Catalog, like a chore's period type, shown translated.
    case localized(String)
    /// A product picture's file name (empty without a picture), shown as a thumbnail. Sorted by the file name.
    case productPicture(String)

    static func < (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.number(let a), .number(let b)): a < b
        case (.number, _): true
        case (_, .number): false
        default: lhs.sortText.localizedStandardCompare(rhs.sortText) == .orderedAscending
        }
    }

    private var sortText: String {
        switch self {
        case .text(let text), .localized(let text), .productPicture(let text): text
        case .number(let number): String(number)
        }
    }
}

/// One object of a master data table: its name and the values of the other columns, in the columns' order.
nonisolated struct MasterDataTableItem: Identifiable, Sendable {
    var id: Int
    var name: String
    var values: [MasterDataTableValue]
    /// A hint after the name, like Grocy web's icon for a product with a picture.
    var nameBadge: MasterDataTableNameBadge? = nil
}

/// A small symbol after an item's name in a master data table, with a tooltip.
nonisolated struct MasterDataTableNameBadge: Sendable {
    var systemImage: String
    var help: LocalizedStringResource
}

/// A column of a master data table after the name.
struct MasterDataTableColumn: Identifiable {
    /// The column's `customizationID`.
    var id: String
    var title: LocalizedStringKey
    /// A title that isn't translated, like a userfield's caption, instead of `title`.
    var verbatimTitle: String? = nil
    /// Its index in Grocy web's table, if it has the column.
    var webIndex: Int?
    var isHiddenByDefault: Bool = false
    var isNumeric: Bool = false
}

/// A further entry of a master data table's context menu, after "Edit", like a product's overview.
struct MasterDataTableAction: Identifiable {
    var title: LocalizedStringKey
    var systemImage: String
    var perform: (_ id: Int) -> Void

    var id: String { systemImage }
}

#if os(macOS)
    /// A master data list as a table on the Mac (experimental), with the search of the list: the name, the columns of
    /// Grocy web's table and its userfields shown in tables. The visible columns and the sorted column are shared with
    /// Grocy web's table; the order and the widths stay on this Mac.
    struct MasterDataTableView: View {
        @Environment(GrocyViewModel.self) private var grocyVM

        var items: [MasterDataTableItem]
        var columns: [MasterDataTableColumn]
        var webTable: GrocyWebTable
        var nameTitle: Text
        /// The name's index in Grocy web's table, if it has the column.
        var nameWebIndex: Int?
        var openTitle: LocalizedStringKey
        var openSystemImage: String
        var onOpen: (_ id: Int) -> Void
        /// Edits the object, if opening it doesn't (user entities open their records).
        var onEdit: ((_ id: Int) -> Void)?
        /// Further entries of the context menu, after "Edit".
        var actions: [MasterDataTableAction]
        /// Copies the object (products), if the list can.
        var onCopy: ((_ id: Int) -> Void)?
        var onDelete: (_ id: Int) -> Void

        /// The values of the userfields shown in tables, by object ID.
        @State private var userfieldValues: [Int: [String: String]] = [:]
        @State private var selection: Set<MasterDataTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<MasterDataTableItem>] = [KeyPathComparator(\.name)]
        @SceneStorage private var columnCustomization: TableColumnCustomization<MasterDataTableItem>

        /// `storageKey` names the table's saved columns on this Mac, one per list.
        init(
            items: [MasterDataTableItem],
            columns: [MasterDataTableColumn],
            webTable: GrocyWebTable,
            storageKey: String,
            nameTitle: Text = Text("Name"),
            nameWebIndex: Int? = 1,
            openTitle: LocalizedStringKey = "Edit",
            openSystemImage: String = MySymbols.edit,
            onOpen: @escaping (_ id: Int) -> Void,
            onEdit: ((_ id: Int) -> Void)? = nil,
            actions: [MasterDataTableAction] = [],
            onCopy: ((_ id: Int) -> Void)? = nil,
            onDelete: @escaping (_ id: Int) -> Void
        ) {
            self.items = items
            self.columns = columns
            self.webTable = webTable
            self.nameTitle = nameTitle
            self.nameWebIndex = nameWebIndex
            self.openTitle = openTitle
            self.openSystemImage = openSystemImage
            self.onOpen = onOpen
            self.onEdit = onEdit
            self.actions = actions
            self.onCopy = onCopy
            self.onDelete = onDelete
            _columnCustomization = SceneStorage(storageKey)
        }

        private struct IndexedColumn: Identifiable {
            var index: Int
            var column: MasterDataTableColumn
            var id: String { column.id }
        }

        /// The entities of `/objects/{entity}` whose userfields follow the table's columns, as on the web.
        private var userfieldObjects: [ObjectEntities] {
            webTable.userfieldEntities.compactMap(ObjectEntities.init(rawValue:))
        }

        private var tableUserfields: MDUserFields {
            userfieldObjects.flatMap { GrocyWebTable.tableUserfields(grocyVM.userfields(for: $0.rawValue)) }
        }

        /// The columns and, after them, the userfields shown in tables, which follow the fixed columns on the web.
        private var allColumns: [MasterDataTableColumn] {
            columns
                + tableUserfields.enumerated().map { offset, field in
                    MasterDataTableColumn(
                        id: "userfield-\(field.name)",
                        title: "",
                        verbatimTitle: field.caption,
                        webIndex: webTable.fixedColumnCount + offset,
                        isNumeric: field.isNumeric
                    )
                }
        }

        private var rows: [MasterDataTableItem] {
            let fields = tableUserfields
            guard !fields.isEmpty else { return items }
            return items.map { item in
                var row = item
                let values = userfieldValues[item.id, default: [:]]
                row.values += fields.map { field in
                    let value = field.displayValue(values[field.name] ?? "")
                    if field.isNumeric, let number = Double(value) {
                        return .number(number)
                    }
                    return .text(value)
                }
                return row
            }
        }

        private var indexedColumns: [IndexedColumn] {
            allColumns.enumerated().map { IndexedColumn(index: $0.offset, column: $0.element) }
        }

        private var webColumns: [GrocyWebTableColumn<MasterDataTableItem>] {
            indexedColumns.compactMap { indexed in
                indexed.column.webIndex.map { webIndex in
                    let index = indexed.index
                    return GrocyWebTableColumn(webIndex, indexed.id, sortedBy: \MasterDataTableItem.values[index])
                }
            }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn(nameTitle, value: \.name) { item in
                    HStack(spacing: Spacing.xSmall) {
                        Text(item.name)
                            .fontWeight(.semibold)
                        if let badge = item.nameBadge {
                            Image(systemName: badge.systemImage)
                                .foregroundStyle(.secondary)
                                .help(Text(badge.help))
                                .accessibilityLabel(Text(badge.help))
                        }
                    }
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("name")
                .disabledCustomizationBehavior(.visibility)

                TableColumnForEach(indexedColumns) { indexed in
                    TableColumn(
                        indexed.column.verbatimTitle.map { Text(verbatim: $0) } ?? Text(indexed.column.title),
                        value: \MasterDataTableItem.values[indexed.index]
                    ) { item in
                        valueText(item.values[indexed.index])
                    }
                    .customizationID(indexed.id)
                    .defaultVisibility(indexed.column.isHiddenByDefault ? .hidden : .automatic)
                    .alignment(indexed.column.isNumeric ? .numeric : .automatic)
                }
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: MasterDataTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first {
                    Button {
                        onOpen(id)
                    } label: {
                        Label(openTitle, systemImage: openSystemImage)
                    }
                    if let onEdit {
                        Button {
                            onEdit(id)
                        } label: {
                            Label("Edit", systemImage: MySymbols.edit)
                        }
                    }
                    ForEach(actions) { action in
                        Button {
                            action.perform(id)
                        } label: {
                            Label(action.title, systemImage: action.systemImage)
                        }
                    }
                    if let onCopy {
                        Button {
                            onCopy(id)
                        } label: {
                            Label("Copy", systemImage: MySymbols.duplicate)
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        onDelete(id)
                    } label: {
                        Label("Delete", systemImage: MySymbols.delete)
                    }
                }
            } primaryAction: { ids in
                // A double click or Return opens the object, like a click on a row of the list.
                if ids.count == 1, let id = ids.first {
                    onOpen(id)
                }
            }
            .grocyWebTableLayout(
                webTable,
                columns: webColumns,
                sortOnlyColumns: nameWebIndex.map { [GrocyWebTableColumn($0, "name", sortedBy: \.name)] } ?? [],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .task(id: UserfieldValuesRequest(objects: userfieldObjects, fields: tableUserfields.map(\.name), itemIDs: items.map(\.id))) {
                await loadUserfieldValues()
            }
        }

        /// What the userfield values depend on: they're loaded again when it changes, and when the table appears again.
        private struct UserfieldValuesRequest: Equatable {
            var objects: [ObjectEntities]
            var fields: [String]
            var itemIDs: [Int]
        }

        private func loadUserfieldValues() async {
            guard !tableUserfields.isEmpty else { return }
            var values: [Int: [String: String]] = [:]
            for object in userfieldObjects {
                do {
                    values.merge(try await grocyVM.getUserfieldValuesOfObjects(object)) { current, _ in current }
                } catch {
                    GrocyLogger.error("Loading the userfields of \(object.rawValue) failed. \(error)")
                    return
                }
            }
            userfieldValues = values
        }

        private func valueText(_ value: MasterDataTableValue) -> some View {
            TableValueText(value: value, grocyVM: grocyVM)
        }
    }

    #Preview(traits: .previewData) {
        NavigationStack {
            MasterDataTableView(
                items: [
                    MasterDataTableItem(id: 1, name: "Fridge", values: [.text("In the kitchen")]),
                    MasterDataTableItem(id: 2, name: "Pantry", values: [.text("")]),
                ],
                columns: [MasterDataTableColumn(id: "description", title: "Description", webIndex: 2)],
                webTable: .locations,
                storageKey: "MasterDataTableView.preview.columns",
                onOpen: { _ in },
                onDelete: { _ in }
            )
        }
    }
#endif
