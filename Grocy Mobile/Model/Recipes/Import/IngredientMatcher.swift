//
//  IngredientMatcher.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.26.
//

import Foundation

// MARK: - Match quality

/// How an imported ingredient got its product or quantity unit.
nonisolated enum IngredientMatchQuality: Hashable, Sendable {
    /// The names are the same (apart from case, plural or a known spelling of the unit).
    case exact
    /// A likely match the person should check, e.g. "Sahne" for "süße Sahne".
    case suggested
    /// Suggested by Apple Intelligence, for an ingredient whose name matches no product, e.g. "Pflanzenöl" → "Rapsöl".
    case intelligence
    /// Chosen by the person.
    case manual
    /// Nothing was found.
    case none

    /// Suggestions, from the names or from Apple Intelligence, that the person should check.
    var needsCheck: Bool {
        self == .suggested || self == .intelligence
    }
}

/// A product that may fit an ingredient, with a score: 100 and more is an exact match, lower ones are suggestions.
struct ProductMatchCandidate {
    let product: MDProduct
    let score: Int

    var quality: IngredientMatchQuality { score >= RecipeImportMapper.exactProductScore ? .exact : .suggested }
}

// MARK: - Products

extension RecipeImportMapper {
    /// Candidates below this score aren't suggested.
    static let minimumProductScore = 40
    /// Candidates with at least this score are exact matches.
    static let exactProductScore = 100

    /// Finds the product for an ingredient name, or `nil` when nothing fits well enough.
    func matchProduct(for ingredientName: String, note: String = "") -> MDProduct? {
        productCandidates(for: ingredientName, note: note).first?.product
    }

    /// Products that may fit an ingredient, best first.
    ///
    /// The note is used to prefer a more specific product: "Thymian (getrockneter)" finds "Thymian, getrocknet"
    /// when it exists, and "Thymian" otherwise. Besides the same name, a product fits when all its words appear
    /// in the ingredient ("Sahne" in "süße Sahne"), when it's the end of a compound word ("Schnitzel" in "Schweineschnitzel"),
    /// when the compound names a part of it ("Knoblauch" for "Knoblauchzehe"), when it's more specific than the ingredient
    /// ("Mehl Type 405" for "Mehl"), or when the names differ by a typo.
    ///
    /// Descriptive words ("gehackt", "large") don't count, synonyms ("Möhren", "Karotten") are the same word,
    /// and a product the person chose for the same ingredient before (`productAliases`) is an exact match.
    ///
    /// The ingredient's words are analyzed in `language` (default: the recipe's language), the products' words in the household's.
    func productCandidates(for ingredientName: String, note: String = "", language: String? = nil, limit: Int = 5) -> [ProductMatchCandidate] {
        let normalizedIngredient = Self.normalizedName(ingredientName)
        let productLanguage = householdLanguage
        let ingredientLanguage = language ?? recipeLanguage ?? productLanguage
        guard let ingredient = Self.matchableName(ingredientName, language: ingredientLanguage) else { return [] }
        // Word classes are guesses: the name is also compared with the words NaturalLanguage took for descriptive ("Sel" in "sel fin")
        let withoutWordClasses = ingredient.leftOutTaggedWords ? Self.matchableName(ingredientName, language: ingredientLanguage, wordClasses: false) : nil
        let noteStems = Set(Self.normalizedName(note).split(separator: " ").map { Self.stem(String($0)) })
        let aliasedProduct = productAliases[normalizedIngredient]

        let candidates = products.filter(\.active).compactMap { product -> ProductMatchCandidate? in
            let normalizedProduct = Self.normalizedName(product.name)
            if let aliasedProduct, normalizedProduct == aliasedProduct {
                return ProductMatchCandidate(product: product, score: Self.aliasProductScore)
            }
            // Product names are names, not descriptions: their words count, whatever NaturalLanguage takes them for
            guard let productName = Self.matchableName(product.name, language: productLanguage, wordClasses: false) else { return nil }
            let score = max(
                Self.score(product: productName, ingredient: ingredient, noteStems: noteStems),
                // Matching all words is the better match: "Passierte Tomaten", not "Tomaten", for "passierte Tomaten"
                withoutWordClasses.map { Self.score(product: productName, ingredient: $0, noteStems: noteStems) + Self.allWordsBonus } ?? 0
            )
            return score >= Self.minimumProductScore ? ProductMatchCandidate(product: product, score: score) : nil
        }
        let ingredientLength = ingredient.joined.count
        return Array(
            candidates.sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                // The product whose name is closest in length is the more likely one
                let lhsDistance = abs(lhs.product.name.count - ingredientLength)
                let rhsDistance = abs(rhs.product.name.count - ingredientLength)
                if lhsDistance != rhsDistance { return lhsDistance < rhsDistance }
                return lhs.product.name < rhs.product.name
            }
            .prefix(limit)
        )
    }

    /// The language of the household's product names (ISO 639-1), recognized from the names.
    var householdLanguage: String? {
        IngredientWordAnalysis.language(ofProductNames: products.map(\.name))
    }

    /// Names analyzed before, as analyzing a name with NaturalLanguage takes a while and products are compared with every ingredient.
    private static var matchableNames: [String: MatchableName] = [:]

    private static func matchableName(_ name: String, language: String?, wordClasses: Bool = true) -> MatchableName? {
        let key = "\(language ?? "")|\(IngredientWordAnalysis.usesNaturalLanguage)|\(wordClasses)|\(name)"
        if let cached = matchableNames[key] {
            return cached
        }
        guard let matchableName = MatchableName(name, language: language, wordClasses: wordClasses) else { return nil }
        if matchableNames.count > 5000 {
            matchableNames.removeAll()
        }
        matchableNames[key] = matchableName
        return matchableName
    }

    /// What a product gets more when it matches the ingredient with the words NaturalLanguage took for descriptive.
    private static let allWordsBonus = 5

    /// The score of a product the person chose for the same ingredient before.
    static let aliasProductScore = 200

    /// Whether an ingredient isn't a product to keep in stock, like "Wasser", "Fett für die Form" or "cling film".
    static func isNonProduct(_ ingredientName: String) -> Bool {
        let stems = normalizedName(ingredientName).split(separator: " ").map(String.init).filter { !fillerWords.contains($0) }.map { stem($0) }
        let withoutPurpose = IngredientVocabulary.removing(IngredientVocabulary.purposePhrases, from: stems).remaining
        let core = IngredientVocabulary.removing(IngredientVocabulary.descriptivePhrases, from: withoutPurpose).remaining
        return !core.isEmpty && IngredientVocabulary.nonProducts.contains(core)
    }

    /// Products to offer Apple Intelligence for an ingredient that matched none by name.
    /// The model's context is small, so with many products only those sharing the most letter triples with the ingredient are offered.
    func intelligenceCandidates(for ingredientName: String, limit: Int = 120) -> [MDProduct] {
        let activeProducts = products.filter(\.active)
        guard activeProducts.count > limit else { return activeProducts }
        let ingredientTrigrams = Self.trigrams(of: ingredientName)
        return
            activeProducts
            .map { (product: $0, shared: Self.trigrams(of: $0.name).intersection(ingredientTrigrams).count) }
            .sorted { $0.shared > $1.shared }
            .prefix(limit)
            .map(\.product)
    }

    /// Sets the product Apple Intelligence suggested, then the unit again, as units depend on the product's conversions.
    func intelligenceSuggested(_ product: MDProduct, for ingredient: inout ImportedIngredient) {
        ingredient.productID = product.id
        ingredient.productMatch = .intelligence
        productChanged(&ingredient)
    }

    /// Whether Apple Intelligence should look for a product: nothing matched by name, and the person hasn't chosen one.
    static func needsIntelligenceMatch(_ ingredient: ImportedIngredient) -> Bool {
        ingredient.isIncluded && !ingredient.isSaved && ingredient.productID == nil && ingredient.productMatch == .none
    }

    /// The letter triples of a name, for finding names that share parts (e.g. "Kirschtomate" and "Tomate").
    static func trigrams(of name: String) -> Set<String> {
        let letters = Array(normalizedName(name).replacingOccurrences(of: " ", with: ""))
        guard letters.count >= 3 else { return [String(letters)] }
        return Set((0...(letters.count - 3)).map { String(letters[$0..<($0 + 3)]) })
    }

    /// Words that don't tell products apart.
    private static let fillerWords: Set<String> = ["und", "oder", "mit", "and", "or", "with", "of", "the", "a"]

    /// The words of a name, stemmed and joined, so they're computed once per name.
    /// Synonyms are replaced by the first name of their group, and descriptive words are kept apart:
    /// those NaturalLanguage tags as adjectives, verbs or adverbs (when the name has a noun), and those of `IngredientVocabulary`.
    private struct MatchableName {
        /// The words without descriptive words, as written, for compound words and typos.
        let words: [String]
        /// The stems of the words, with synonyms replaced and without descriptive words.
        let stems: [String]
        let stemSet: Set<String>
        /// The stems of the descriptive words ("gehackt", "large").
        let descriptors: Set<String>
        /// The name without spaces, for compound words.
        let joined: String
        /// Whether words NaturalLanguage tagged as descriptive were left out.
        let leftOutTaggedWords: Bool

        init?(_ name: String, language: String?, wordClasses: Bool = true) {
            let withFunctionWords = IngredientWordAnalysis.words(of: name, language: language).filter { !RecipeImportMapper.fillerWords.contains($0.word) }
            let analyzed = withFunctionWords.filter { $0.wordClass != .function }
            guard !analyzed.isEmpty else { return nil }
            let allWords = analyzed.map(\.word)
            // Synonyms are replaced before function words are left out, as they may contain some ("all-purpose flour")
            let functionStems = Set(withFunctionWords.filter { $0.wordClass == .function }.map(\.stem))
            var canonical = IngredientVocabulary.canonicalizingSynonyms(withFunctionWords.map(\.stem))
            canonical.removeAll { functionStems.contains($0) }
            if canonical.isEmpty {
                canonical = analyzed.map(\.stem)
            }
            var (core, removed) = IngredientVocabulary.removing(IngredientVocabulary.descriptivePhrases, from: canonical)
            // Words NaturalLanguage tags as descriptive, but only next to a noun: a name of one word is often tagged wrongly
            var leftOutTaggedWords = false
            if wordClasses, analyzed.contains(where: { $0.wordClass == .noun }) {
                let taggedDescriptive = Set(analyzed.filter { $0.wordClass == .descriptive }.map(\.stem))
                let tagged = core.filter { taggedDescriptive.contains($0) }
                if !tagged.isEmpty, tagged.count < core.count {
                    removed += tagged
                    core.removeAll { taggedDescriptive.contains($0) }
                    leftOutTaggedWords = true
                }
            }
            // A name of descriptive words only ("Fein") is compared as it is
            let keepsAll = core.isEmpty
            let removedStems = Set(removed)
            let stemsByWord = Dictionary(analyzed.map { ($0.word, $0.stem) }, uniquingKeysWith: { first, _ in first })
            let coreWords = keepsAll ? allWords : allWords.filter { !removedStems.contains(stemsByWord[$0] ?? RecipeImportMapper.stem($0)) }
            self.words = coreWords.isEmpty ? allWords : coreWords
            self.stems = keepsAll ? canonical : core
            self.stemSet = Set(stems)
            self.descriptors = keepsAll ? [] : removedStems
            self.joined = words.joined()
            self.leftOutTaggedWords = leftOutTaggedWords
        }
    }

    private static func score(product: MatchableName, ingredient: MatchableName, noteStems: Set<String>) -> Int {
        let score = nameScore(product: product, ingredient: ingredient, noteStems: noteStems)
        guard score > 0 else { return 0 }
        // A product described in a way the ingredient isn't ("Gehackte Tomaten" for "Tomaten") is another product
        let extraDescriptors = product.descriptors.subtracting(ingredient.descriptors).subtracting(noteStems)
        if !extraDescriptors.isEmpty {
            return min(score, 75) - 5 * extraDescriptors.count
        }
        // The product described the same way ("Gehackte Tomaten" for "gehackte Tomaten") is the better one
        return product.descriptors.isEmpty ? score : score + 5
    }

    private static func nameScore(product: MatchableName, ingredient: MatchableName, noteStems: Set<String>) -> Int {
        let productStems = product.stemSet
        let nameStems = ingredient.stemSet

        // Same name, possibly made more specific by the note: "Thymian, getrocknet" for "Thymian (getrockneter)"
        if productStems.isSuperset(of: nameStems) {
            let extraStems = productStems.subtracting(nameStems)
            if extraStems.isEmpty {
                return exactProductScore
            }
            if extraStems.isSubset(of: noteStems) {
                return exactProductScore + 10 + extraStems.count
            }
            // More specific than the ingredient ("Mehl Type 405" for "Mehl"); the more extra words, the less likely
            return max(minimumProductScore, 60 - 5 * extraStems.count)
        }

        // All words of the product appear in the ingredient ("Sahne" in "süße Sahne")
        if productStems.isSubset(of: nameStems.union(noteStems)), !productStems.isDisjoint(with: nameStems) {
            let covered = Double(productStems.intersection(nameStems).count) / Double(nameStems.count)
            // The product with the ingredient's main word, its last one, is the better one: "Flour", not "Bread", for "bread flour"
            let headBonus = ingredient.stems.last.map { productStems.contains($0) } == true ? 5 : 0
            return 70 + Int((20 * covered).rounded()) + headBonus
        }

        // A part of the product: "Knoblauch" for "Knoblauchzehe", "Lorbeerblätter" for "Lorbeer", "Lachs" for "Lachsfilet"
        if let partScore = partScore(product: product, ingredient: ingredient) {
            return partScore
        }

        // Compound words: "Schnitzel" in "Schweineschnitzel", "Zwiebeln" in "Gemüsezwiebel",
        // or the more specific "Weizenmehl" for "Mehl" (and any oil for "Öl")
        if isCompound(ending: product, in: ingredient.words, minimumLength: 4) {
            return 55
        }
        if isCompound(ending: ingredient, in: product.words, minimumLength: ingredient.joined == "ol" ? 2 : 4) {
            return 45
        }

        // Typos and other spellings ("Jogurt" for "Joghurt")
        let shorterLength = min(product.joined.count, ingredient.joined.count)
        let allowedDistance = shorterLength >= 8 ? 2 : (shorterLength >= 5 ? 1 : 0)
        if allowedDistance > 0, levenshteinDistance(product.joined, ingredient.joined, limit: allowedDistance) <= allowedDistance {
            return 40
        }
        return 0
    }

    /// Whether one of `words` is a compound word that ends with `name` ("gemusezwiebel" ends with "zwiebeln", or its stem).
    private static func isCompound(ending name: MatchableName, in words: [String], minimumLength: Int) -> Bool {
        guard name.joined.count >= minimumLength else { return false }
        let nameStem = name.words.count == 1 ? stem(name.joined) : name.joined
        return words.contains { word in
            (word.count > name.joined.count && word.hasSuffix(name.joined))
                || (nameStem.count >= minimumLength && word.count > nameStem.count && stem(word).hasSuffix(nameStem))
        }
    }

    /// The score when one name is a compound of the other and a part, like "Knoblauchzehe" of "Knoblauch":
    /// exact for parts that are portions ("Zehe", "Blatt"), a suggestion for things made from it ("Saft", "Filet").
    private static func partScore(product: MatchableName, ingredient: MatchableName) -> Int? {
        func part(of compound: [String], after name: MatchableName) -> String? {
            guard name.words.count == 1, let word = name.words.first else { return nil }
            let wordStem = stem(word)
            let prefixes = Set([word, wordStem] + ["n", "en", "s", "e", "es", "er"].map { wordStem + $0 }).filter { $0.count >= 2 }
            for compoundWord in compound {
                for prefix in prefixes where compoundWord.count > prefix.count && compoundWord.hasPrefix(prefix) {
                    let partStem = stem(String(compoundWord.dropFirst(prefix.count)))
                    if IngredientVocabulary.unitParts.contains(partStem) || IngredientVocabulary.likelyParts.contains(partStem) {
                        return partStem
                    }
                }
            }
            return nil
        }
        if let partStem = part(of: ingredient.words, after: product) {
            return IngredientVocabulary.unitParts.contains(partStem) ? exactProductScore : 85
        }
        if let partStem = part(of: product.words, after: ingredient) {
            // A product made from the ingredient ("Zitronensaft" for "Zitrone") is less likely than the other way round
            return IngredientVocabulary.unitParts.contains(partStem) ? exactProductScore : 50
        }
        return nil
    }

    /// A word without the usual English and German plural and adjective endings, for comparing words:
    /// "Zwiebeln" → "zwiebel", "tomatoes" → "tomato", "getrockneter" and "getrocknet" → "getrocknet".
    /// Both sides of a comparison are stemmed, so stems don't need to be real words.
    /// Endings are removed until none is left, so words that differ by one ending get the same stem
    /// ("champignons" → "champignon" → "champigno", and "champignon" → "champigno").
    static func stem(_ word: String) -> String {
        let irregular = ["eier": "ei", "eiern": "ei", "leaves": "leaf", "knives": "knife", "loaves": "loaf"]
        if let stem = irregular[word] { return stem }
        var current = word
        while let shorter = strippingEnding(current) {
            current = shorter
        }
        return current
    }

    private static func strippingEnding(_ word: String) -> String? {
        guard word.count > 3 else { return nil }
        for suffix in ["oes", "ies", "ern", "er", "es", "en", "em", "n", "s", "e"] where word.hasSuffix(suffix) {
            let stem = String(word.dropLast(suffix.count))
            if stem.count >= 3 {
                switch suffix {
                case "ies": return stem + "y"
                case "oes": return stem + "o"
                default: return stem
                }
            }
        }
        return nil
    }

    /// The Levenshtein distance between two strings, or `limit + 1` once it exceeds `limit`.
    static func levenshteinDistance(_ lhs: String, _ rhs: String, limit: Int) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            var rowMinimum = current[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                rowMinimum = min(rowMinimum, current[j])
            }
            if rowMinimum > limit { return limit + 1 }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}

// MARK: - Quantity units

extension RecipeImportMapper {
    /// Finds the Grocy quantity unit for a unit from a website, by its name or plural name,
    /// or by any spelling of the same known unit (so "EL" finds a unit named "Esslöffel" or "Tablespoon").
    func matchQuantityUnit(for unit: String, knownUnit: KnownIngredientUnit?) -> MDQuantityUnit? {
        quantityUnitMatch(for: unit, knownUnit: knownUnit)?.unit
    }

    /// The quantity unit for a unit from a website, and how sure the match is.
    ///
    /// Exact: the name or plural name, any spelling of the same known unit ("g" finds "Gramm" or "grams"),
    /// or a word of the unit's name ("g" finds "Gramm (g)"). Suggested: the same word stem ("Dosen" finds "Dose")
    /// or an abbreviation of the name ("Scheib" finds "Scheibe").
    ///
    /// When several units fit (e.g. "Pck." fits "Pack" and "Packung"), the one the product can use is preferred
    /// (see `preferredUnits(for:)`), so the amount can be converted to the product's stock unit.
    func quantityUnitMatch(for unit: String, knownUnit: KnownIngredientUnit?, product: MDProduct? = nil) -> (
        unit: MDQuantityUnit, quality: IngredientMatchQuality
    )? {
        let token = unit.normalizedUnitToken
        guard !token.isEmpty else { return nil }
        let activeUnits = preferredUnits(for: product)
        let spellings = Set([token]).union(knownUnit.map(IngredientUnitSpellings.allSpellings(of:)) ?? [])

        func names(of quantityUnit: MDQuantityUnit) -> [String] {
            [quantityUnit.name, quantityUnit.namePlural].map(\.normalizedUnitToken).filter { !$0.isEmpty }
        }

        if let direct = activeUnits.first(where: { names(of: $0).contains(token) }) {
            return (direct, .exact)
        }
        if let known = activeUnits.first(where: { !spellings.isDisjoint(with: names(of: $0)) }) {
            return (known, .exact)
        }
        // Names like "Gramm (g)" or "g (Gramm)"
        if let word = activeUnits.first(where: { quantityUnit in
            names(of: quantityUnit).contains { name in !spellings.isDisjoint(with: Self.unitNameWords(name)) }
        }) {
            return (word, .exact)
        }
        let tokenStem = Self.stem(Self.normalizedName(token))
        if let stemmed = activeUnits.first(where: { names(of: $0).contains { Self.stem(Self.normalizedName($0)) == tokenStem } }) {
            return (stemmed, .suggested)
        }
        if knownUnit == nil, token.count >= 3,
            let abbreviated = activeUnits.first(where: { names(of: $0).contains { $0.count > token.count && $0.hasPrefix(token) } })
        {
            return (abbreviated, .suggested)
        }
        return nil
    }

    /// The active quantity units, best first for `product`: its own units and the ones that convert to its stock unit,
    /// then the ones other products use (a household's "Stück" before Grocy's unused default "Piece"), then the rest.
    func preferredUnits(for product: MDProduct?) -> [MDQuantityUnit] {
        let usedIDs = Set(products.flatMap { [$0.quIDStock, $0.quIDPurchase, $0.quIDConsume] })
        func rank(_ quantityUnit: MDQuantityUnit) -> Int {
            if let product {
                let ownIDs = [product.quIDStock, product.quIDPurchase, product.quIDConsume, product.quIDPrice]
                if ownIDs.contains(quantityUnit.id) || stockAmount(for: 1, quID: quantityUnit.id, product: product) != nil {
                    return 0
                }
            }
            return usedIDs.contains(quantityUnit.id) ? 1 : 2
        }
        return quantityUnits.filter(\.active).enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// The words of a unit name, without parentheses and punctuation ("Gramm (g)" → "gramm", "g").
    private static func unitNameWords(_ name: String) -> Set<String> {
        Set(name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0).normalizedUnitToken })
    }
}

// MARK: - Names for new units

/// The language of the unit names suggested for new quantity units (ISO 639-1).
nonisolated enum IngredientUnitLanguage {
    /// The language of the person's app settings, for units that are spelled the same in many languages ("g", "ml").
    static var appLanguage: String {
        let key = UserDefaults.standard.string(forKey: "localizationKey") ?? Locale.current.language.languageCode?.identifier ?? "en"
        return IngredientUnitSpellings.languageCode(of: key)
    }

    /// The language of a recipe's ingredient lines, from the units they use ("EL", "Bund" or "tbsp", "cups").
    /// A unit counts for the languages it belongs to, and less the more languages share it, so "g" hardly counts.
    static func detect(in lines: [ParsedIngredientLine]) -> String? {
        var votes: [String: Double] = [:]
        for line in lines {
            guard let unit = line.unit, let knownUnit = line.knownUnit else { continue }
            let languages = IngredientUnitSpellings.languages(ofSpelling: unit, unit: knownUnit)
            // Spellings of many languages ("g", "ml") don't tell the language
            guard !languages.isEmpty, languages.count <= 3 else { continue }
            for language in languages {
                votes[language, default: 0] += 1 / Double(languages.count)
            }
        }
        let ranked = votes.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value >= 1, ranked.dropFirst().first?.value != best.value else { return nil }
        return best.key
    }
}

extension ParsedIngredientLine {
    /// The name and plural name for a new quantity unit for this line's unit:
    /// the full name of a known unit in the language of its spelling ("TL" → "Teelöffel"), or the unit as written.
    nonisolated func newQuantityUnitNames(language: String) -> (singular: String, plural: String)? {
        guard let unit, !unit.isEmpty else { return nil }
        if let knownUnit {
            let spellingLanguages = IngredientUnitSpellings.languages(ofSpelling: unit, unit: knownUnit)
            let nameLanguage = spellingLanguages.contains(language) || spellingLanguages.isEmpty ? language : spellingLanguages[0]
            return knownUnit.names(in: nameLanguage)
        }
        let name = unit.removingPluralMarker.trimmingTrailingPeriod
        return (name.capitalizedFirstLetter, "")
    }
}
