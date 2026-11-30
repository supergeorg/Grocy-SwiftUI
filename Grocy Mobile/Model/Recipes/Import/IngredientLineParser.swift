//
//  IngredientLineParser.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 14.11.26.
//

import Foundation
import NaturalLanguage

// MARK: - Parsed ingredient line

/// One ingredient line from a recipe website, split into amount, unit, name and note.
///
/// `"2-3 EL Olivenöl, kaltgepresst"` becomes amount 3, amount text `"2-3"`, unit `"EL"`,
/// name `"Olivenöl"` and note `"kaltgepresst"`.
nonisolated struct ParsedIngredientLine: Equatable, Sendable {
    /// The full line as it was on the website.
    var originalText: String
    /// The amount, or `nil` when the line has none (e.g. "Salt and pepper"). For a range, the upper bound.
    var amount: Double?
    /// The amount as written, set only when it can't be represented by a single number (ranges like "2-3").
    var amountText: String?
    /// The unit as written (e.g. "EL", "g", "cups"), or `nil`.
    var unit: String?
    /// The unit this line uses, when it is a known one.
    var knownUnit: KnownIngredientUnit?
    /// The ingredient name, without amount, unit and note.
    var name: String
    /// Additional information, from text after a comma or in parentheses.
    var note: String
    /// A quantity without a number, like "n. B." or "etwas". It's also part of the note.
    var vagueAmount: String? = nil
    /// The same quantity in another unit, as many websites write it: "300g/10½oz", "1 cup (240 ml)", "1 Dose (800 g)".
    /// It's also part of the note. When the line's own unit can't be converted to the product's stock unit, this one may.
    var alternativeQuantity: AlternativeQuantity? = nil
    /// The name before a unit word was taken from its end ("Lorbeerblatt" for "Lorbeer" and "Blatt").
    /// A product with this name is a better match than one for the shortened name.
    var compoundName: String? = nil
}

/// An amount with a known unit that measures, like "240 ml" in "1 cup (240 ml) milk".
nonisolated struct AlternativeQuantity: Equatable, Sendable {
    var amount: Double
    /// The unit as written, e.g. "ml".
    var unit: String
    var knownUnit: KnownIngredientUnit
}

// MARK: - Known units

/// Units that are commonly used on recipe websites, with their spellings in English and German.
/// They are used to recognize the unit of an ingredient line and to find the matching Grocy quantity unit.
nonisolated enum KnownIngredientUnit: String, CaseIterable, Sendable {
    case milligram, gram, kilogram
    case milliliter, centiliter, deciliter, liter
    case teaspoon, tablespoon, cup
    case ounce, pound, fluidOunce
    case pinch, dash, handful
    case piece, clove, bunch, sprig, slice, leaf, stalk
    case can, jar, package, bag, cube, tub, bottle
    case drop, quart, centimeter

    /// `true` for units that measure an amount (weight, volume, spoons, a pinch), `false` for units that count things (pieces, cans, bunches).
    /// "1 Paprikaschote" means one piece, so it can't be stored in a product's measuring unit like grams.
    var isMeasure: Bool {
        switch self {
        case .milligram, .gram, .kilogram, .milliliter, .centiliter, .deciliter, .liter, .teaspoon, .tablespoon, .cup,
            .ounce, .pound, .fluidOunce, .pinch, .dash, .handful, .drop, .quart:
            true
        case .piece, .clove, .bunch, .sprig, .slice, .leaf, .stalk, .can, .jar, .package, .bag, .cube, .tub, .bottle, .centimeter:
            false
        }
    }

    /// Lowercased spellings, without a trailing period.
    var aliases: [String] {
        switch self {
        case .milligram: ["mg", "milligram", "milligrams", "milligramm"]
        case .gram: ["g", "gr", "gram", "grams", "gramm", "gramme"]
        case .kilogram: ["kg", "kilo", "kilogram", "kilograms", "kilogramm"]
        case .milliliter: ["ml", "milliliter", "milliliters", "millilitre", "millilitres"]
        case .centiliter: ["cl", "centiliter", "zentiliter"]
        case .deciliter: ["dl", "deciliter", "deziliter"]
        case .liter: ["l", "ltr", "liter", "liters", "litre", "litres"]
        case .teaspoon: ["tl", "teelöffel", "tsp", "teaspoon", "teaspoons"]
        case .tablespoon: ["el", "essl", "eßl", "esslöffel", "eßlöffel", "tbsp", "tbs", "tablespoon", "tablespoons"]
        case .cup: ["cup", "cups", "tasse", "tassen"]
        case .ounce: ["oz", "ounce", "ounces", "unze", "unzen"]
        case .pound: ["lb", "lbs", "pound", "pounds", "pfund"]
        case .fluidOunce: ["fl oz", "fl. oz", "floz", "fluid ounce", "fluid ounces"]
        case .pinch: ["prise", "prisen", "pr", "pinch", "pinches", "msp", "messerspitze", "messerspitzen"]
        case .dash: ["schuss", "spritzer", "dash", "dashes", "splash"]
        case .handful: ["handvoll", "hand voll", "handful", "handfuls"]
        case .piece: ["stück", "stk", "st", "piece", "pieces", "pc", "pcs", "schote", "schoten", "knolle", "knollen"]
        case .clove: ["zehe", "zehen", "clove", "cloves"]
        case .bunch: ["bund", "bunch", "bunches", "bd"]
        case .sprig: ["zweig", "zweige", "zweiglein", "sprig", "sprigs", "stiel", "stiele"]
        case .slice: ["scheibe", "scheiben", "slice", "slices"]
        case .leaf: ["blatt", "blätter", "leaf", "leaves"]
        case .stalk: ["stange", "stangen", "stalk", "stalks"]
        case .can: ["dose", "dosen", "can", "cans", "tin", "tins"]
        case .jar: ["glas", "gläser", "jar", "jars"]
        case .package: ["pck", "pkg", "pkt", "päckchen", "packung", "packungen", "package", "packages", "packet", "packets", "pack", "paket", "pakete"]
        case .bag: ["beutel", "tüte", "tüten", "bag", "bags"]
        case .cube: ["würfel", "cube", "cubes"]
        case .tub: ["becher", "tub", "tubs"]
        case .bottle: ["flasche", "flaschen", "fl", "bottle", "bottles"]
        case .drop: ["tropfen", "drop", "drops"]
        case .quart: ["quart", "quarts", "qt"]
        case .centimeter: ["cm", "zentimeter", "centimeter", "centimeters", "centimetre", "centimetres"]
        }
    }

    /// Unit words at the end of compound words, like "Paprikaschote" (a piece of paprika) or "Knoblauchzehe" (a clove of garlic).
    /// Longest first, so the plural is found before the singular.
    static let compoundSuffixes: [(suffix: String, unit: KnownIngredientUnit)] = [
        ("schoten", .piece), ("schote", .piece), ("zehen", .clove), ("zehe", .clove), ("stangen", .stalk), ("stange", .stalk),
        ("zweige", .sprig), ("zweig", .sprig), ("blätter", .leaf), ("blatt", .leaf), ("scheiben", .slice), ("scheibe", .slice),
    ]

    /// The UN/CEFACT common codes some websites use in structured ingredients (`unitCode`).
    var unitCodes: [String] {
        switch self {
        case .milligram: ["MGM"]
        case .gram: ["GRM"]
        case .kilogram: ["KGM"]
        case .milliliter: ["MLT"]
        case .centiliter: ["CLT"]
        case .deciliter: ["DLT"]
        case .liter: ["LTR"]
        case .teaspoon: ["G25"]
        case .tablespoon: ["G24"]
        case .cup: ["G21"]
        case .ounce: ["ONZ"]
        case .pound: ["LBR"]
        case .fluidOunce: ["OZA"]
        case .piece: ["H87", "C62", "EA"]
        default: []
        }
    }

    /// Finds the known unit for a spelling like "EL", "Esslöffel", "tbsp." or "GRM".
    static func matching(_ token: String) -> KnownIngredientUnit? {
        let normalized = token.normalizedUnitToken
        guard !normalized.isEmpty else { return nil }
        return allCases.first { unit in
            unit.aliases.contains(normalized) || unit.unitCodes.contains(token.uppercased())
        }
    }
}

// MARK: - Parser

/// Splits ingredient lines like "200 g Butter, weich" into amount, unit, name and note.
nonisolated enum IngredientLineParser {

    /// Parses an ingredient from the JSON-LD parser.
    static func parse(_ ingredient: Ingredient) -> ParsedIngredientLine {
        switch ingredient {
        case .text(let text):
            return parse(text)
        case .structured(let value, let name, let unitCode):
            var line = parse(name)
            line.originalText = ingredient.displayText
            if let amount = parseAmount(value.trimmingCharacters(in: .whitespaces)), amount.consumedAll {
                line.amount = amount.value
                line.amountText = amount.isRange ? value : nil
            }
            if let unitCode, !unitCode.isEmpty {
                line.unit = unitCode
                line.knownUnit = KnownIngredientUnit.matching(unitCode)
            }
            return line
        }
    }

    /// Parses a plain ingredient line.
    static func parse(_ rawText: String) -> ParsedIngredientLine {
        let text = rawText.strippingHTML.collapsingWhitespace
        var line = ParsedIngredientLine(originalText: text, amount: nil, amountText: nil, unit: nil, knownUnit: nil, name: text, note: "")
        var rest = Substring(text)
        var notes: [String] = []

        // Vague quantities like "n. B. Butter" or "etwas Salz" have no amount; they are kept as note
        for word in vagueQuantities {
            if rest.lowercased().hasPrefix(word + " ") {
                let vagueAmount = String(rest.prefix(word.count))
                notes.append(vagueAmount)
                line.vagueAmount = vagueAmount
                rest = rest.dropFirst(word.count).drop(while: { $0.isWhitespace })
                break
            }
        }

        // "etwa 3 EL Milch", "about 2 cups": the approximation is a note, the amount stays
        takeApproximation(from: &rest, into: &notes)

        // Amount
        if let amount = parseAmount(String(rest)) {
            line.amount = amount.value
            if amount.isRange {
                line.amountText = String(rest.prefix(amount.length)).trimmingCharacters(in: .whitespaces)
            }
            rest = rest.dropFirst(amount.length)
        }

        // Unit, either directly after the amount ("200g") or as the next word ("200 g", "2 EL", "1 fl oz"),
        // also after a size ("1 kl. Glas Kapern", "1 small bunch of coriander")
        rest = rest.drop(while: { $0.isWhitespace })
        takePackSize(from: &rest, into: &notes)
        takeSizeWords(from: &rest, into: &notes)
        // "4 gestr. TL Backpulver": a modifier before the unit
        takeUnitModifiers(from: &rest, into: &notes, beforeUnit: true)
        // "300g/10½oz": the slash separates the unit from the other amount (but not "Zehe/n", a plural marker)
        if let match = rest.firstMatch(of: /^(\p{L}+\.?)\/(?=\s*[\d½¼¾⅓⅔⅛])/), KnownIngredientUnit.matching(String(match.output.1)) != nil {
            rest = Substring(String(match.output.1) + " /" + rest.dropFirst(match.output.0.count))
        }
        if let (unitText, length) = leadingUnit(in: rest) {
            line.unit = unitText
            line.knownUnit = KnownIngredientUnit.matching(unitText)
            rest = rest.dropFirst(length)
            // "300g/10½oz flour", "30g / 2 tbsp butter": the same amount in another unit
            line.alternativeQuantity = takeSlashAlternative(from: &rest, into: &notes)
            takeUnitModifiers(from: &rest, into: &notes)
            rest = rest.drop(while: { $0.isWhitespace })
            // "1 cup of flour", "a pinch of salt"
            if rest.lowercased().hasPrefix("of ") {
                rest = rest.dropFirst(3)
            }
            if line.knownUnit?.isMeasure == true {
                // "400 g can chopped tomatoes", "320g pack chicken": the container is a note, the unit stays grams
                takeContainerWord(from: &rest, into: &notes)
            }
            rest = rest.drop(while: { $0.isWhitespace || $0 == "." })
            takeSizeWords(from: &rest, into: &notes)
        }
        rest = rest.drop(while: { $0.isWhitespace || $0 == "." })

        // Name and note: "Zwiebel(n), fein gewürfelt (ca. 100 g)"
        var name = String(rest)
        // Notes of the quantity (sizes, modifiers) come first, then how the ingredient is prepared, then the rest
        let preparationNoteIndex = notes.count
        if let commaIndex = firstIndexOutsideParentheses(of: ",", in: name) {
            notes.append(String(name[name.index(after: commaIndex)...]))
            name = String(name[..<commaIndex])
        }
        name = extractParentheses(from: name, into: &notes)
        name = separatePreparation(from: name, into: &notes, at: preparationNoteIndex)

        line.name = name.collapsingWhitespace
        if line.unit == nil {
            separateCompoundUnit(of: &line)
        }
        // "1 cup (240 ml) milk", "1 Dose Tomaten (800 g)": a measured amount in parentheses
        if line.alternativeQuantity == nil {
            line.alternativeQuantity = text.matches(of: /\(([^()]*)\)/).lazy.compactMap { alternativeQuantity(in: String($0.output.1)) }.first
        }
        line.note = notes.map(\.collapsingWhitespace).filter { !$0.isEmpty }.joined(separator: ", ")
        if line.name.isEmpty {
            // Lines like "1 Prise" without a name
            line.name = line.unit ?? text
        }
        return line
    }

    /// "1 Paprikaschote" is one piece of paprika: the unit word at the end of the name becomes the unit.
    private static func separateCompoundUnit(of line: inout ParsedIngredientLine) {
        var words = line.name.components(separatedBy: " ")
        guard let lastWord = words.last else { return }
        let lowercased = lastWord.lowercased()
        for (suffix, unit) in KnownIngredientUnit.compoundSuffixes where lowercased.hasSuffix(suffix) {
            let stem = String(lastWord.dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            // "Zehe" alone is the unit; "Ei-Scheibe" has a too short stem to be sure
            guard stem.count >= 3 else { return }
            line.compoundName = line.name
            words[words.count - 1] = stem
            line.name = words.joined(separator: " ")
            line.unit = String(lastWord.suffix(suffix.count)).capitalized
            line.knownUnit = unit
            return
        }
    }

    // MARK: Splitting

    /// The words for "and" that join several ingredients in one line, per language (ISO 639-1 code).
    /// Languages that write "and" attached to the next word (Hebrew, Korean) or without spaces (Chinese, Japanese) aren't split.
    private static let conjunctions: [String: [String]] = [
        "ca": ["i"], "cs": ["a"], "da": ["og"], "de": ["und", "sowie"], "el": ["και"], "en": ["and"], "es": ["y", "e"],
        "et": ["ja"], "fi": ["ja"], "fr": ["et"], "hu": ["és"], "it": ["e", "ed"], "lt": ["ir"], "nb": ["og"], "nl": ["en"],
        "no": ["og"], "pl": ["i", "oraz"], "pt": ["e"], "ro": ["și", "şi"], "ru": ["и"], "sk": ["a"], "sl": ["in"], "sv": ["och"],
        "ta": ["மற்றும்"], "tr": ["ve"], "uk": ["і", "й", "та"],
    ]
    /// Symbols that mean "and" in every language.
    private static let conjunctionSymbols = ["&", "+"]

    /// The words that join ingredients in `language`. For an unknown language, the unambiguous words of all languages
    /// (short ones like "e" or "en" also mean other things).
    static func conjunctions(for language: String?) -> Set<String> {
        let words = language.flatMap { conjunctions[$0] } ?? conjunctions.values.flatMap { $0 }.filter { $0.count >= 3 }
        return Set(words + conjunctionSymbols)
    }

    /// The language of a recipe's ingredient lines as an ISO 639-1 code, e.g. "de", or `nil` when it can't be recognized.
    static func language(of lines: [ParsedIngredientLine]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(lines.map(\.originalText).joined(separator: "\n"))
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return String(language.rawValue.prefix(while: { $0 != "-" }))
    }

    /// Splits a line that names several ingredients, like "n. B. Salz und Pfeffer", into one line per ingredient.
    /// A part without its own amount gets the amount and unit of the line, so "2 EL Öl und Essig" becomes "2 EL Öl" and "2 EL Essig".
    /// The note applies to every part. Returns `nil` when the line names only one ingredient.
    static func split(_ line: ParsedIngredientLine, language: String?) -> [ParsedIngredientLine]? {
        let conjunctions = conjunctions(for: language)
        var parts: [String] = [""]
        for word in line.name.components(separatedBy: " ") where !word.isEmpty {
            if conjunctions.contains(word.lowercased()) {
                parts.append("")
            } else {
                parts[parts.count - 1] += parts[parts.count - 1].isEmpty ? word : " " + word
            }
        }
        // "Salz und" or "und Pfeffer" aren't two ingredients
        guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty }) else { return nil }

        // The amount and unit as written, e.g. "n. B. " of "n. B. Salz und Pfeffer"
        let quantityText = line.originalText.range(of: line.name).map { String(line.originalText[..<$0.lowerBound]) } ?? ""

        return parts.map { text in
            var part = parse(text)
            if part.amount == nil, part.unit == nil, part.vagueAmount == nil {
                part.originalText = quantityText + text
                part.amount = line.amount
                part.amountText = line.amountText
                part.unit = line.unit
                part.knownUnit = line.knownUnit
                part.vagueAmount = line.vagueAmount
            } else if part.amount == nil, part.vagueAmount == nil, line.unit == nil {
                // "1 Paprikaschote und Zwiebel": the part's unit comes from its name, the amount from the line
                part.originalText = quantityText + text
                part.amount = line.amount
                part.amountText = line.amountText
                part.vagueAmount = line.vagueAmount
            }
            part.note = [line.note, part.note].filter { !$0.isEmpty }.joined(separator: ", ")
            return part
        }
    }

    /// The first `character` that isn't inside parentheses, so "Speck (durchwachsener, klein geschnittener)" keeps its note together.
    private static func firstIndexOutsideParentheses(of character: Character, in text: String) -> String.Index? {
        var depth = 0
        for index in text.indices {
            switch text[index] {
            case "(": depth += 1
            case ")": depth = max(0, depth - 1)
            case character where depth == 0: return index
            default: break
            }
        }
        return nil
    }

    // MARK: Size, modifiers and preparation

    /// Sizes before the name or unit ("1 große Zwiebel", "2 large eggs", "1 kl. Glas"). They are notes, so the name matches the product.
    /// Not "gr.", which also means grams.
    private static let sizeWords: Set<String> = [
        "kl", "klein", "kleine", "kleiner", "kleines", "kleinen", "groß", "große", "großer", "großes", "großen", "gross", "grosse",
        "mittelgroß", "mittelgroße", "mittelgroßer", "mittelgroßes", "mittelgroßen", "m.-große", "m.-großer", "m.-großes", "m.-großen",
        "mittlere", "mittlerer", "mittleres", "mittleren", "small", "medium", "large", "big", "extra-large", "medium-sized", "large-sized",
    ]

    private static func takeSizeWords(from rest: inout Substring, into notes: inout [String]) {
        while let word = rest.split(separator: " ", maxSplits: 1).first, rest.count > word.count {
            let token = word.lowercased().trimmingTrailingPeriod.trimmingCharacters(in: CharacterSet(charactersIn: ","))
            guard sizeWords.contains(token) else { return }
            notes.append(String(word).trimmingCharacters(in: CharacterSet(charactersIn: ",")))
            rest = rest.dropFirst(word.count).drop(while: { $0.isWhitespace })
        }
    }

    /// How full the spoon is, after the unit and a comma: "1 EL, gehäuft Zucker", "2 TL, gestr. Backpulver" (Chefkoch).
    private static let unitModifiers = [
        "leicht gehäuft", "gut gehäuft", "gehäuft", "gehäufte", "gehäufter", "gestr.", "gestrichen", "gestrichene", "gestrichener",
        "knapp", "knappe", "knapper", "voll", "volle", "voller", "heaped", "heaping", "level", "rounded", "scant", "generous",
    ]

    private static func takeUnitModifiers(from rest: inout Substring, into notes: inout [String], beforeUnit: Bool = false) {
        var text = rest.drop(while: { $0.isWhitespace })
        if beforeUnit {
            // Only when a unit follows: "4 gestr. TL Backpulver", "2 heaped tbsp flour", but not "1 voll reife Banane"
            let lowercased = text.lowercased()
            guard let modifier = unitModifiers.first(where: { lowercased.hasPrefix($0 + " ") }) else { return }
            let afterModifier = text.dropFirst(modifier.count).drop(while: { $0.isWhitespace })
            guard let (unitText, _) = leadingUnit(in: afterModifier), KnownIngredientUnit.matching(unitText) != nil else { return }
            notes.append(String(text.prefix(modifier.count)))
            rest = afterModifier
            return
        }
        let hasComma = text.first == ","
        if hasComma {
            text = text.dropFirst().drop(while: { $0.isWhitespace })
        }
        let lowercased = text.lowercased()
        if let modifier = unitModifiers.first(where: { lowercased.hasPrefix($0 + " ") }) {
            notes.append(String(text.prefix(modifier.count)))
            rest = text.dropFirst(modifier.count)
        } else if hasComma {
            rest = text
        }
    }

    /// Words that make an amount approximate. They are kept as note.
    private static let approximations = ["ca.", "ca", "circa", "etwa", "ungefähr", "rund", "about", "approx.", "approx", "approximately", "around", "roughly"]

    private static func takeApproximation(from rest: inout Substring, into notes: inout [String]) {
        let lowercased = rest.lowercased()
        for word in approximations where lowercased.hasPrefix(word + " ") {
            let afterWord = rest.dropFirst(word.count).drop(while: { $0.isWhitespace })
            // Only before a number: "etwa 3 EL", not "about" as part of a name
            guard parseAmount(String(afterWord)) != nil else { return }
            notes.append(String(rest.prefix(word.count)))
            rest = afterWord
            return
        }
    }

    /// The same amount in another unit after a slash: "300g/10½oz", "30g / 2 tbsp", "85ml/3fl oz". It's moved into the notes.
    private static func takeSlashAlternative(from rest: inout Substring, into notes: inout [String]) -> AlternativeQuantity? {
        let text = rest.drop(while: { $0.isWhitespace })
        guard text.first == "/" else { return nil }
        let afterSlash = text.dropFirst().drop(while: { $0.isWhitespace })
        guard let amount = parseAmount(String(afterSlash)) else { return nil }
        let afterAmount = afterSlash.dropFirst(amount.length).drop(while: { $0.isWhitespace })
        guard let (unitText, length) = leadingUnit(in: afterAmount), let knownUnit = KnownIngredientUnit.matching(unitText) else { return nil }
        let quantityText = afterSlash.prefix(afterSlash.distance(from: afterSlash.startIndex, to: afterAmount.startIndex) + length)
        notes.append(String(quantityText).collapsingWhitespace)
        rest = afterAmount.dropFirst(length)
        return knownUnit.isMeasure ? AlternativeQuantity(amount: amount.value, unit: unitText, knownUnit: knownUnit) : nil
    }

    /// A measured amount like "240 ml", "ca. 100 g" or "800 g Inhalt", as written in parentheses.
    static func alternativeQuantity(in text: String) -> AlternativeQuantity? {
        var rest = Substring(text.collapsingWhitespace)
        var ignoredNotes: [String] = []
        takeApproximation(from: &rest, into: &ignoredNotes)
        guard let amount = parseAmount(String(rest)), !amount.isRange else { return nil }
        let afterAmount = rest.dropFirst(amount.length).drop(while: { $0.isWhitespace })
        let words = afterAmount.split(separator: " ")
        guard let unitWord = words.first, let knownUnit = KnownIngredientUnit.matching(String(unitWord)), knownUnit.isMeasure else { return nil }
        // At most a word like "Inhalt" or "Abtropfgewicht" after the unit, not another ingredient ("1/3 cup + 1 tbsp")
        let trailing = words.dropFirst().map { $0.lowercased() }
        guard trailing.allSatisfy({ ["inhalt", "abtropfgewicht", "füllmenge", "each", "jeweils", "total", "insgesamt"].contains($0) }) else { return nil }
        return AlternativeQuantity(amount: amount.value, unit: String(unitWord).trimmingTrailingPeriod, knownUnit: knownUnit)
    }

    /// The size of each package in "3 x 400g cans chopped tomatoes": a note, so the line counts three cans.
    private static func takePackSize(from rest: inout Substring, into notes: inout [String]) {
        let text = String(rest)
        guard let match = text.firstMatch(of: /^[x×]\s*(\d+(?:[.,]\d+)?\s*[\p{L}]+)\s+/.ignoresCase()) else { return }
        notes.append(String(match.output.1))
        rest = rest.dropFirst(match.output.0.count)
    }

    /// Containers after a measured amount, like "400 g can" or "320g pack".
    private static let containerWords: Set<String> = ["can", "tin", "pack", "packet", "jar", "block", "bag", "tub", "dose", "glas", "packung", "becher"]

    private static func takeContainerWord(from rest: inout Substring, into notes: inout [String]) {
        let text = rest.drop(while: { $0.isWhitespace })
        guard let word = text.split(separator: " ", maxSplits: 1).first, text.count > word.count,
            containerWords.contains(word.lowercased())
        else { return }
        notes.append(String(word))
        rest = text.dropFirst(word.count)
    }

    /// Words that start how an ingredient is prepared or used, written after its name without a comma, as on BBC Good Food:
    /// "1 large onion chopped", "6 chicken thighs boneless and skinless", "oil for deep frying".
    private static let preparationWords: Set<String> = [
        "chopped", "sliced", "diced", "minced", "grated", "crushed", "peeled", "deseeded", "seeded", "trimmed", "halved",
        "quartered", "cubed", "shredded", "torn", "toasted", "softened", "melted", "beaten", "drained", "rinsed", "boneless",
        "skinless", "zested", "juiced", "cored", "pitted", "finely", "thinly", "roughly", "coarsely", "freshly", "cut", "plus",
        "for", "to", "divided", "optional", "at", "lightly", "well", "squeezed", "washed", "julienned", "mashed", "sifted",
        "room-temperature", "warmed", "chilled", "frozen", "defrosted", "thawed",
    ]

    private static let conjunctionWords: Set<String> = ["and", "or", "und", "oder"]

    /// Moves a preparation that follows the name into the notes: "red pepper deseeded and thinly sliced" → "red pepper".
    /// The first word is always kept, so names like "frozen peas" or "cut green beans" stay as they are.
    private static func separatePreparation(from name: String, into notes: inout [String], at noteIndex: Int) -> String {
        var words = name.split(separator: " ")
        var insertIndex = noteIndex
        // "skinless and boneless chicken breast": preparations joined before the name are a note, too
        let leading = words.prefix(while: { preparationWords.contains($0.lowercased()) || conjunctionWords.contains($0.lowercased()) })
        if leading.contains(where: { conjunctionWords.contains($0.lowercased()) }), leading.count < words.count,
            let last = leading.last, !conjunctionWords.contains(last.lowercased())
        {
            notes.insert(leading.joined(separator: " "), at: insertIndex)
            insertIndex += 1
            words.removeFirst(leading.count)
        }
        guard words.count > 1,
            let index = words.indices.dropFirst().first(where: { preparationWords.contains(words[$0].lowercased()) })
        else { return words.joined(separator: " ") }
        notes.insert(words[index...].joined(separator: " "), at: insertIndex)
        return words[..<index].joined(separator: " ")
    }

    /// Words that stand for an amount without a number, longest first.
    private static let vagueQuantities = [
        "nach belieben", "nach geschmack", "nach bedarf", "n. b.", "n.b.", "evtl.", "eventuell", "etwas", "einige", "wenig",
        "to taste", "a little", "a pinch of", "some",
    ]

    // MARK: Amount

    struct ParsedAmount {
        let value: Double
        let isRange: Bool
        /// Number of characters used from the start of the text.
        let length: Int
        var consumedAll: Bool = false
    }

    private static let unicodeFractions: [Character: Double] = [
        "½": 0.5, "⅓": 1.0 / 3.0, "⅔": 2.0 / 3.0, "¼": 0.25, "¾": 0.75,
        "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8, "⅙": 1.0 / 6.0, "⅚": 5.0 / 6.0,
        "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
    ]

    /// Reads a number at the start of `text`: "2", "1,5", "1.5", "1/2", "1 1/2", "1½", "½", or a range "2-3" / "2 bis 3" / "2 to 3".
    static func parseAmount(_ text: String) -> ParsedAmount? {
        let characters = Array(text)
        var index = 0

        func skipSpaces() {
            while index < characters.count, characters[index] == " " { index += 1 }
        }

        func readNumber() -> Double? {
            let start = index
            var digits = ""
            while index < characters.count, characters[index].isASCII, characters[index].isNumber || characters[index] == "," || characters[index] == "." {
                digits.append(characters[index])
                index += 1
            }
            // A trailing separator belongs to the sentence ("2.") and not to the number
            while let last = digits.last, last == "," || last == "." {
                digits.removeLast()
                index -= 1
            }
            var value: Double? = digits.isEmpty ? nil : Double(digits.replacingOccurrences(of: ",", with: "."))

            // Fraction: "1/2" or "1⁄2"
            if let numerator = value, index < characters.count, characters[index] == "/" || characters[index] == "⁄" {
                let fractionStart = index
                index += 1
                var denominatorDigits = ""
                while index < characters.count, characters[index].isASCII, characters[index].isNumber {
                    denominatorDigits.append(characters[index])
                    index += 1
                }
                if let denominator = Double(denominatorDigits), denominator > 0 {
                    value = numerator / denominator
                } else {
                    index = fractionStart
                }
            }

            // Unicode fraction, alone ("½") or after a whole number ("1½" / "1 ½")
            let beforeFraction = index
            if value != nil { skipSpaces() }
            if index < characters.count, let fraction = unicodeFractions[characters[index]] {
                value = (value ?? 0) + fraction
                index += 1
            } else {
                index = beforeFraction
            }

            // Mixed number: "1 1/2"
            if let whole = value, whole == whole.rounded(), index < characters.count, characters[index] == " " {
                let mixedStart = index
                skipSpaces()
                var numeratorDigits = ""
                while index < characters.count, characters[index].isASCII, characters[index].isNumber {
                    numeratorDigits.append(characters[index])
                    index += 1
                }
                if !numeratorDigits.isEmpty, index < characters.count, characters[index] == "/" || characters[index] == "⁄" {
                    index += 1
                    var denominatorDigits = ""
                    while index < characters.count, characters[index].isASCII, characters[index].isNumber {
                        denominatorDigits.append(characters[index])
                        index += 1
                    }
                    if let numerator = Double(numeratorDigits), let denominator = Double(denominatorDigits), denominator > 0 {
                        value = whole + numerator / denominator
                    } else {
                        index = mixedStart
                    }
                } else {
                    index = mixedStart
                }
            }

            if value == nil { index = start }
            return value
        }

        guard let first = readNumber() else { return nil }
        var result = ParsedAmount(value: first, isRange: false, length: index)

        // Range: "2-3", "2 – 3", "2 bis 3", "2 to 3", "2 or 3"
        let afterFirst = index
        skipSpaces()
        var hasSeparator = false
        if index < characters.count, "-–—".contains(characters[index]) {
            index += 1
            hasSeparator = true
        } else {
            for word in ["bis ", "to ", "or ", "oder "] {
                let candidate = String(characters[index..<min(characters.count, index + word.count)]).lowercased()
                if candidate == word {
                    index += word.count
                    hasSeparator = true
                    break
                }
            }
        }
        if hasSeparator {
            skipSpaces()
            if let second = readNumber(), second >= first {
                result = ParsedAmount(value: second, isRange: true, length: index)
            } else {
                index = afterFirst
            }
        } else {
            index = afterFirst
        }

        result.consumedAll = result.length == characters.count
        return result
    }

    // MARK: Unit

    /// Finds a unit at the start of `text`. Known units are always recognized;
    /// an unknown word is only taken as a unit when it is followed by more text and ends with a period ("Pck.").
    private static func leadingUnit(in text: Substring) -> (String, Int)? {
        let words = text.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard let firstWord = words.first else { return nil }

        // Two-word units like "fl oz" or "Hand voll"
        if words.count >= 2 {
            let twoWords = "\(firstWord) \(words[1])"
            if KnownIngredientUnit.matching(twoWords) != nil, words.count > 2 {
                return (twoWords.trimmingTrailingPeriod, text.distance(from: text.startIndex, to: words[1].endIndex))
            }
        }

        let hasMoreText = words.count > 1
        // "1 EL, gehäuft Zucker": the comma belongs to the modifier after the unit
        let unitWord = hasMoreText && firstWord.hasSuffix(",") ? firstWord.dropLast() : firstWord
        let length = text.distance(from: text.startIndex, to: unitWord.endIndex)

        if KnownIngredientUnit.matching(String(unitWord)) != nil {
            return (String(unitWord).trimmingTrailingPeriod, length)
        }
        if hasMoreText, unitWord.hasSuffix("."), unitWord.count > 1 {
            return (String(unitWord).trimmingTrailingPeriod, length)
        }
        return nil
    }

    // MARK: Note

    /// Moves text in parentheses into `notes`. Short plural markers like "Zwiebel(n)" or "egg(s)" are removed.
    private static func extractParentheses(from text: String, into notes: inout [String]) -> String {
        var result = ""
        var depth = 0
        var current = ""
        for character in text {
            if character == "(" {
                depth += 1
                if depth == 1 {
                    current = ""
                    continue
                }
            } else if character == ")", depth > 0 {
                depth -= 1
                if depth == 0 {
                    let content = current.trimmingCharacters(in: .whitespaces)
                    if content.count > 2 { notes.append(content) }
                    continue
                }
            }
            if depth > 0 { current.append(character) } else { result.append(character) }
        }
        return result
    }
}

// MARK: - String helpers

nonisolated extension String {
    /// Lowercased and without a trailing period, for comparing unit spellings ("Pck." == "pck").
    /// Plural markers like "Zehe/n", "Dose(n)" or "cup(s)" are removed.
    var normalizedUnitToken: String {
        trimmingCharacters(in: .whitespaces).lowercased().trimmingTrailingPeriod.removingPluralMarker
    }

    /// Removes German and English plural markers at the end: "Zwiebel(n)" → "Zwiebel", "Zehe/n" → "Zehe", "egg(s)" → "egg".
    var removingPluralMarker: String {
        replacingOccurrences(of: "(\\((n|en|e|er|s|es)\\)|/(n|en|e|er|s|es))$", with: "", options: [.regularExpression, .caseInsensitive])
    }

    var trimmingTrailingPeriod: String {
        var result = self
        while result.hasSuffix(".") { result.removeLast() }
        return result
    }

    /// Replaces runs of whitespace with a single space and trims the ends.
    var collapsingWhitespace: String {
        split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Removes HTML tags and decodes the most common HTML entities.
    var strippingHTML: String {
        var text = replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return text.decodingHTMLEntities
    }

    var decodingHTMLEntities: String {
        guard contains("&") else { return self }
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&#39;": "'",
            "&nbsp;": " ", "&frac12;": "½", "&frac14;": "¼", "&frac34;": "¾", "&ndash;": "–", "&mdash;": "—",
            "&auml;": "ä", "&ouml;": "ö", "&uuml;": "ü", "&Auml;": "Ä", "&Ouml;": "Ö", "&Uuml;": "Ü", "&szlig;": "ß",
            "&deg;": "°", "&hellip;": "…",
        ]
        var text = self
        for (entity, replacement) in named {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        // Numeric entities: &#8211; and &#x2013;
        guard let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return text }
        let nsText = text as NSString
        var result = ""
        var lastEnd = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            result += nsText.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            let isHex = nsText.substring(with: match.range(at: 1)) == "x"
            let number = nsText.substring(with: match.range(at: 2))
            if let code = UInt32(number, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                result.append(Character(scalar))
            } else {
                result += nsText.substring(with: match.range)
            }
            lastEnd = match.range.location + match.range.length
        }
        result += nsText.substring(from: lastEnd)
        return result
    }
}
