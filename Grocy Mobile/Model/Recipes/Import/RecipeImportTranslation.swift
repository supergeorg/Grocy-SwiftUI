//
//  RecipeImportTranslation.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation
import Translation

/// Translates the ingredient names of a recipe in another language than the household's products
/// ("huile d'olive" for "Olivenöl"), on the device with Apple's Translation framework, so they can be matched by name.
enum RecipeImportTranslation {
    /// The recipe's language and the household's, when they differ and both are known.
    static func languages(of draft: RecipeImportDraft, mapper: RecipeImportMapper) -> (source: Locale.Language, target: Locale.Language)? {
        guard let recipeLanguage = draft.language, let householdLanguage = mapper.householdLanguage, recipeLanguage != householdLanguage else { return nil }
        return (Locale.Language(identifier: recipeLanguage), Locale.Language(identifier: householdLanguage))
    }

    /// Whether the languages can be translated on this device: `.installed` translates right away,
    /// `.supported` needs the person to download the languages first.
    static func status(from source: Locale.Language, to target: Locale.Language) async -> LanguageAvailability.Status {
        await LanguageAvailability().status(from: source, to: target)
    }

    /// The ingredients whose names are translated: not saved, not chosen by the person, and not matched exactly.
    static func ingredientsToTranslate(in draft: RecipeImportDraft) -> [ImportedIngredient] {
        draft.ingredients.filter { !$0.isSaved && $0.translatedName == nil && $0.productMatch != .manual && $0.productMatch != .exact }
    }

    /// Translates the names with a session for the recipe's and the household's language, and matches the ingredients again.
    /// Translations that find a better product are used, others only shown.
    static func translate(_ draft: inout RecipeImportDraft, with session: sending TranslationSession, mapper: RecipeImportMapper) async throws {
        let ingredients = ingredientsToTranslate(in: draft)
        guard !ingredients.isEmpty else { return }
        // Whole lines translate better than names alone, which have no context: "ail" becomes "Pfeffer",
        // "2 gousses d'ail" "2 Knoblauchzehen". A line split into several ingredients is translated by name.
        let lineCounts = Dictionary(draft.ingredients.map { ($0.line.originalText, 1) }, uniquingKeysWith: +)
        let wholeLines = Set(ingredients.filter { lineCounts[$0.line.originalText] == 1 && !$0.line.originalText.isEmpty }.map(\.id))
        let texts = ingredients.map { (id: $0.id, text: wholeLines.contains($0.id) ? $0.line.originalText : $0.line.name) }
        let translated = try await translations(of: texts, with: session)
        var names: [UUID: String] = [:]
        for (id, text) in translated {
            let name = wholeLines.contains(id) ? ingredientName(inTranslatedLine: text, from: draft.language, to: mapper.householdLanguage) : text
            names[id] = name.isEmpty ? text : name
        }
        mapper.applyTranslations(names, to: &draft)
        GrocyLogger.info("Translated \(names.count) ingredient names of \(draft.name).")
    }

    /// The ingredient's name in a translated line. Translation often keeps the source's unit abbreviation ("1.5 TL Salz" becomes
    /// "1.5 TL salt"), so a line whose unit isn't known in the household's language is parsed in the recipe's language too.
    static func ingredientName(inTranslatedLine text: String, from recipeLanguage: String?, to householdLanguage: String?) -> String {
        let parsed = IngredientLineParser.parse(text, language: householdLanguage)
        guard parsed.unit == nil, recipeLanguage != householdLanguage else { return parsed.name }
        let inRecipeLanguage = IngredientLineParser.parse(text, language: recipeLanguage)
        return inRecipeLanguage.unit != nil && !inRecipeLanguage.name.isEmpty ? inRecipeLanguage.name : parsed.name
    }

    /// Translates the texts in one batch. The session isn't `Sendable`, so it's used outside the main actor only here.
    @concurrent nonisolated private static func translations(of texts: [(id: UUID, text: String)], with session: sending TranslationSession) async throws
        -> [UUID: String]
    {
        let requests = texts.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id.uuidString) }
        var names: [UUID: String] = [:]
        for response in try await session.translations(from: requests) {
            guard let identifier = response.clientIdentifier, let id = UUID(uuidString: identifier) else { continue }
            names[id] = response.targetText
        }
        return names
    }

    /// Translates right away when the languages are installed. Returns `false` when they still have to be downloaded,
    /// or the recipe needs no translation.
    static func translateIfInstalled(_ draft: inout RecipeImportDraft, mapper: RecipeImportMapper) async -> Bool {
        guard let languages = languages(of: draft, mapper: mapper), !ingredientsToTranslate(in: draft).isEmpty,
            await status(from: languages.source, to: languages.target) == .installed
        else { return false }
        do {
            let session = TranslationSession(installedSource: languages.source, target: languages.target)
            try await translate(&draft, with: session, mapper: mapper)
            return true
        } catch {
            GrocyLogger.warning("Translating the ingredients failed. \(error)")
            return false
        }
    }
}

extension RecipeImportMapper {
    /// Uses translated ingredient names: an ingredient gets the product its translated name matches,
    /// when that one fits better than the product of its name on the website.
    func applyTranslations(_ names: [UUID: String], to draft: inout RecipeImportDraft) {
        for index in draft.ingredients.indices {
            var ingredient = draft.ingredients[index]
            guard let translatedName = names[ingredient.id], !ingredient.isSaved, ingredient.productMatch != .manual else { continue }
            // Product names start with a capital letter; translations of a lowercase name often don't ("gelber Paprika")
            let translated = translatedName.trimmingCharacters(in: .whitespacesAndNewlines).capitalizedFirstLetter
            guard !translated.isEmpty, translated.localizedCaseInsensitiveCompare(ingredient.line.name) != .orderedSame else { continue }
            ingredient.translatedName = translated
            let original = productCandidates(for: ingredient.line.name, note: ingredient.line.note, language: draft.language).first
            if let match = productCandidates(for: translated, note: ingredient.line.note, language: householdLanguage).first,
                match.score > (original?.score ?? 0)
            {
                ingredient.productID = match.product.id
                ingredient.productMatch = match.quality
                // "Wasser" left out by its name, but the household has a product for it in its language; or water found by the translation
                if match.quality == .exact, Self.isNonProduct(ingredient.line.name) {
                    ingredient.isIncluded = true
                } else if match.quality != .exact, Self.isNonProduct(translated) {
                    ingredient.isIncluded = false
                }
                productChanged(&ingredient)
            } else if ingredient.productID == nil, Self.isNonProduct(translated) {
                ingredient.isIncluded = false
            }
            draft.ingredients[index] = ingredient
        }
    }
}
