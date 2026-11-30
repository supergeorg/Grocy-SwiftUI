//
//  RecipeImportMatchingTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("Ingredient lines from real recipes")
struct IngredientLineParserRealWorldTests {
    @Test(
        "Approximations and unit modifiers are notes",
        arguments: [
            ("etwa 3 EL Milch", 3.0, "EL", "Milch"),
            ("ca. 200 g Mehl", 200.0, "g", "Mehl"),
            ("4 gestr. TL Zimt", 4.0, "TL", "Zimt"),
            ("1 TL, gestr. Zimt", 1.0, "TL", "Zimt"),
            ("about 2 cups milk", 2.0, "cups", "milk"),
        ]
    )
    func approximations(text: String, amount: Double, unit: String, name: String) {
        let line = IngredientLineParser.parse(text)
        #expect(line.amount == amount)
        #expect(line.unit == unit)
        #expect(line.name == name)
        #expect(!line.note.isEmpty)
    }

    @Test("A metric and an imperial amount are both read")
    func slashAmounts() throws {
        let line = IngredientLineParser.parse("300g/10½oz plain flour")
        #expect(line.amount == 300)
        #expect(line.unit == "g")
        #expect(line.name == "plain flour")
        let alternative = try #require(line.alternativeQuantity)
        #expect(alternative.amount == 10.5)
        #expect(alternative.knownUnit == .ounce)
    }

    @Test("The amount in parentheses is the other amount")
    func parenthesizedAmounts() throws {
        let can = IngredientLineParser.parse("1 Dose (400 g) gehackte Tomaten")
        #expect(can.knownUnit == .can)
        let alternative = try #require(can.alternativeQuantity)
        #expect(alternative.amount == 400)
        #expect(alternative.knownUnit == .gram)

        let butter = IngredientLineParser.parse("2 tbsp butter (about 30g)")
        #expect(butter.alternativeQuantity?.amount == 30)
        // Not an amount of the ingredient
        #expect(IngredientLineParser.parse("1 Zwiebel (ca. 2 cm groß)").alternativeQuantity == nil)
    }

    @Test(
        "More units are known",
        arguments: [
            ("2 Tropfen Bittermandelaroma", KnownIngredientUnit.drop),
            ("1 Flasche Rotwein", .bottle),
            ("1 Pr. Salz", .pinch),
            ("1 quart chicken stock", .quart),
            ("2 cm Ingwer", .centimeter),
        ]
    )
    func moreUnits(text: String, unit: KnownIngredientUnit) {
        #expect(IngredientLineParser.parse(text).knownUnit == unit)
    }
}

@MainActor
@Suite("Recipe import matching")
struct RecipeImportMatchingTests {
    private let gram = MDQuantityUnit(id: 1, name: "Gramm", namePlural: "Gramm")
    private let tablespoon = MDQuantityUnit(id: 2, name: "Esslöffel", namePlural: "Esslöffel")
    private let piece = MDQuantityUnit(id: 3, name: "Stück", namePlural: "Stück")
    private let can = MDQuantityUnit(id: 4, name: "Dose", namePlural: "Dosen")

    private func mapper(products: [String], aliases: [String: String] = [:]) -> RecipeImportMapper {
        RecipeImportMapper(
            products: products.enumerated().map { MDProduct(id: $0.offset + 1, name: $0.element, quIDPurchase: 3, quIDStock: 3, quIDConsume: 3) },
            quantityUnits: [gram, tablespoon, piece, can],
            conversions: [],
            productAliases: aliases
        )
    }

    private func match(_ line: String, products: [String]) -> (name: String?, quality: IngredientMatchQuality) {
        let mapper = mapper(products: products)
        let ingredient = mapper.ingredient(from: IngredientLineParser.parse(line))
        return (mapper.products.first(where: { $0.id == ingredient.productID })?.name, ingredient.productMatch)
    }

    @Test(
        "Descriptive words don't count",
        arguments: [
            ("200 g gehackte Mandeln", "Mandeln"),
            ("2 large eggs", "Eggs"),
            ("1 Bund glatte Petersilie", "Petersilie"),
            ("2 tbsp extra virgin olive oil", "Olive oil"),
            ("1 tsp freshly ground black pepper", "Black pepper"),
        ]
    )
    func descriptiveWords(line: String, product: String) {
        let result = match(line, products: [product, "Butter"])
        #expect(result.name == product)
        #expect(result.quality == .exact)
    }

    @Test("A product described the same way is preferred, and one described otherwise is only suggested")
    func describedProducts() {
        #expect(match("1 Dose gehackte Tomaten", products: ["Tomaten", "Gehackte Tomaten"]).name == "Gehackte Tomaten")
        #expect(match("3 Tomaten", products: ["Tomaten", "Gehackte Tomaten"]).name == "Tomaten")
        let onlyCanned = match("3 Tomaten", products: ["Gehackte Tomaten"])
        #expect(onlyCanned.name == "Gehackte Tomaten")
        #expect(onlyCanned.quality == .suggested)
    }

    @Test(
        "Synonyms are the same product",
        arguments: [
            ("2 Möhren", "Karotten"),
            ("1 Stange Porree", "Lauch"),
            ("3 Lauchzwiebeln", "Frühlingszwiebeln"),
            ("2 EL Staubzucker", "Puderzucker"),
            ("50 g Paniermehl", "Semmelbrösel"),
            ("1 Prise Muskat", "Muskatnuss"),
            ("4 scallions", "Spring onions"),
            ("1 cup chicken broth", "Chicken stock"),
            ("2 cups all-purpose flour", "Flour"),
        ]
    )
    func synonyms(line: String, product: String) {
        let result = match(line, products: [product, "Zucker"])
        #expect(result.name == product)
        #expect(result.quality == .exact)
    }

    @Test("The product with the main word wins a tie")
    func headNoun() {
        #expect(match("500 g bread flour", products: ["Bread", "Flour"]).name == "Flour")
    }

    @Test("Parts of a product find the product")
    func parts() {
        #expect(match("2 Blatt Lorbeer", products: ["Lorbeerblätter"]).quality == .exact)
        #expect(match("1 Knoblauchzehe", products: ["Knoblauch"]).name == "Knoblauch")
        let salmon = match("2 Lachsfilets", products: ["Lachs", "Lauch"])
        #expect(salmon.name == "Lachs")
        #expect(salmon.quality == .suggested)
        #expect(match("1 Gemüsezwiebel", products: ["Zwiebeln"]).name == "Zwiebeln")
        #expect(match("2 EL Öl", products: ["Olivenöl", "Mehl"]).name == "Olivenöl")
    }

    @Test("Things that aren't products are left out, unless a product has their name")
    func nonProducts() {
        let mapper = mapper(products: ["Mehl"])
        #expect(!mapper.ingredient(from: IngredientLineParser.parse("500 ml lauwarmes Wasser")).isIncluded)
        #expect(!mapper.ingredient(from: IngredientLineParser.parse("Fett für die Form")).isIncluded)
        #expect(!mapper.ingredient(from: IngredientLineParser.parse("plastic wrap")).isIncluded)
        #expect(mapper.ingredient(from: IngredientLineParser.parse("Mehl zum Bestäuben")).isIncluded)
        let withWater = self.mapper(products: ["Wasser"])
        #expect(withWater.ingredient(from: IngredientLineParser.parse("500 ml Wasser")).isIncluded)
    }

    @Test("A product the person chose before is an exact match")
    func aliases() throws {
        let defaults = try #require(UserDefaults(suiteName: "RecipeImportMatchingTests-\(UUID())"))
        let products = [MDProduct(id: 7, name: "Gelbe Paprika", quIDPurchase: 3, quIDStock: 3, quIDConsume: 3)]
        var chosen = mapper(products: []).ingredient(from: IngredientLineParser.parse("1 Spitzpaprika"))
        chosen.productID = 7
        chosen.productMatch = .manual
        RecipeImportProductAliases.remember([chosen], products: products, in: defaults)

        let mapper = RecipeImportMapper(
            products: products,
            quantityUnits: [piece],
            conversions: [],
            productAliases: RecipeImportProductAliases.load(from: defaults)
        )
        let ingredient = mapper.ingredient(from: IngredientLineParser.parse("2 Spitzpaprika"))
        #expect(ingredient.productID == 7)
        #expect(ingredient.productMatch == .exact)
    }

    @Test("The other amount is used when the written unit can't be converted")
    func alternativeAmount() {
        let mapper = RecipeImportMapper(
            products: [MDProduct(id: 1, name: "Tomaten", quIDPurchase: 1, quIDStock: 1, quIDConsume: 1)],
            quantityUnits: [gram, tablespoon, piece, can],
            conversions: []
        )
        let ingredient = mapper.ingredient(from: IngredientLineParser.parse("1 Dose (400 g) Tomaten"))
        #expect(ingredient.amount == 400)
        #expect(ingredient.quID == gram.id)
        #expect(!ingredient.onlyCheckSingleUnitInStock)
        #expect(ingredient.variableAmount == "1 Dose")
    }

    @Test("Units are connected in bulk, with spoons estimated")
    func unitConnections() throws {
        let butter = MDProduct(id: 1, name: "Butter", quIDPurchase: 1, quIDStock: 1, quIDConsume: 1)
        let mapper = RecipeImportMapper(products: [butter], quantityUnits: [gram, tablespoon, piece, can], conversions: [])
        var draft = RecipeImportDraft(
            name: "Test",
            baseServings: 1,
            preparationHTML: "",
            steps: [],
            imageURL: nil,
            importPicture: false,
            sourceURL: nil,
            ingredients: ["2 EL Butter", "1 EL Butter"].map { mapper.ingredient(from: IngredientLineParser.parse($0)) }
        )
        let connections = mapper.unitConnections(in: draft)
        let connection = try #require(connections.first)
        #expect(connections.count == 1)
        #expect(connection.quID == tablespoon.id)
        #expect(connection.factor == 15)
        #expect(connection.isFactorSuggested)
        #expect(connection.ingredientLines.count == 2)

        let conversion = MDQuantityUnitConversion(id: 1, fromQuID: tablespoon.id, toQuID: gram.id, factor: 15, productID: butter.id)
        let connected = RecipeImportMapper(products: [butter], quantityUnits: [gram, tablespoon, piece, can], conversions: [conversion])
        connected.refreshConversions(in: &draft)
        #expect(draft.ingredients.allSatisfy { !$0.onlyCheckSingleUnitInStock })
        #expect(connected.unitConnections(in: draft).isEmpty)
    }

    @Test("Servings in dozens", arguments: [("2 dozen cookies", 24.0), ("A dozen muffins", 12.0), ("1 Dutzend", 12.0)])
    func dozens(yield: String, servings: Double) {
        #expect(RecipeImportMapper.servings(from: yield) == servings)
    }
}
