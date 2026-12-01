//
//  IngredientUnitSpellings.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation

/// How the units of recipes are written in each language the app knows.
///
/// Units that measure (grams, liters, spoons, cups) come from the system's localized unit names (CLDR, through
/// `MeasurementFormatter`), so they are known in every language without a list. Units that count (a pinch, a clove,
/// a bunch) and abbreviations the system doesn't know ("EL", "c. à s.") come from the String Catalog `IngredientUnits`,
/// which is translated like the app's other strings.
nonisolated enum IngredientUnitSpellings {
    /// The language of the recipe that is being parsed (ISO 639-1), set by `IngredientLineParser.parse(_:language:)`.
    /// Units are then looked up in that language and in English; without it, in every language.
    @TaskLocal static var recipeLanguage: String?

    /// The spellings of the units in one language.
    struct Table: Sendable {
        /// Normalized spelling → unit. When several units have the same spelling, the first in `KnownIngredientUnit.allCases` wins.
        var unitsBySpelling: [String: KnownIngredientUnit] = [:]
        /// The normalized spellings of each unit.
        var spellings: [KnownIngredientUnit: Set<String>] = [:]
        /// The name and plural name of each unit, for a new quantity unit.
        var names: [KnownIngredientUnit: (singular: String, plural: String)] = [:]
        /// The words between a unit and the ingredient, like "of" or "de", lowercased, longest first.
        var connectors: [String] = []
    }

    /// The languages with spellings: English and German first, then the app's other localizations.
    static let languages: [String] = {
        let localizations = Bundle.main.localizations.filter { $0 != "Base" }.map(languageCode(of:))
        var result: [String] = []
        for language in ["en", "de"] + localizations where !result.contains(language) {
            result.append(language)
        }
        return result
    }()

    /// The tables of all languages, built once.
    static let tables: [String: Table] = Dictionary(uniqueKeysWithValues: languages.map { ($0, makeTable(for: $0)) })

    /// The languages to look up units in: the recipe's language and English, or every language when it isn't known.
    static var lookupLanguages: [String] {
        guard let recipeLanguage else { return languages }
        return recipeLanguage == "en" ? ["en"] : [recipeLanguage, "en"]
    }

    /// The unit for a spelling, in `languages` (default: `lookupLanguages`).
    static func unit(for spelling: String, languages: [String]? = nil) -> KnownIngredientUnit? {
        let normalized = spelling.normalizedUnitToken
        guard !normalized.isEmpty else { return nil }
        for language in languages ?? lookupLanguages {
            if let unit = tables[language]?.unitsBySpelling[normalized] {
                return unit
            }
        }
        return nil
    }

    /// The normalized spellings of a unit in every language, for finding a household's quantity unit by its name.
    static func allSpellings(of unit: KnownIngredientUnit) -> Set<String> {
        tables.values.reduce(into: Set<String>()) { result, table in
            result.formUnion(table.spellings[unit] ?? [])
        }
    }

    /// The languages a spelling of a unit belongs to ("EL": German and Dutch; "g": almost all).
    static func languages(ofSpelling spelling: String, unit: KnownIngredientUnit) -> [String] {
        let normalized = spelling.normalizedUnitToken
        return languages.filter { tables[$0]?.spellings[unit]?.contains(normalized) == true }
    }

    /// The words between a unit and the ingredient in the recipe's language ("of", "de", "di"), longest first.
    static var connectors: [String] {
        let words = lookupLanguages.flatMap { tables[$0]?.connectors ?? [] }
        return Array(Set(words)).sorted { $0.count > $1.count }
    }

    /// "fr-FR" → "fr".
    static func languageCode(of identifier: String) -> String {
        String(identifier.prefix(while: { $0 != "-" && $0 != "_" })).lowercased()
    }

    // MARK: - Building

    private static func makeTable(for language: String) -> Table {
        var table = Table()
        for unit in KnownIngredientUnit.allCases {
            let catalogSpellings = catalogValue(for: unit.rawValue, language: language)
            var spellings = catalogSpellings
            if let dimension = unit.dimension {
                let systemNames = systemSpellings(of: dimension, language: language)
                spellings += systemNames.spellings
                if let names = systemNames.names {
                    table.names[unit] = names
                }
            } else if catalogSpellings.count >= 2 {
                table.names[unit] = (catalogSpellings[0], catalogSpellings[1])
            } else if let name = catalogSpellings.first {
                table.names[unit] = (name, name)
            }
            let normalized = Set(spellings.map(\.normalizedUnitToken).filter { !$0.isEmpty })
            table.spellings[unit] = normalized
            for spelling in normalized where table.unitsBySpelling[spelling] == nil {
                table.unitsBySpelling[spelling] = unit
            }
        }
        table.connectors = catalogValue(for: "of", language: language).map { $0.lowercased() }.sorted { $0.count > $1.count }
        return table
    }

    /// The spellings in the String Catalog `IngredientUnits` for one language, or none when it has no translation.
    /// A language may have several localizations ("en" and "en-GB"); the first with a translation is used.
    private static func catalogValue(for key: String, language: String) -> [String] {
        let bundle = Bundle.main
        let localizations = bundle.localizations.filter { $0 != "Base" && languageCode(of: $0) == language }.sorted { $0.count < $1.count }
        for localization in localizations {
            guard let path = bundle.path(forResource: localization, ofType: "lproj"), let languageBundle = Bundle(path: path) else { continue }
            // A missing translation comes back as the key
            let missing = "\u{1}"
            let value = languageBundle.localizedString(forKey: key, value: missing, table: "IngredientUnits")
            guard value != missing, !value.isEmpty else { continue }
            return value.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    /// The system's names of a unit in one language, short and long, singular and plural ("EL", "Esslöffel"; "c. à s.", "cuillère à soupe"),
    /// and the long names as the name and plural name of a new quantity unit.
    /// One- and two-letter abbreviations are left out, as they are too likely to be ordinary words in another language;
    /// the catalog lists the ones that are units.
    private static func systemSpellings(of dimension: Dimension, language: String) -> (spellings: [String], names: (singular: String, plural: String)?) {
        let locale = Locale(identifier: language)
        func formatted(_ value: Double, style: Formatter.UnitStyle) -> String {
            let formatter = MeasurementFormatter()
            formatter.locale = locale
            formatter.unitStyle = style
            formatter.unitOptions = .providedUnit
            let text = formatter.string(from: Measurement(value: value, unit: dimension))
            // The number is at one end: "2 Esslöffel", "2 cuillères à soupe"
            return text.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.,").union(.whitespaces))
        }
        var spellings: [String] = []
        for style in [Formatter.UnitStyle.short, .medium, .long] {
            for value in [1.0, 2.0, 5.0] {
                let spelling = formatted(value, style: style)
                if spelling.count >= 3, !spellings.contains(spelling) {
                    spellings.append(spelling)
                }
            }
        }
        let singular = formatted(1, style: .long)
        let plural = formatted(2, style: .long)
        guard !singular.isEmpty else { return (spellings, nil) }
        return (spellings, (singular.capitalizedFirstLetter, plural.capitalizedFirstLetter))
    }
}

extension KnownIngredientUnit {
    /// The system's unit for units that measure, whose names the system knows in every language.
    nonisolated var dimension: Dimension? {
        switch self {
        case .milligram: UnitMass.milligrams
        case .gram: UnitMass.grams
        case .kilogram: UnitMass.kilograms
        case .milliliter: UnitVolume.milliliters
        case .centiliter: UnitVolume.centiliters
        case .deciliter: UnitVolume.deciliters
        case .liter: UnitVolume.liters
        case .teaspoon: UnitVolume.teaspoons
        case .tablespoon: UnitVolume.tablespoons
        case .cup: UnitVolume.cups
        case .ounce: UnitMass.ounces
        case .pound: UnitMass.pounds
        case .fluidOunce: UnitVolume.fluidOunces
        case .quart: UnitVolume.quarts
        case .centimeter: UnitLength.centimeters
        default: nil
        }
    }

    /// The name and plural name of the unit in a language (ISO 639-1), in English when the language has none.
    nonisolated func names(in language: String) -> (singular: String, plural: String) {
        IngredientUnitSpellings.tables[language]?.names[self] ?? IngredientUnitSpellings.tables["en"]?.names[self]
            ?? (rawValue.capitalizedFirstLetter, rawValue.capitalizedFirstLetter)
    }
}

extension String {
    nonisolated var capitalizedFirstLetter: String {
        prefix(1).uppercased() + dropFirst()
    }
}
