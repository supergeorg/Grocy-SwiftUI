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
