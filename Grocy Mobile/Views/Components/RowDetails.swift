//
//  RowDetails.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// The secondary facts of a list row (the values the Mac tables show as further columns), after the row's main
/// lines: small, secondary and wrapping to the next line instead of truncating with large text (Dynamic Type) or in a
/// narrow row. Each fact is a `RowDetail`. Shows nothing when its content is empty.
struct RowDetailsLine<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        FlowLayout(spacing: Spacing.small) {
            content
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// One fact of a list row's details line: a symbol and the value. Where the symbol and the value say what it is (a
/// location, a store, a date), the title is only read by VoiceOver ("Default store, Supermarket"); a bare number or
/// price gets its title in front (`showsTitle`), so "3" isn't left to be guessed.
struct RowDetail: View {
    var title: Text
    var systemImage: String
    var value: Text
    var showsTitle: Bool = false

    init(_ title: LocalizedStringKey, systemImage: String, value: Text, showsTitle: Bool = false) {
        self.title = Text(title)
        self.systemImage = systemImage
        self.value = value
        self.showsTitle = showsTitle
    }

    init(_ title: LocalizedStringKey, systemImage: String, value: String, showsTitle: Bool = false) {
        self.init(title, systemImage: systemImage, value: Text(verbatim: value), showsTitle: showsTitle)
    }

    var body: some View {
        // An HStack instead of a Label: in a List row, a Label gets the wide icon column of the row.
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxSmall) {
            Image(systemName: systemImage)
            if showsTitle {
                Text("\(title): \(value)")
            } else {
                value
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A due status spelled out in a list row, beside the row's color, so it isn't shown by the color alone (HIG): the
/// same look as the stock overview's status.
struct RowStatusLabel: View {
    var title: Text
    var systemImage: String

    var body: some View {
        HStack(spacing: Spacing.xxSmall) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            title
        }
        .font(.caption)
        .fontWeight(.semibold)
        .foregroundStyle(.primary)
    }
}

/// A userfield value of a list row, like a userfield column of the Mac table.
struct RowUserfieldValue: Identifiable, Hashable, Sendable {
    var id: String
    var caption: String
    var value: String
}

/// The userfields of a list row that are set to be shown in tables, as "Caption: value", like the userfield columns of
/// the Mac tables and of Grocy web. Empty values are left out, so a row only grows by what's set.
struct RowUserfieldsLine: View {
    var values: [RowUserfieldValue]

    var body: some View {
        if !values.isEmpty {
            FlowLayout(spacing: Spacing.small) {
                ForEach(values) { value in
                    Text(verbatim: "\(value.caption): \(value.value)")
                        .lineLimit(2)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

extension TableUserfieldColumns {
    /// A list row's userfield values, without the empty ones. `fields` is `fields(grocyVM:)`, looked up once per list.
    func rowValues(fields: [(entity: String, field: MDUserField)], objectID: (String) -> Int?) -> [RowUserfieldValue] {
        fields.compactMap { entity, field in
            guard let id = objectID(entity), let rawValue = values[entity]?[id]?[field.name] else { return nil }
            let value = field.displayValue(rawValue)
            guard !value.isEmpty else { return nil }
            return RowUserfieldValue(id: "\(entity)-\(field.name)", caption: field.caption, value: value)
        }
    }

    /// The userfield values of a list row of the table's (single) entity.
    func rowValues(fields: [(entity: String, field: MDUserField)], objectID: Int) -> [RowUserfieldValue] {
        rowValues(fields: fields, objectID: { _ in objectID })
    }
}

#Preview {
    List {
        VStack(alignment: .leading) {
            Text("Milk")
                .font(.headline)
            RowStatusLabel(title: Text("Due soon"), systemImage: MySymbols.soon)
            RowDetailsLine {
                RowDetail("Default location", systemImage: MySymbols.location, value: "Fridge")
                RowDetail("Default store", systemImage: MySymbols.store, value: "Supermarket")
                RowDetail("Min. stock amount", systemImage: MySymbols.belowMinStock, value: "2", showsTitle: true)
            }
            RowUserfieldsLine(values: [RowUserfieldValue(id: "brand", caption: "Brand", value: "Organic")])
        }
    }
}
