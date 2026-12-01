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
    ///
    /// Names are tagged with a capital first letter, like the start of a sentence: lowercase fragments like "crème fraîche"
    /// are often tagged wrongly ("crème" as an adjective). Only nouns get their base form, as the base form of a word
    /// tagged wrongly is another word ("sucre" as a verb is "sucrer"); other words are compared by their stem.
    static func words(of text: String, language: String?) -> [AnalyzedWord] {
        guard usesNaturalLanguage, let language, let tagger = tagger(for: language) else {
            return plainWords(of: text)
        }
        let name = text.capitalizedFirstLetter
        tagger.string = name
        tagger.setLanguage(NLLanguage(rawValue: language), range: name.startIndex..<name.endIndex)
        var words: [AnalyzedWord] = []
        tagger.enumerateTags(in: name.startIndex..<name.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) {
            tag,
            range in
            let parts = RecipeImportMapper.normalizedName(String(name[range])).split(separator: " ").map(String.init)
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            let normalizedLemma = lemma.map(RecipeImportMapper.normalizedName).flatMap { $0.isEmpty ? nil : $0 }
            for part in parts {
                let wordClass = wordClass(of: tag, word: part, lemma: parts.count == 1 ? normalizedLemma : nil)
                // The base form belongs to the whole token; "Bio-Ei" is split into words without one
                let baseForm = parts.count == 1 && wordClass == .noun ? normalizedLemma : nil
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

    /// The tags of names are guesses, as names aren't sentences ("laurier" is tagged as a verb, "lentilles" as a determiner).
    /// So only adverbs and inflected adjectives and verbs count as descriptive: participles like "hachées" (base form "haché"),
    /// "chopped" ("chop") or "gehackte" ("hacken"), not "flour" or "cerise" tagged as verbs. Function words are short.
    private static func wordClass(of tag: NLTag?, word: String, lemma: String?) -> AnalyzedWord.WordClass {
        switch tag {
        case .noun?:
            return .noun
        case .adverb?:
            return .descriptive
        case .adjective?, .verb?:
            guard let lemma, lemma != word else { return .unknown }
            return .descriptive
        case .preposition?, .determiner?, .conjunction?, .particle?, .pronoun?, .classifier?:
            return word.count <= maximumFunctionWordLength ? .function : .unknown
        default:
            return .unknown
        }
    }

    /// Longer words tagged as function words are taken for nouns tagged wrongly ("lentilles").
    private static let maximumFunctionWordLength = 4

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
