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
