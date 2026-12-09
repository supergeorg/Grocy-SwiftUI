//
//  PrintDocumentTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meissner on 08.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Print documents")
struct PrintDocumentTests {
    private let english = Locale(identifier: "en")

    private func shoppingList(
        groupsByProductGroup: Bool = true,
        showsHeader: Bool = true,
        layout: ShoppingListPrintLayout = .table
    ) -> ShoppingListPrintDocument {
        ShoppingListPrintDocument(
            listName: "Weekend",
            items: [
                .init(productName: "Milk", note: "", amount: "2 Packs", productGroup: "Dairy"),
                .init(productName: "Apples", note: "Red ones", amount: "6 Pieces", productGroup: "Fruits"),
                .init(productName: "", note: "Birthday candles", amount: "1", productGroup: ""),
                .init(productName: "Butter", note: "", amount: "1 Pack", productGroup: "Dairy", isDone: true),
            ],
            notesHTML: "<p>Ask for <b>fresh</b> bread</p>",
            showsHeader: showsHeader,
            groupsByProductGroup: groupsByProductGroup,
            layout: layout,
            locale: english
        )
    }

    @Test("Escapes text for HTML and keeps line breaks")
    func escaping() {
        #expect(PrintHTML.escape("<b>Salt & \"Pepper\"</b>") == "&lt;b&gt;Salt &amp; &quot;Pepper&quot;&lt;/b&gt;")
        #expect(PrintHTML.text("one\ntwo") == "one<br>two")
    }

    @Test("Recognizes picture types for data URLs")
    func pictureTypes() {
        #expect(PrintHTML.mimeType(of: Data([0x89, 0x50, 0x4E, 0x47, 0x0D])) == "image/png")
        #expect(PrintHTML.mimeType(of: Data([0xFF, 0xD8, 0xFF])) == "image/jpeg")
        #expect(PrintHTML.mimeType(of: Data("RIFF\0\0\0\0WEBP".utf8)) == "image/webp")
        #expect(PrintHTML.imageSource(Data([0xFF, 0xD8])).hasPrefix("data:image/jpeg;base64,"))
    }

    @Test("Groups the shopping list by product group, ungrouped items last, by name within a group")
    func shoppingListGroups() {
        let groups = shoppingList().groups
        #expect(groups.map(\.name) == ["Dairy", "Fruits", ""])
        #expect(groups[0].items.map(\.productName) == ["Butter", "Milk"])
        #expect(groups[2].items.map(\.note) == ["Birthday candles"])
    }

    @Test("Without grouping, all items are sorted by name, a note-only item by its note")
    func shoppingListWithoutGroups() {
        let groups = shoppingList(groupsByProductGroup: false).groups
        #expect(groups.count == 1)
        #expect(groups[0].items.map { $0.productName.isEmpty ? $0.note : $0.productName } == ["Apples", "Birthday candles", "Butter", "Milk"])
    }

    @Test("The table shows the header, the group rows, the notes and done items struck through")
    func shoppingListTable() {
        let html = shoppingList().html()
        #expect(html.contains("<h1>Shopping list</h1>"))
        #expect(html.contains("<p class=\"subtitle\">Weekend</p>"))
        #expect(html.contains("Time of printing"))
        #expect(html.contains("<tr class=\"group\"><td colspan=\"2\">Dairy</td></tr>"))
        #expect(html.contains("<td colspan=\"2\">Ungrouped</td>"))
        #expect(html.contains("Apples<br><span class=\"note\">Red ones</span>"))
        #expect(html.contains("<tr class=\"done\"><td>Butter</td>"))
        #expect(html.contains("<p>Ask for <b>fresh</b> bread</p>"))
    }

    @Test("Without header and as a list, it's a checklist without title")
    func shoppingListChecklist() {
        let html = shoppingList(groupsByProductGroup: false, showsHeader: false, layout: .list).html()
        #expect(!html.contains("<h1>"))
        #expect(!html.contains("<table>"))
        #expect(html.contains("<ul class=\"checklist\">"))
        #expect(html.contains("<li><div><strong>2 Packs</strong> Milk</div></li>"))
        #expect(!html.contains("<p class=\"list-heading\">"))
    }

    @Test("A recipe prints its facts, its ingredients by group and its preparation; included recipes follow")
    func recipe() {
        let document = RecipePrintDocument(
            parts: [
                .init(
                    name: "Pizza",
                    pictureData: Data([0xFF, 0xD8]),
                    facts: [.init(label: "Servings", value: "4")],
                    ingredientGroups: [
                        .init(name: "", productGroups: [.init(name: "", ingredients: [.init(amount: "500 g", name: "Flour")])]),
                        .init(name: "Topping", productGroups: [.init(name: "", ingredients: [.init(amount: "a pinch", name: "Salt", note: "coarse")])]),
                    ],
                    preparationHTML: "<p>Bake it.</p>"
                ),
                .init(name: "Tomato sauce", preparationHTML: "<p>Cook it.</p>"),
            ],
            locale: english
        )
        let html = document.html()
        #expect(html.contains("<img class=\"recipe-picture\" src=\"data:image/jpeg;base64,"))
        #expect(html.contains("<div class=\"label\">Servings</div><div class=\"value\">4</div>"))
        #expect(html.contains("<h2>Ingredients</h2>"))
        #expect(html.contains("<h3>Topping</h3>"))
        #expect(html.contains("<span class=\"amount\">a pinch</span> Salt<br><span class=\"note\">coarse</span>"))
        #expect(html.contains("<h2>Preparation</h2>\n<div class=\"preparation\"><p>Bake it.</p></div>"))
        #expect(html.components(separatedBy: "<section class=\"recipe\">").count == 3)
        // The included recipe has no ingredients, so it has no ingredients heading of its own.
        #expect(html.components(separatedBy: "<h2>Ingredients</h2>").count == 2)
    }
}
