//
//  RecipeImportDraft.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 14.11.26.
//

import Foundation

// MARK: - Draft

/// A recipe from a website, prepared to be saved as a Grocy recipe.
/// The person reviews and corrects it in `RecipeImportView` before it is saved.
struct RecipeImportDraft {
    var name: String
    var baseServings: Double
    var preparationHTML: String
    var steps: [RecipePreparationStep]
    var imageURL: URL?
    var importPicture: Bool
    var sourceURL: URL?
    var ingredients: [ImportedIngredient]
    /// The language of the ingredient lines (ISO 639-1), used to split lines like "Salz und Pfeffer".
    var language: String? = nil

    /// Ingredients that will be saved: included, linked to a product and not saved yet.
    var ingredientsToSave: [ImportedIngredient] {
        ingredients.filter { $0.isIncluded && $0.productID != nil && !$0.isSaved }
    }

    /// Included ingredients without a product. Grocy needs a product for every ingredient, so they can't be saved.
    var ingredientsWithoutProduct: [ImportedIngredient] {
        ingredients.filter { $0.isIncluded && $0.productID == nil }
    }

    /// Included ingredients whose product or unit was only suggested, so the person should check them.
    var ingredientsToCheck: [ImportedIngredient] {
        ingredients.filter {
            $0.isIncluded && !$0.isSaved && $0.productID != nil && ($0.productMatch.needsCheck || $0.unitMatch == .suggested || $0.hasUnmatchedUnit)
        }
    }
}

/// One ingredient of an imported recipe, with the amount in the unit the website uses.
struct ImportedIngredient: Identifiable, Hashable {
    let id = UUID()
    let line: ParsedIngredientLine

    var isIncluded: Bool = true
    var productID: Int?
    /// The amount in the unit `quID`, as shown to the person. It is converted to the product's stock unit when saving.
    var amount: Double
    var quID: Int?
    var note: String
    var ingredientGroup: String
    var variableAmount: String
    var onlyCheckSingleUnitInStock: Bool
    /// `true` once the ingredient was saved to the server.
    var isSaved: Bool = false
    /// How the product was found.
    var productMatch: IngredientMatchQuality = .none
    /// How the unit was found. `.none` when the line has a unit that no Grocy quantity unit matches.
    var unitMatch: IngredientMatchQuality = .none
    /// The name and plural name to suggest when the person creates a quantity unit for the line's unit.
    var newUnitName: String = ""
    var newUnitNamePlural: String = ""
    /// The name translated into the household's language, when the recipe is in another language.
    var translatedName: String? = nil

    /// The name to look for products by and to create a product with: the translated name, or the name on the website.
    var productName: String {
        translatedName ?? line.name
    }

    /// `true` when the website names a unit ("1 Bund") that no Grocy quantity unit matches.
    var hasUnmatchedUnit: Bool {
        line.unit != nil && unitMatch == .none
    }

    static func == (lhs: ImportedIngredient, rhs: ImportedIngredient) -> Bool {
        lhs.id == rhs.id && lhs.isIncluded == rhs.isIncluded && lhs.productID == rhs.productID && lhs.amount == rhs.amount
            && lhs.quID == rhs.quID && lhs.note == rhs.note && lhs.ingredientGroup == rhs.ingredientGroup
            && lhs.variableAmount == rhs.variableAmount && lhs.onlyCheckSingleUnitInStock == rhs.onlyCheckSingleUnitInStock
            && lhs.isSaved == rhs.isSaved && lhs.productMatch == rhs.productMatch && lhs.unitMatch == rhs.unitMatch
            && lhs.newUnitName == rhs.newUnitName && lhs.newUnitNamePlural == rhs.newUnitNamePlural && lhs.translatedName == rhs.translatedName
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Mapping

/// Maps a recipe parsed from a website to Grocy's products and quantity units.
struct RecipeImportMapper {
    let products: MDProducts
    let quantityUnits: MDQuantityUnits
    let conversions: MDQuantityUnitConversions
    /// Products the person chose for ingredients before: normalized ingredient name → normalized product name.
    var productAliases: [String: String] = [:]
    /// The language of the recipe's ingredient lines (ISO 639-1), for analyzing their words. Set while a draft is created.
    var recipeLanguage: String? = nil

    /// Creates a draft from a parsed website recipe, with products and units matched as well as possible.
    func draft(from recipe: JSONParsedRecipe) -> RecipeImportDraft {
        let recognized = IngredientLineParser.recognizedLanguage(of: recipe.recipeIngredient.map(\.displayText))
        var language = recognized?.code
        var parsedLines = recipe.recipeIngredient.map { IngredientLineParser.parse($0, language: language) }
        // Short ingredient lists are often recognized as another language; then the units ("EL", "cups") tell the language
        let unitLanguage = IngredientUnitLanguage.detect(in: parsedLines)
        if let unitLanguage, unitLanguage != language, (recognized?.confidence ?? 0) < Self.confidentLanguageRecognition {
            language = unitLanguage
            parsedLines = recipe.recipeIngredient.map { IngredientLineParser.parse($0, language: language) }
        }
        var mapper = self
        mapper.recipeLanguage = language
        // The groups from the page's headings ("Für den Teig"); the parts of a split line stay in its group
        let groups = recipe.ingredientGroups.count == parsedLines.count ? recipe.ingredientGroups : parsedLines.map { _ in nil }
        let lines = zip(parsedLines, groups).flatMap { line, group in
            mapper.splitAutomatically(line, language: language).map { (line: $0, group: group) }
        }
        let newUnitLanguage = unitLanguage ?? language ?? IngredientUnitLanguage.appLanguage
        let steps = RecipePreparationFormat.steps(from: recipe.recipeInstructions)
        let html = RecipePreparationFormat.html(introduction: recipe.schemaDescription, steps: steps, sourceURL: recipe.url)

        return RecipeImportDraft(
            name: recipe.name.strippingHTML.collapsingWhitespace,
            baseServings: Self.servings(from: recipe.recipeYield) ?? 1.0,
            preparationHTML: html,
            steps: steps,
            imageURL: recipe.image,
            importPicture: recipe.image != nil,
            sourceURL: recipe.url,
            ingredients: lines.map { line, group in
                var ingredient = mapper.ingredient(from: line, unitLanguage: newUnitLanguage)
                ingredient.ingredientGroup = group ?? ""
                return ingredient
            },
            language: language
        )
    }

    /// From this confidence on, the recognized language of the ingredient lines is used even when their units suggest another one.
    static let confidentLanguageRecognition = 0.9

    /// Creates an ingredient from a parsed line, with the matching product and quantity unit.
    /// `unitLanguage` is the language of the names suggested for a new quantity unit.
    func ingredient(from line: ParsedIngredientLine, unitLanguage: String = IngredientUnitLanguage.appLanguage) -> ImportedIngredient {
        let productMatch = productCandidates(for: line.name, note: line.note).first
        let newUnitNames = line.newQuantityUnitNames(language: unitLanguage)
        var ingredient = ImportedIngredient(
            line: line,
            productID: productMatch?.product.id,
            amount: line.amount ?? 1.0,
            quID: nil,
            note: line.note,
            ingredientGroup: "",
            variableAmount: "",
            onlyCheckSingleUnitInStock: false,
            productMatch: productMatch?.quality ?? .none,
            newUnitName: newUnitNames?.singular ?? "",
            newUnitNamePlural: newUnitNames?.plural ?? ""
        )
        // Water or cling film aren't kept in stock, unless the household has a product with that name
        if productMatch?.quality != .exact, Self.isNonProduct(line.name) {
            ingredient.isIncluded = false
        }
        resetUnit(of: &ingredient)
        return ingredient
    }

    // MARK: Splitting

    /// Lines like "n. B. Salz und Pfeffer" or "2 EL Öl und Essig" name several ingredients. They are split into one ingredient each,
    /// unless a product has the whole name ("Salz und Pfeffer" as one spice mix).
    func splitAutomatically(_ line: ParsedIngredientLine, language: String?) -> [ParsedIngredientLine] {
        guard let parts = IngredientLineParser.split(line, language: language),
            productCandidates(for: line.name, note: line.note).first?.quality != .exact
        else { return [line] }
        return parts
    }

    /// `true` when the ingredient names several ingredients and can be split.
    func canSplit(_ ingredient: ImportedIngredient, language: String?) -> Bool {
        !ingredient.isSaved && IngredientLineParser.split(ingredient.line, language: language) != nil
    }

    /// Replaces an ingredient that names several ingredients by one ingredient each.
    /// Lines are split when loading; this is for lines kept together because a product has the whole name.
    func split(ingredientID: UUID, in draft: inout RecipeImportDraft) {
        guard let index = draft.ingredients.firstIndex(where: { $0.id == ingredientID }),
            !draft.ingredients[index].isSaved,
            let parts = IngredientLineParser.split(draft.ingredients[index].line, language: draft.language)
        else { return }
        let original = draft.ingredients[index]
        let unitLanguage = IngredientUnitLanguage.detect(in: draft.ingredients.map(\.line)) ?? draft.language ?? IngredientUnitLanguage.appLanguage
        let ingredients = parts.map { part in
            var ingredient = ingredient(from: part, unitLanguage: unitLanguage)
            ingredient.isIncluded = original.isIncluded
            ingredient.ingredientGroup = original.ingredientGroup
            return ingredient
        }
        draft.ingredients.replaceSubrange(index...index, with: ingredients)
    }

    /// Sets the unit again after the product of an ingredient changed, as units depend on the product's conversions.
    func productChanged(_ ingredient: inout ImportedIngredient) {
        resetUnit(of: &ingredient)
    }

    /// Applies Grocy's unit rules again after the person chose another unit.
    func unitChanged(_ ingredient: inout ImportedIngredient) {
        ingredient.onlyCheckSingleUnitInStock = false
        ingredient.variableAmount = rangeText(of: ingredient.line)
        applyUnitRules(to: &ingredient, product: products.first(where: { $0.id == ingredient.productID }), unmatchedUnit: nil, isUnitClear: true)
    }

    /// Fills in products and units that were missing, e.g. after the person created a product or quantity unit.
    /// Choices of the person and existing matches stay as they are.
    func fillMissingMatches(in draft: inout RecipeImportDraft) {
        for index in draft.ingredients.indices where !draft.ingredients[index].isSaved {
            var ingredient = draft.ingredients[index]
            var changed = false
            if ingredient.productID == nil, ingredient.productMatch == .none,
                let match = productCandidates(
                    for: ingredient.productName,
                    note: ingredient.line.note,
                    language: ingredient.translatedName == nil ? draft.language : householdLanguage
                ).first
            {
                ingredient.productID = match.product.id
                ingredient.productMatch = match.quality
                changed = true
            }
            if ingredient.hasUnmatchedUnit, let unit = ingredient.line.unit, quantityUnitMatch(for: unit, knownUnit: ingredient.line.knownUnit) != nil {
                changed = true
            }
            if changed {
                resetUnit(of: &ingredient)
                draft.ingredients[index] = ingredient
            }
        }
    }

    /// Applies the unit rules again to ingredients whose unit couldn't be converted, after conversions were added
    /// (e.g. with "Connect units"), so Grocy can check their amounts in stock.
    func refreshConversions(in draft: inout RecipeImportDraft) {
        for index in draft.ingredients.indices where !draft.ingredients[index].isSaved && draft.ingredients[index].onlyCheckSingleUnitInStock {
            var ingredient = draft.ingredients[index]
            guard let product = products.first(where: { $0.id == ingredient.productID }), let quID = ingredient.quID, ingredient.line.amount != nil,
                stockAmount(for: 1, quID: quID, product: product) != nil
            else { continue }
            if ingredient.unitMatch == .manual {
                unitChanged(&ingredient)
            } else {
                resetUnit(of: &ingredient)
            }
            draft.ingredients[index] = ingredient
        }
    }

    private func resetUnit(of ingredient: inout ImportedIngredient) {
        let line = ingredient.line
        // The other amount of the line, or an amount converted to another unit, may have been used for the previous product
        if let amount = line.amount, ingredient.amount != amount,
            line.alternativeQuantity?.amount == ingredient.amount || !ingredient.variableAmount.isEmpty && ingredient.variableAmount == writtenAmount(of: line)
        {
            ingredient.amount = amount
            ingredient.variableAmount = ""
        }
        let product = products.first(where: { $0.id == ingredient.productID })
        let match = line.unit.flatMap { quantityUnitMatch(for: $0, knownUnit: line.knownUnit, product: product) }

        // A unit the household doesn't have, or the product can't use, in another unit that measures the same: "1,5 TL" as 0.5 tablespoons
        let isUsable = match.map { match in product.map { stockAmount(for: ingredient.amount, quID: match.unit.id, product: $0) != nil } ?? true } ?? false
        if !isUsable, let converted = convertedUnit(for: line, product: product) {
            ingredient.amount = converted.amount
            ingredient.quID = converted.unit.id
            ingredient.unitMatch = .exact
            ingredient.onlyCheckSingleUnitInStock = false
            ingredient.variableAmount = writtenAmount(of: line)
            applyUnitRules(to: &ingredient, product: product, unmatchedUnit: nil, isUnitClear: true)
            return
        }
        ingredient.quID = match?.unit.id
        ingredient.unitMatch = match?.quality ?? .none
        ingredient.onlyCheckSingleUnitInStock = false
        ingredient.variableAmount = rangeText(of: line)
        let isUnitClear: Bool
        if line.unit != nil {
            isUnitClear = match?.quality == .exact
        } else if let product, line.amount != nil, isMeasure(quantityUnitID: product.quIDConsume) {
            // "1 Zwiebel" counts pieces, which the product's consume unit (e.g. grams) can't hold
            if let pieceUnit = pieceUnit(for: product) {
                ingredient.quID = pieceUnit.id
                isUnitClear = true
            } else {
                isUnitClear = false
            }
        } else {
            isUnitClear = true
        }
        applyUnitRules(to: &ingredient, product: product, unmatchedUnit: match == nil ? line.unit : nil, isUnitClear: isUnitClear)

        if let product, ingredient.onlyCheckSingleUnitInStock || !isUnitClear {
            useAlternativeQuantity(for: &ingredient, product: product)
        }
    }

    /// Uses the other amount a website gives, like the grams in "1 Dose (400 g) Tomaten" or "2 EL (30 g) Butter",
    /// when the written unit can't be converted to the product's stock unit but the other one can.
    /// The written amount is kept as the text Grocy shows, so the recipe still reads "1 Dose".
    private func useAlternativeQuantity(for ingredient: inout ImportedIngredient, product: MDProduct) {
        let line = ingredient.line
        guard line.amount != nil, let alternative = line.alternativeQuantity,
            let match = quantityUnitMatch(for: alternative.unit, knownUnit: alternative.knownUnit, product: product), match.quality == .exact,
            stockAmount(for: alternative.amount, quID: match.unit.id, product: product) != nil
        else { return }
        let writtenAmount = [line.amountText ?? line.amount?.formattedAmount, line.unit].compactMap { $0 }.joined(separator: " ")
        ingredient.amount = alternative.amount
        ingredient.quID = match.unit.id
        ingredient.unitMatch = .exact
        ingredient.onlyCheckSingleUnitInStock = false
        ingredient.variableAmount = line.unit == nil ? "" : writtenAmount
    }

    /// The amount as written on the website, like "1,5 TL".
    private func writtenAmount(of line: ParsedIngredientLine) -> String {
        [line.amountText ?? line.amount?.formattedAmount, line.unit].compactMap { $0 }.joined(separator: " ")
    }

    /// The written amount in another of the household's units that measure the same, when the written unit has no quantity unit
    /// or the product can't use it: "1,5 TL" as 0.5 "Esslöffel", "1 cup" as 240 "ml". The system converts the units
    /// (`Measurement`), so this works with the units' names in any language. The unit closest in size is used,
    /// and with a product, only units the product can convert to its stock unit.
    private func convertedUnit(for line: ParsedIngredientLine, product: MDProduct?) -> (unit: MDQuantityUnit, amount: Double)? {
        guard let amount = line.amount, amount > 0, let knownUnit = line.knownUnit, let dimension = knownUnit.dimension else { return nil }
        let candidates = KnownIngredientUnit.allCases.compactMap { other -> (unit: MDQuantityUnit, amount: Double)? in
            guard other != knownUnit, let otherDimension = other.dimension, type(of: otherDimension) == type(of: dimension),
                let match = quantityUnitMatch(for: other.rawValue, knownUnit: other, product: product), match.quality == .exact
            else { return nil }
            let converted = Measurement(value: amount, unit: dimension).converted(to: otherDimension).value
            let rounded = (converted * Self.convertedAmountPrecision).rounded() / Self.convertedAmountPrecision
            guard rounded > 0 else { return nil }
            if let product, stockAmount(for: rounded, quID: match.unit.id, product: product) == nil {
                return nil
            }
            return (match.unit, rounded)
        }
        return candidates.min { abs(log($0.amount / amount)) < abs(log($1.amount / amount)) }
    }

    /// Converted amounts are rounded to three decimals, so 1.5 teaspoons are 0.5 tablespoons, not 0.49999.
    private static let convertedAmountPrecision = 1000.0

    /// The quantity unit for pieces, e.g. "Stück" or "Piece", preferably one the product can use.
    private func pieceUnit(for product: MDProduct) -> MDQuantityUnit? {
        preferredUnits(for: product).first { quantityUnit in
            [quantityUnit.name, quantityUnit.namePlural].contains { KnownIngredientUnit.matching($0) == .piece }
        }
    }

    /// `true` when the quantity unit measures an amount, like grams or milliliters.
    private func isMeasure(quantityUnitID: Int) -> Bool {
        guard let quantityUnit = quantityUnits.first(where: { $0.id == quantityUnitID }) else { return false }
        let knownUnit = KnownIngredientUnit.matching(quantityUnit.name) ?? KnownIngredientUnit.matching(quantityUnit.namePlural)
        return knownUnit?.isMeasure ?? false
    }

    /// A range like "2-3" can't be stored as an amount, so it's shown as written.
    private func rangeText(of line: ParsedIngredientLine) -> String {
        line.amountText.map { [$0, line.unit].compactMap { $0 }.joined(separator: " ") } ?? ""
    }

    /// Makes the unit valid for Grocy:
    /// - Without a unit (e.g. "3 eggs"), the product's consume unit is used.
    /// - When the unit can't be converted to the product's stock unit (e.g. "1 pinch of salt"),
    ///   only "any amount in stock" can be checked, and the amount is shown as written on the website.
    /// - When the unit isn't clear (only suggested, or "1 Paprikaschote" for a product measured in grams),
    ///   the amount is also shown as written on the website, so the recipe doesn't say "1 Gram".
    /// - Without an amount ("n. B. Salz"), the vague quantity is shown.
    private func applyUnitRules(to ingredient: inout ImportedIngredient, product: MDProduct?, unmatchedUnit: String?, isUnitClear: Bool) {
        guard let product else { return }
        let line = ingredient.line

        if ingredient.quID == nil, unmatchedUnit == nil {
            ingredient.quID = product.quIDConsume
        }

        let isConvertible = ingredient.quID.map { stockAmount(for: ingredient.amount, quID: $0, product: product) != nil } ?? false
        let hasNoAmount = ingredient.line.amount == nil
        if !isConvertible || hasNoAmount {
            ingredient.onlyCheckSingleUnitInStock = true
            if ingredient.quID == nil {
                ingredient.quID = product.quIDConsume
            }
            if ingredient.variableAmount.isEmpty, let unmatchedUnit {
                let amountText = ingredient.line.amountText ?? ingredient.line.amount?.formattedAmount
                ingredient.variableAmount = [amountText, unmatchedUnit].compactMap { $0 }.joined(separator: " ")
            }
        }

        if hasNoAmount {
            if ingredient.variableAmount.isEmpty, let vagueAmount = line.vagueAmount {
                ingredient.variableAmount = vagueAmount
            }
        } else if !isUnitClear {
            if line.unit == nil {
                // The amount counts pieces, which the product's measuring unit can't check
                ingredient.onlyCheckSingleUnitInStock = true
            }
            if ingredient.variableAmount.isEmpty {
                let amountText = line.amountText ?? line.amount?.formattedAmount
                ingredient.variableAmount = [amountText, line.unit].compactMap { $0 }.joined(separator: " ")
            }
        }
    }

    // MARK: Names

    /// Lowercased, without diacritics, plural markers and punctuation, for comparing names.
    static func normalizedName(_ name: String) -> String {
        name.removingPluralMarker
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "[^\\p{L}\\p{N} ]", with: " ", options: .regularExpression)
            .split(separator: " ")
            .map { String($0).removingPluralMarker }
            .joined(separator: " ")
    }

    // MARK: Conversion

    /// Whether the ingredient's unit can't be converted to the product's stock unit yet,
    /// so a product-specific conversion would let Grocy check the amount in stock.
    func needsUnitConnection(_ ingredient: ImportedIngredient, product: MDProduct) -> Bool {
        guard let quID = ingredient.quID, quID != product.quIDStock, !ingredient.hasUnmatchedUnit else { return false }
        return stockAmount(for: 1, quID: quID, product: product) == nil
    }

    /// Converts an amount in the unit `quID` to the product's stock unit, the way Grocy stores ingredient amounts.
    /// Returns `nil` when there's no conversion between the two units.
    func stockAmount(for amount: Double, quID: Int, product: MDProduct) -> Double? {
        Self.stockAmount(for: amount, quID: quID, product: product, conversions: conversions)
    }

    static func stockAmount(for amount: Double, quID: Int, product: MDProduct, conversions: MDQuantityUnitConversions) -> Double? {
        RecipeAmountConversion.stockAmount(for: amount, quID: quID, product: product, conversions: conversions)
    }

    // MARK: Saving

    /// The Grocy ingredient for an imported one, or `nil` without a product. Grocy stores the amount in the product's stock unit
    /// and the chosen unit only for displaying it, so the amount is converted here.
    func recipePos(for ingredient: ImportedIngredient, id: Int, recipeID: Int) -> RecipePos? {
        guard let productID = ingredient.productID, let product = products.first(where: { $0.id == productID }) else { return nil }
        let quID = ingredient.quID ?? product.quIDConsume
        let stockAmount = stockAmount(for: ingredient.amount, quID: quID, product: product)
        return RecipePos(
            id: id,
            recipeID: recipeID,
            productID: productID,
            // With "only check if any amount is in stock", Grocy keeps the amount as entered
            amount: ingredient.onlyCheckSingleUnitInStock ? ingredient.amount : (stockAmount ?? ingredient.amount),
            note: ingredient.note,
            quID: quID,
            // Without a conversion, Grocy can only check whether any amount is in stock
            onlyCheckSingleUnitInStock: ingredient.onlyCheckSingleUnitInStock || stockAmount == nil,
            ingredientGroup: ingredient.ingredientGroup,
            variableAmount: ingredient.variableAmount
        )
    }

    // MARK: Servings

    /// The number of servings from a yield like "4", "4 Portionen", "Serves 4-6", "12 cookies" or "2 dozen cookies".
    static func servings(from yield: String?) -> Double? {
        guard let yield else { return nil }
        let dozenFactor: Double = yield.range(of: #"\b(dozen|dutzend)\b"#, options: [.regularExpression, .caseInsensitive]) != nil ? 12 : 1
        let pattern = #"(\d+(?:[.,]\d+)?)"#
        guard let range = yield.range(of: pattern, options: .regularExpression) else {
            // "A dozen cookies"
            return dozenFactor > 1 ? dozenFactor : nil
        }
        guard let value = Double(yield[range].replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value * dozenFactor
    }
}

// MARK: - Connecting units

/// A unit of a recipe's ingredients that can't be converted to its product's stock unit yet, e.g. "EL" for "Butter" in grams.
/// Connecting it adds a conversion for that product, so Grocy can check the amount in stock.
struct RecipeImportUnitConnection: Identifiable, Hashable {
    var id: String { "\(productID)-\(quID)" }
    let productID: Int
    let quID: Int
    /// How many of the product's stock unit one of the unit is.
    var factor: Double
    /// `true` when the factor is an estimate (from the other amount on the website, or a spoon of 15 or 5 g/ml).
    var isFactorSuggested: Bool
    var isIncluded: Bool = true
    /// The ingredient lines with this unit, as written on the website.
    var ingredientLines: [String]
}

extension RecipeImportMapper {
    /// The units to connect for the ingredients that will be saved, one for each product and unit.
    func unitConnections(in draft: RecipeImportDraft) -> [RecipeImportUnitConnection] {
        var connections: [RecipeImportUnitConnection] = []
        for ingredient in draft.ingredients where ingredient.isIncluded && !ingredient.isSaved {
            guard let product = products.first(where: { $0.id == ingredient.productID }), let quID = ingredient.quID,
                needsUnitConnection(ingredient, product: product)
            else { continue }
            if let index = connections.firstIndex(where: { $0.productID == product.id && $0.quID == quID }) {
                connections[index].ingredientLines.append(ingredient.line.originalText)
                if !connections[index].isFactorSuggested, let factor = suggestedFactor(for: ingredient, quID: quID, product: product) {
                    connections[index].factor = factor
                    connections[index].isFactorSuggested = true
                }
                continue
            }
            let factor = suggestedFactor(for: ingredient, quID: quID, product: product)
            connections.append(
                RecipeImportUnitConnection(
                    productID: product.id,
                    quID: quID,
                    factor: factor ?? 1.0,
                    isFactorSuggested: factor != nil,
                    ingredientLines: [ingredient.line.originalText]
                )
            )
        }
        return connections
    }

    /// The conversion factor from the ingredient's unit to the product's stock unit, when the website tells it
    /// ("2 EL (30 g) Butter": 1 EL = 15 g), or for spoons of a product measured in grams or milliliters (15 and 5).
    func suggestedFactor(for ingredient: ImportedIngredient, quID: Int, product: MDProduct) -> Double? {
        let line = ingredient.line
        if let amount = line.amount, amount > 0, let alternative = line.alternativeQuantity,
            let match = quantityUnitMatch(for: alternative.unit, knownUnit: alternative.knownUnit, product: product),
            let stockAmount = stockAmount(for: alternative.amount, quID: match.unit.id, product: product)
        {
            return stockAmount / amount
        }
        guard let quantityUnit = quantityUnits.first(where: { $0.id == quID }),
            let stockUnit = quantityUnits.first(where: { $0.id == product.quIDStock })
        else { return nil }
        let unit = KnownIngredientUnit.matching(quantityUnit.name) ?? KnownIngredientUnit.matching(quantityUnit.namePlural)
        let stock = KnownIngredientUnit.matching(stockUnit.name) ?? KnownIngredientUnit.matching(stockUnit.namePlural)
        guard stock == .gram || stock == .milliliter else { return nil }
        switch unit {
        case .tablespoon: return 15
        case .teaspoon: return 5
        default: return nil
        }
    }
}
