//
//  RecipePrintDocument.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import Foundation

/// The printed recipe, like Grocy's print view of a recipe: the picture, the name, the servings, energy and costs,
/// the ingredients by group and the preparation. Each included recipe follows on a page of its own, with its
/// ingredients in the amounts the recipe needs and its own preparation.
nonisolated struct RecipePrintDocument {
    struct Ingredient: Equatable {
        /// The amount with its unit, or the ingredient's variable amount.
        var amount: String
        var name: String
        var note: String = ""
    }

    struct IngredientGroup: Equatable {
        /// The ingredient group, empty for the ingredients without a group.
        var name: String
        /// The ingredients by product group (one group without a name unless the user setting groups them).
        var productGroups: [ProductGroup]
    }

    struct ProductGroup: Equatable {
        var name: String
        var ingredients: [Ingredient]
    }

    struct Fact: Equatable {
        var label: String
        var value: String
    }

    struct Part {
        var name: String
        var pictureData: Data?
        var facts: [Fact] = []
        var ingredientGroups: [IngredientGroup] = []
        /// The preparation, HTML written with Grocy's editor.
        var preparationHTML: String = ""
    }

    /// The recipe first, then the recipes it includes.
    var parts: [Part]
    var locale: Locale = .current

    private func localized(_ resource: LocalizedStringResource) -> String {
        PrintHTML.localized(resource, locale: locale)
    }

    func html() -> String {
        let body = parts.map(partHTML).joined(separator: "\n")
        return PrintHTML.document(title: parts.first?.name ?? "", locale: locale, body: body)
    }

    private func partHTML(_ part: Part) -> String {
        var html = "<section class=\"recipe\">\n"
        if let pictureData = part.pictureData {
            html += "<img class=\"recipe-picture\" src=\"\(PrintHTML.imageSource(pictureData))\" alt=\"\">\n"
        }
        html += "<h1>\(PrintHTML.escape(part.name))</h1>\n"
        if !part.facts.isEmpty {
            html += "<div class=\"facts\">"
            for fact in part.facts {
                html +=
                    "<div class=\"fact\"><div class=\"label\">\(PrintHTML.escape(fact.label))</div><div class=\"value\">\(PrintHTML.escape(fact.value))</div></div>"
            }
            html += "</div>\n"
        }

        let ingredientCount = part.ingredientGroups.reduce(0) { $0 + $1.productGroups.reduce(0) { $0 + $1.ingredients.count } }
        if ingredientCount > 0 {
            html += "<h2>\(localized("Ingredients"))</h2>\n"
            for group in part.ingredientGroups {
                if !group.name.isEmpty {
                    html += "<h3>\(PrintHTML.escape(group.name))</h3>\n"
                }
                for productGroup in group.productGroups {
                    if !productGroup.name.isEmpty {
                        html += "<h4>\(PrintHTML.escape(productGroup.name))</h4>\n"
                    }
                    html += "<ul class=\"ingredients\">\n"
                    for ingredient in productGroup.ingredients {
                        html += "<li><span class=\"amount\">\(PrintHTML.escape(ingredient.amount))</span> \(PrintHTML.escape(ingredient.name))"
                        if !ingredient.note.isEmpty {
                            html += "<br><span class=\"note\">\(PrintHTML.text(ingredient.note))</span>"
                        }
                        html += "</li>\n"
                    }
                    html += "</ul>\n"
                }
            }
        }

        if !part.preparationHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            html += "<h2>\(localized("Preparation"))</h2>\n<div class=\"preparation\">\(part.preparationHTML)</div>\n"
        }
        return html + "</section>"
    }
}
