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
        case .text(let text), .localized(let text): text
        case .number(let number): String(number)
        }
    }
}

/// One object of a master data table: its name and the values of the other columns, in the columns' order.
nonisolated struct MasterDataTableItem: Identifiable, Sendable {
    var id: Int
    var name: String
    var values: [MasterDataTableValue]
}

/// A column of a master data table after the name.
struct MasterDataTableColumn: Identifiable {
    /// The column's `customizationID`.
    var id: String
    var title: LocalizedStringKey
    /// Its index in Grocy web's table, if it has the column.
    var webIndex: Int?
    var isHiddenByDefault: Bool = false
    var isNumeric: Bool = false
}

#if os(macOS)
    /// A master data list as a table on the Mac (experimental), with the search of the list: the name and the columns
    /// of Grocy web's table. The visible columns and the sorted column are shared with Grocy web's table; the order and
    /// the widths stay on this Mac.
    struct MasterDataTableView: View {
        var items: [MasterDataTableItem]
        var columns: [MasterDataTableColumn]
        var webTable: GrocyWebTable
        var onOpen: (_ id: Int) -> Void
        /// Copies the object (products), if the list can.
        var onCopy: ((_ id: Int) -> Void)?
        var onDelete: (_ id: Int) -> Void

        @State private var selection: Set<MasterDataTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<MasterDataTableItem>] = [KeyPathComparator(\.name)]
        @SceneStorage private var columnCustomization: TableColumnCustomization<MasterDataTableItem>

        /// `storageKey` names the table's saved columns on this Mac, one per list.
        init(
            items: [MasterDataTableItem],
            columns: [MasterDataTableColumn],
            webTable: GrocyWebTable,
            storageKey: String,
            onOpen: @escaping (_ id: Int) -> Void,
            onCopy: ((_ id: Int) -> Void)? = nil,
            onDelete: @escaping (_ id: Int) -> Void
        ) {
            self.items = items
            self.columns = columns
            self.webTable = webTable
            self.onOpen = onOpen
            self.onCopy = onCopy
            self.onDelete = onDelete
            _columnCustomization = SceneStorage(storageKey)
        }

        private struct IndexedColumn: Identifiable {
            var index: Int
            var column: MasterDataTableColumn
            var id: String { column.id }
        }

        private var indexedColumns: [IndexedColumn] {
            columns.enumerated().map { IndexedColumn(index: $0.offset, column: $0.element) }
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
            Table(items.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Name", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("name")
                .disabledCustomizationBehavior(.visibility)

                TableColumnForEach(indexedColumns) { indexed in
                    TableColumn(indexed.column.title, value: \MasterDataTableItem.values[indexed.index]) { item in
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
                        Label("Edit", systemImage: MySymbols.edit)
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
                // A double click or Return edits the object, like a click on a row of the list.
                if ids.count == 1, let id = ids.first {
                    onOpen(id)
                }
            }
            .grocyWebTableLayout(
                webTable,
                columns: webColumns,
                sortOnlyColumns: [GrocyWebTableColumn(1, "name", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
        }

        @ViewBuilder
        private func valueText(_ value: MasterDataTableValue) -> some View {
            switch value {
            case .text(let text):
                Text(text)
                    .lineLimit(1)
            case .number(let number):
                Text(number.formattedAmount)
            case .localized(let key):
                Text(LocalizedStringKey(key))
            }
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
