//
//  TableUserfieldColumns.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftUI

/// A row of an overview table that shows the userfields of its objects, like Grocy web's overviews.
nonisolated protocol UserfieldTableRow: Identifiable, Sendable {
    /// The values of the table's userfield columns, in their order. `TableUserfieldColumns.filled(_:)` sets them.
    var userfieldValues: [MasterDataTableValue] { get set }
    /// The ID of the object of `entity` (e.g. `products`) the row shows, whose userfield values it shows.
    func userfieldObjectID(for entity: String) -> Int?
}

nonisolated extension Array where Element == MasterDataTableValue {
    /// A userfield column's value; empty while the row isn't filled, so a sort by a column that's gone can't crash.
    subscript(userfieldAt index: Int) -> MasterDataTableValue {
        indices.contains(index) ? self[index] : .text("")
    }
}

/// A userfield column of an overview table.
struct TableUserfieldColumn: Identifiable, Hashable {
    /// Its position among the table's userfield columns, the index in `userfieldValues`.
    var index: Int
    var entity: String
    var name: String
    var caption: String
    var isNumeric: Bool
    /// Its index in Grocy web's table: the userfields follow the fixed columns there.
    var webIndex: Int

    /// The column's `customizationID`.
    var id: String { "userfield-\(entity)-\(name)" }
}

/// The userfields an overview table shows as columns, like Grocy web's table (those set to be shown in tables, of the
/// table's entities in turn), and their values, which are loaded when the table appears.
struct TableUserfieldColumns {
    let webTable: GrocyWebTable
    /// The values by entity, object ID and field name.
    var values: [String: [Int: [String: String]]] = [:]

    init(_ webTable: GrocyWebTable) {
        self.webTable = webTable
    }

    func fields(grocyVM: GrocyViewModel) -> [(entity: String, field: MDUserField)] {
        webTable.userfieldEntities.flatMap { entity in
            GrocyWebTable.tableUserfields(grocyVM.userfields(for: entity)).map { (entity, $0) }
        }
    }

    func columns(grocyVM: GrocyViewModel) -> [TableUserfieldColumn] {
        let firstWebIndex = webTable.firstUserfieldColumn(userfields: grocyVM.userfields(for:))
        return fields(grocyVM: grocyVM).enumerated().map { offset, entry in
            TableUserfieldColumn(
                index: offset,
                entity: entry.entity,
                name: entry.field.name,
                caption: entry.field.caption,
                isNumeric: entry.field.isNumeric,
                webIndex: firstWebIndex + offset
            )
        }
    }

    /// The row with the values of the userfield columns.
    func filled<Row: UserfieldTableRow>(_ row: Row, grocyVM: GrocyViewModel) -> Row {
        var row = row
        row.userfieldValues = fields(grocyVM: grocyVM).map { entity, field in
            let rawValue = row.userfieldObjectID(for: entity).flatMap { values[entity]?[$0]?[field.name] } ?? ""
            let value = field.displayValue(rawValue)
            if field.isNumeric, let number = Double(value) {
                return .number(number)
            }
            return .text(value)
        }
        return row
    }

    #if os(macOS)
        /// The columns Grocy web's table layout knows, to share their visibility and sort.
        func webColumns<Row: UserfieldTableRow>(grocyVM: GrocyViewModel) -> [GrocyWebTableColumn<Row>] {
            columns(grocyVM: grocyVM).map { column in
                GrocyWebTableColumn(column.webIndex, column.id, sortedBy: \Row.userfieldValues[userfieldAt: column.index])
            }
        }
    #endif

    /// Loads the values of the userfields shown, one request per entity (`/objects/{entity}` includes them).
    static func loadValues(of columns: [TableUserfieldColumn], grocyVM: GrocyViewModel) async -> [String: [Int: [String: String]]] {
        var values: [String: [Int: [String: String]]] = [:]
        for entity in Set(columns.map(\.entity)) {
            guard let object = ObjectEntities(rawValue: entity) else { continue }
            do {
                values[entity] = try await grocyVM.getUserfieldValuesOfObjects(object)
            } catch {
                GrocyLogger.error("Loading the userfields of \(entity) failed. \(error)")
            }
        }
        return values
    }
}

#if os(macOS)
    /// The userfield columns of an overview table, after its other columns.
    @MainActor
    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    func userfieldTableColumns<Row: UserfieldTableRow>(
        _ columns: [TableUserfieldColumn],
        grocyVM: GrocyViewModel
    ) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumnForEach(columns) { column in
            TableColumn(Text(verbatim: column.caption), value: \Row.userfieldValues[userfieldAt: column.index]) { row in
                TableValueText(value: row.userfieldValues[userfieldAt: column.index], grocyVM: grocyVM)
            }
            .customizationID(column.id)
            .alignment(column.isNumeric ? .numeric : .automatic)
        }
    }

    /// A value of a table's column, like a userfield's.
    struct TableValueText: View {
        var value: MasterDataTableValue
        /// Passed in, as a table's cells can miss the table's environment (see `PictureView`).
        var grocyVM: GrocyViewModel?

        var body: some View {
            switch value {
            case .text(let text):
                Text(text)
                    .lineLimit(1)
            case .number(let number):
                Text(number.formattedAmount)
            case .localized(let key):
                Text(LocalizedStringKey(key))
            case .productPicture(let fileName):
                if !fileName.isEmpty {
                    PictureView(pictureFileName: fileName, pictureType: .productPictures, viewModel: grocyVM)
                        .frame(width: Sizes.macOSTablePicture, height: Sizes.macOSTablePicture)
                        .clipShape(.rect(cornerRadius: Spacing.xxSmall))
                        .accessibilityLabel(Text("Product picture"))
                }
            }
        }
    }
#endif

/// Loads the values of a table's userfield columns, or of a list's userfields shown in its rows, when the table or list
/// appears and when its columns or rows change.
struct TableUserfieldValuesLoader: ViewModifier {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Binding var userfields: TableUserfieldColumns
    var objectIDs: [Int]

    private struct Request: Equatable {
        var columns: [TableUserfieldColumn]
        var objectIDs: [Int]
    }

    func body(content: Content) -> some View {
        let columns = userfields.columns(grocyVM: grocyVM)
        content
            .task {
                // Which userfields are shown in tables; the Mac tables also load them with the web table's layout.
                await grocyVM.requestData(objects: [.userfields])
            }
            .task(id: Request(columns: columns, objectIDs: objectIDs)) {
                guard !columns.isEmpty else { return }
                userfields.values = await TableUserfieldColumns.loadValues(of: columns, grocyVM: grocyVM)
            }
    }
}

extension View {
    /// Loads the values of a table's userfield columns (see `TableUserfieldValuesLoader`).
    func tableUserfieldValues(_ userfields: Binding<TableUserfieldColumns>, objectIDs: [Int]) -> some View {
        modifier(TableUserfieldValuesLoader(userfields: userfields, objectIDs: objectIDs))
    }
}
