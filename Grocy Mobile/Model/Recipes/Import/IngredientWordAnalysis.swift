//
//  IngredientWordAnalysis.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation
import NaturalLanguage

/// A word of an ingredient or product name, normalized, with what NaturalLanguage knows about it.
struct AnalyzedWord: Equatable {
    /// The word, normalized like `RecipeImportMapper.normalizedName(_:)`.
    let word: String
    /// The stem of the word's base form ("Zwiebeln" → "zwiebel", "amandes" → "amand").
    let stem: String
    let wordClass: WordClass

    enum WordClass {
        case noun
        /// Adjectives, verbs and adverbs, like "gehackt", "large" or "finement": how an ingredient is prepared, not which it is.
        case descriptive
        /// Prepositions, articles and conjunctions, like "d'" in "huile d'olive".
        case function
        /// A word NaturalLanguage doesn't know, or a language it can't tag.
        case unknown
    }
}

/// Splits ingredient and product names into words with NaturalLanguage: base forms (lemmas) for comparing words,
/// and word classes, so descriptive words are recognized in every language NaturalLanguage can tag
/// (among others English, German, French, Spanish, Portuguese and Russian, not Italian or Dutch).
/// In other languages, words are compared by `RecipeImportMapper.stem(_:)` and the lists of `IngredientVocabulary`.
enum IngredientWordAnalysis {
    /// Whether NaturalLanguage is used. Switched off, only the word lists are used (for comparing both in tests).
    static var usesNaturalLanguage = true

    /// The words of a name in a language (ISO 639-1), or split at spaces when the language isn't known.
    static func words(of name: String, language: String?) -> [AnalyzedWord] {
        guard usesNaturalLanguage, let language, let tagger = tagger(for: language) else {
            return plainWords(of: name)
        }
        tagger.string = name
        tagger.setLanguage(NLLanguage(rawValue: language), range: name.startIndex..<name.endIndex)
        var words: [AnalyzedWord] = []
        tagger.enumerateTags(in: name.startIndex..<name.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) {
            tag,
            range in
            let parts = RecipeImportMapper.normalizedName(String(name[range])).split(separator: " ").map(String.init)
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            let wordClass = wordClass(of: tag)
            for part in parts {
                // The base form belongs to the whole token; "Bio-Ei" is split into words without one
                let baseForm = parts.count == 1 ? lemma.map(RecipeImportMapper.normalizedName).flatMap { $0.isEmpty ? nil : $0 } : nil
                words.append(AnalyzedWord(word: part, stem: RecipeImportMapper.stem(baseForm ?? part), wordClass: wordClass))
            }
            return true
        }
        return words.isEmpty ? plainWords(of: name) : words
    }

    private static func plainWords(of name: String) -> [AnalyzedWord] {
        RecipeImportMapper.normalizedName(name).split(separator: " ").map {
            AnalyzedWord(word: String($0), stem: RecipeImportMapper.stem(String($0)), wordClass: .unknown)
        }
    }

    private static func wordClass(of tag: NLTag?) -> AnalyzedWord.WordClass {
        switch tag {
        case .noun?: .noun
        case .adjective?, .verb?, .adverb?: .descriptive
        case .preposition?, .determiner?, .conjunction?, .particle?, .pronoun?, .classifier?: .function
        default: .unknown
        }
    }

    /// One tagger per language, as creating one is slow. `nil` for languages NaturalLanguage can't tag.
    private static var taggers: [String: NLTagger?] = [:]

    private static func tagger(for language: String) -> NLTagger? {
        if let tagger = taggers[language] {
            return tagger
        }
        let available = Set(NLTagger.availableTagSchemes(for: .word, language: NLLanguage(rawValue: language)))
        let tagger = available.isSuperset(of: [.lexicalClass, .lemma]) ? NLTagger(tagSchemes: [.lexicalClass, .lemma]) : nil
        taggers[language] = tagger
        return tagger
    }

    /// The language of a household's product names (ISO 639-1), or `nil` when it can't be recognized.
    static func language(ofProductNames names: [String]) -> String? {
        let key = names.count.description + (names.first ?? "") + (names.last ?? "")
        if let cached = productLanguages[key] {
            return cached
        }
        let language = IngredientLineParser.recognizedLanguage(of: names)?.code
        productLanguages[key] = language
        return language
    }

    private static var productLanguages: [String: String?] = [:]
}
