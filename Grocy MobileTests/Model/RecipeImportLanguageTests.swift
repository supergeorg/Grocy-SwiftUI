//
//  RecipeImportLanguageTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Ingredient lines in other languages")
struct IngredientLineLanguageTests {
    @Test(
        "Units are known in the recipe's language",
        arguments: [
            ("2 c. à s. d'huile d'olive", "fr", KnownIngredientUnit.tablespoon, "huile d'olive"),
            ("1 cuillère à café de sel", "fr", .teaspoon, "sel"),
            ("1 gousse d'ail", "fr", .clove, "ail"),
            ("200 g de farine", "fr", .gram, "farine"),
            ("2 cucharadas de aceite", "es", .tablespoon, "aceite"),
            ("1 diente de ajo", "es", .clove, "ajo"),
            ("1 spicchio d'aglio", "it", .clove, "aglio"),
            ("2 cucchiai di olio", "it", .tablespoon, "olio"),
            ("2 eetlepels olie", "nl", .tablespoon, "olie"),
            ("2 łyżki stołowe oliwy", "pl", .tablespoon, "oliwy"),
            ("2 EL Olivenöl", "de", .tablespoon, "Olivenöl"),
            ("1 pinch of salt", "en", .pinch, "salt"),
        ]
    )
    func units(text: String, language: String, unit: KnownIngredientUnit, name: String) {
        let line = IngredientLineParser.parse(text, language: language)
        #expect(line.knownUnit == unit)
        #expect(line.name == name)
    }

    @Test("The language of the units is recognized")
    func unitLanguage() {
        let lines = ["2 c. à s. d'huile", "1 gousse d'ail", "1 pincée de sel"].map { IngredientLineParser.parse($0) }
        #expect(IngredientUnitLanguage.detect(in: lines) == "fr")
    }

    @Test("New units are named in the recipe's language")
    func unitNames() {
        #expect(KnownIngredientUnit.tablespoon.names(in: "fr").singular == "Cuillère à soupe")
        #expect(KnownIngredientUnit.clove.names(in: "es") == ("Diente", "Dientes"))
        #expect(KnownIngredientUnit.gram.names(in: "de").singular == "Gramm")
        // Without a translation, the English name
        #expect(KnownIngredientUnit.clove.names(in: "pl").singular == "Clove")
    }
}

@MainActor
@Suite("Matching and translating ingredients in other languages")
struct RecipeImportLanguageMatchingTests {
    private func mapper(products: [String]) -> RecipeImportMapper {
        RecipeImportMapper(
            products: products.enumerated().map { MDProduct(id: $0.offset + 1, name: $0.element, quIDPurchase: 1, quIDStock: 1, quIDConsume: 1) },
            quantityUnits: [MDQuantityUnit(id: 1, name: "Gramm", namePlural: "Gramm")],
            conversions: []
        )
    }

    @Test(
        "Descriptive words are recognized by their word class",
        arguments: [
            ("200 g d'amandes hachées", "fr", "Amandes"),
            ("2 oignons émincés finement", "fr", "Oignons"),
            ("100 g de almendras picadas", "es", "Almendras"),
        ]
    )
    func descriptiveWords(text: String, language: String, product: String) {
        let mapper = mapper(products: [product, "Farine", "Harina"])
        let line = IngredientLineParser.parse(text, language: language)
        let best = mapper.productCandidates(for: line.name, note: line.note, language: language).first
        #expect(best?.product.name == product)
    }

    @Test("A translated name links the product in the household's language")
    func appliesTranslation() {
        var mapper = mapper(products: ["Olivenöl", "Mehl", "Salz"])
        mapper.recipeLanguage = "fr"
        let ingredients = ["2 c. à s. d'huile d'olive", "1 pincée de sel"].map {
            mapper.ingredient(from: IngredientLineParser.parse($0, language: "fr"))
        }
        var draft = RecipeImportDraft(
            name: "Test",
            baseServings: 2,
            preparationHTML: "",
            steps: [],
            imageURL: nil,
            importPicture: false,
            sourceURL: nil,
            ingredients: ingredients,
            language: "fr"
        )
        #expect(draft.ingredients[0].productID == nil)
        mapper.applyTranslations([ingredients[0].id: "Olivenöl", ingredients[1].id: "eine Prise Salz"], to: &draft)
        #expect(draft.ingredients[0].productID == 1)
        #expect(draft.ingredients[0].translatedName == "Olivenöl")
        #expect(draft.ingredients[0].productName == "Olivenöl")
        #expect(draft.ingredients[1].productID == 3)
    }
}

@MainActor
@Suite("Recipe import from the page and between units")
struct RecipeImportPageTests {
    @Test(
        "The author is left out of the name",
        arguments: [
            ("Mittelalterliche Rahmfladen von pzychobunny", "pzychobunny", "Mittelalterliche Rahmfladen", "Mittelalterliche Rahmfladen"),
            ("Pancakes by Jane Doe", "Jane Doe", nil, "Pancakes"),
            ("Tarte - Marie", "Marie", nil, "Tarte"),
            ("Quiche lorraine de Chef Simon", nil, "Quiche lorraine", "Quiche lorraine"),
            ("Bœuf bourguignon", "Chef", "Bœuf bourguignon", "Bœuf bourguignon"),
            ("Pasta with tomato sauce and basil", nil, "Pasta", "Pasta with tomato sauce and basil"),
        ] as [(String, String?, String?, String)]
    )
    func cleanedName(name: String, author: String?, heading: String?, expected: String) {
        #expect(RecipeParser.cleanedName(name, author: author, pageHeading: heading) == expected)
    }

    @Test("Ingredient groups come from the headings between the ingredients")
    func ingredientGroups() throws {
        let html = """
            <html><head><title>Rahmfladen</title></head><body>
            <h1>Mittelalterliche Rahmfladen</h1><p>Mit Hefe und Mehl.</p>
            <h2>Zutaten</h2><div>Für <span>1</span> Portion</div>
            <table><thead><tr><th><h3>Für den Vorteig:</h3></th></tr></thead>
            <tr><td>10 g</td><td>Hefe</td></tr><tr><td>etwas</td><td>Wasser, lauwarmes</td></tr><tr><td>etwas</td><td>Mehl</td></tr></table>
            <table><thead><tr><th><h3>Für den Hauptteig:</h3></th></tr></thead>
            <tr><td>150 g</td><td>Mehl</td></tr><tr><td>1 ½ TL</td><td>Salz</td></tr></table>
            <table><thead><tr><th><h3>Für den Belag:</h3></th></tr></thead>
            <tr><td>n. B.</td><td>Crème fraîche</td></tr></table>
            <h2>Zubereitung</h2><p>Hefe in Wasser auflösen, mit Mehl verrühren. Salz zugeben. Mit Crème fraîche bestreichen.</p>
            <script type="application/ld+json">{"@context":"https://schema.org","@type":"Recipe","name":"Mittelalterliche Rahmfladen von pzychobunny",
            "author":{"@id":"#author"},"recipeIngredient":["10 g Hefe","etwas Wasser, lauwarmes","etwas Mehl","150 g Mehl","1.5 TL Salz","n. B. Crème fraîche"]}</script>
            </body></html>
            """
        let recipe = try #require(try RecipeParser.parse(html: html).first)
        #expect(recipe.name == "Mittelalterliche Rahmfladen")
        #expect(
            recipe.ingredientGroups == [
                "Für den Vorteig", "Für den Vorteig", "Für den Vorteig", "Für den Hauptteig", "Für den Hauptteig", "Für den Belag",
            ]
        )
    }

    @Test("Without headings between the ingredients, there are no groups")
    func noGroups() throws {
        let html = """
            <h2>Ingredients</h2><ul><li>200 g flour</li><li>2 eggs</li></ul><h2>Method</h2><p>Mix the flour and eggs.</p>
            <script type="application/ld+json">{"@type":"Recipe","name":"Dough","recipeIngredient":["200 g flour","2 eggs"]}</script>
            """
        let recipe = try #require(try RecipeParser.parse(html: html).first)
        #expect(recipe.ingredientGroups == [nil, nil])
    }

    @Test("A unit the household doesn't have is converted to one that measures the same")
    func convertsUnits() {
        let salt = MDProduct(id: 1, name: "Salz", quIDPurchase: 1, quIDStock: 1, quIDConsume: 1)
        let gram = MDQuantityUnit(id: 1, name: "Gramm", namePlural: "Gramm")
        let tablespoon = MDQuantityUnit(id: 2, name: "Esslöffel", namePlural: "Esslöffel")
        let conversion = MDQuantityUnitConversion(id: 1, fromQuID: 2, toQuID: 1, factor: 15, productID: 1)
        let mapper = RecipeImportMapper(products: [salt], quantityUnits: [gram, tablespoon], conversions: [conversion])

        let ingredient = mapper.ingredient(from: IngredientLineParser.parse("1.5 TL Salz", language: "de"))
        #expect(ingredient.quID == 2)
        #expect(ingredient.amount == 0.5)
        #expect(ingredient.unitMatch == .exact)
        #expect(!ingredient.onlyCheckSingleUnitInStock)
        // The amount as written, formatted in the device's language ("1,5 TL" or "1.5 TL")
        #expect(ingredient.variableAmount.hasSuffix(" TL"))

        // Without a product, the unit is found too
        let withoutProduct = RecipeImportMapper(products: [], quantityUnits: [gram, tablespoon], conversions: [])
        let unmatched = withoutProduct.ingredient(from: IngredientLineParser.parse("3 TL Zimt", language: "de"))
        #expect(unmatched.quID == 2)
        #expect(unmatched.amount == 1)
    }

    @Test("Translated names start with a capital letter")
    func capitalizesTranslations() {
        var mapper = RecipeImportMapper(
            products: [MDProduct(id: 1, name: "Gelbe Paprika", quIDPurchase: 1, quIDStock: 1, quIDConsume: 1)],
            quantityUnits: [MDQuantityUnit(id: 1, name: "Stück", namePlural: "Stück")],
            conversions: []
        )
        mapper.recipeLanguage = "fr"
        let ingredient = mapper.ingredient(from: IngredientLineParser.parse("1 poivron jaune", language: "fr"))
        var draft = RecipeImportDraft(
            name: "Test",
            baseServings: 1,
            preparationHTML: "",
            steps: [],
            imageURL: nil,
            importPicture: false,
            sourceURL: nil,
            ingredients: [ingredient],
            language: "fr"
        )
        mapper.applyTranslations([ingredient.id: "gelbe Paprika"], to: &draft)
        #expect(draft.ingredients[0].translatedName == "Gelbe Paprika")
    }

    @Test("A unit abbreviation kept by the translation isn't part of the name")
    func translatedLineKeepsSourceUnit() {
        #expect(RecipeImportTranslation.ingredientName(inTranslatedLine: "1.5 TL salt", from: "de", to: "en") == "salt")
        #expect(RecipeImportTranslation.ingredientName(inTranslatedLine: "2 tbsp oil", from: "de", to: "en") == "oil")
        // A line with a unit of the household's language is parsed only in that language.
        #expect(
            RecipeImportTranslation.ingredientName(inTranslatedLine: "2 EL Öl", from: "en", to: "de")
                == IngredientLineParser.parse("2 EL Öl", language: "de").name
        )
    }
}
