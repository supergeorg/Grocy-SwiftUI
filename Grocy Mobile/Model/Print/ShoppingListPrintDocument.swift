//
//  ShoppingListPrintDocument.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import Foundation

/// The layouts of the shopping list print, Grocy's user setting `shopping_list_print_layout_type`.
nonisolated enum ShoppingListPrintLayout: String, CaseIterable, Identifiable, Sendable {
    /// A table with the product (and note), the amount and the product group.
    case table
    /// A checklist with the amount in front of each product, to tick off while shopping.
    case list

    var id: Self { self }
}

/// The printed shopping list, like Grocy's print view of the shopping list: a header with the list's name and the
/// time of printing, the items as a table or a list, optionally grouped by product group, and the list's notes.
nonisolated struct ShoppingListPrintDocument {
    struct Item: Equatable {
        /// The product's name, empty for an item that's only a note.
        var productName: String
        var note: String
        /// The amount with its unit, as the shopping list shows it.
        var amount: String
        /// The product group's name, empty when the item has none.
        var productGroup: String
        var isDone: Bool = false
    }

    var listName: String
    var items: [Item]
    /// The list's notes (`description`), HTML written with Grocy's editor.
    var notesHTML: String = ""
    var showsHeader: Bool = true
    var groupsByProductGroup: Bool = true
    var layout: ShoppingListPrintLayout = .table
    var printedAt: Date = .now
    var locale: Locale = .current

    private func localized(_ resource: LocalizedStringResource) -> String {
        PrintHTML.localized(resource, locale: locale)
    }

    /// The items in the printed order: by product group (ungrouped last) when grouped, then by name.
    var groups: [(name: String, items: [Item])] {
        let sortedItems = items.sorted { $0.sortName.localizedStandardCompare($1.sortName) == .orderedAscending }
        guard groupsByProductGroup else { return [(name: "", items: sortedItems)] }
        return Dictionary(grouping: sortedItems, by: \.productGroup)
            .map { (name: $0.key, items: $0.value) }
            .sorted { lhs, rhs in
                if lhs.name.isEmpty != rhs.name.isEmpty { return rhs.name.isEmpty }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    func html() -> String {
        var body = ""
        if showsHeader {
            body += "<h1>\(localized("Shopping list"))</h1>\n"
            if listName != PrintHTML.string("Shopping list", locale: locale) {
                body += "<p class=\"subtitle\">\(PrintHTML.escape(listName))</p>\n"
            }
            let time = printedAt.formatted(Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
            body += "<p class=\"meta\">\(localized("Time of printing")): \(PrintHTML.escape(time))</p>\n"
        }

        switch layout {
        case .table: body += tableHTML
        case .list: body += listHTML
        }

        if !notesHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body += "<div class=\"notes\"><h2>\(localized("Notes"))</h2>\(notesHTML)</div>\n"
        }
        return PrintHTML.document(title: listName, locale: locale, body: body)
    }

    private func groupHeading(_ name: String) -> String {
        name.isEmpty ? localized("Ungrouped") : PrintHTML.escape(name)
    }

    private var tableHTML: String {
        var html = "<table>\n<thead><tr><th>\(localized("Product")) / \(localized("Note"))</th><th>\(localized("Amount"))</th></tr></thead>\n<tbody>\n"
        for group in groups {
            if groupsByProductGroup {
                html += "<tr class=\"group\"><td colspan=\"2\">\(groupHeading(group.name))</td></tr>\n"
            }
            for item in group.items {
                html += "<tr\(item.isDone ? " class=\"done\"" : "")><td>\(item.nameHTML)</td><td class=\"amount\">\(PrintHTML.escape(item.amount))</td></tr>\n"
            }
        }
        return html + "</tbody>\n</table>\n"
    }

    private var listHTML: String {
        var html = ""
        for group in groups {
            if groupsByProductGroup {
                html += "<p class=\"list-heading\">\(groupHeading(group.name))</p>\n"
            }
            html += "<ul class=\"checklist\">\n"
            for item in group.items {
                html += "<li\(item.isDone ? " class=\"done\"" : "")><div><strong>\(PrintHTML.escape(item.amount))</strong> \(item.nameHTML)</div></li>\n"
            }
            html += "</ul>\n"
        }
        return html
    }
}

nonisolated extension ShoppingListPrintDocument.Item {
    fileprivate var sortName: String { productName.isEmpty ? note : productName }

    /// The product with its note below, or only the note for an item without product (like Grocy's print view).
    fileprivate var nameHTML: String {
        if productName.isEmpty {
            return "<span class=\"note\">\(PrintHTML.text(note))</span>"
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return PrintHTML.escape(productName) + (trimmedNote.isEmpty ? "" : "<br><span class=\"note\">\(PrintHTML.text(trimmedNote))</span>")
    }
}
