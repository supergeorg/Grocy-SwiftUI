//
//  IngredientVocabulary.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation

/// Words of recipe ingredients that the product matching knows, in German and English:
/// descriptive words, synonyms, parts of a product and things that aren't products.
///
/// The lists are written as words; they are normalized and stemmed like the names they're compared with.
enum IngredientVocabulary {
    // MARK: - Descriptive words

    /// Words that describe how an ingredient is prepared or which size it has, but not which product it is:
    /// "gehackte Mandeln" are "Mandeln", "2 large eggs" are "Eggs".
    /// Words that make another product ("getrocknet", "dried", colors like "rot") aren't in the list.
    static let descriptivePhrases: [[String]] = stemmedPhrases([
        // German
        "frisch", "frisch gemahlen", "frisch gerieben", "gehackt", "grob gehackt", "fein gehackt", "gerieben", "gemahlen", "geschält",
        "gewürfelt", "geschnitten", "halbiert", "geviertelt", "zerlassen", "geschmolzen", "weich", "zimmerwarm", "kalt", "warm",
        "lauwarm", "glatt", "kraus", "süß", "durchwachsen", "fein", "grob", "klein", "groß", "mittelgroß", "mittel", "reif",
        "unbehandelt", "bio", "gekocht", "roh", "ganz", "abgerieben", "geputzt", "gewaschen", "entsteint", "ungesalzen",
        // English
        "fresh", "freshly", "freshly ground", "ground", "chopped", "finely", "roughly", "coarsely", "minced", "diced", "sliced",
        "grated", "shredded", "large", "small", "medium", "unsalted", "whole", "ripe", "free range", "organic", "extra virgin",
        "virgin", "plain", "granulated", "softened", "melted", "peeled", "boneless", "skinless", "raw", "cold", "warm", "lukewarm",
        "room temperature", "pure", "cooked", "beaten", "lightly", "thinly", "good quality", "halved", "quartered",
    ])

    // MARK: - Synonyms

    /// Names of the same product. The first name of a group stands for the group,
    /// and a name is only in one group (so German and English names of a product share one).
    /// so "Möhren" find a product named "Karotten", and "scallions" one named "Spring onions".
    static let synonymGroups: [[String]] = [
        // German
        ["Karotte", "Möhre", "Mohrrübe", "Gelbe Rübe", "Rüebli"],
        ["Lauch", "Porree"],
        ["Frühlingszwiebel", "Lauchzwiebel", "Frühlingslauch", "Jungzwiebel"],
        ["Puderzucker", "Staubzucker"],
        ["Semmelbrösel", "Paniermehl", "Semmelmehl", "Brösel"],
        ["Muskatnuss", "Muskat"],
        ["Speck", "Bacon", "Frühstücksspeck", "Streaky bacon"],
        ["Brötchen", "Semmel", "Schrippe", "Weckerl", "Wecken", "Rundstück"],
        ["Sahne", "Schlagsahne", "Schlagrahm", "Obers", "Schlagobers"],
        ["Quark", "Topfen"],
        ["Tomate", "Paradeiser"],
        ["Kartoffel", "Erdapfel", "Grumbeere"],
        ["Champignon", "Egerling"],
        ["Hackfleisch", "Faschiertes", "Hack"],
        ["Rinderbrühe", "Rinderfond", "Rinderbouillon", "Fleischbrühe", "Rindsuppe"],
        ["Gemüsebrühe", "Gemüsefond", "Gemüsebouillon"],
        ["Hühnerbrühe", "Hühnerfond", "Geflügelbrühe", "Geflügelfond", "Hühnerbouillon", "Hühnersuppe"],
        ["Eigelb", "Eidotter", "Dotter"],
        ["Eiweiß", "Eiklar"],
        ["Speisestärke", "Maisstärke", "Stärke"],
        ["Natron", "Backsoda", "Kaiser Natron"],
        ["Johannisbeere", "Ribisel"],
        ["Pfifferling", "Eierschwammerl"],
        ["Blumenkohl", "Karfiol"],
        ["Rosenkohl", "Kohlsprossen"],
        ["Hähnchen", "Hühnchen", "Huhn"],
        ["Hähnchenbrust", "Hühnerbrust", "Hähnchenbrustfilet", "Hühnerbrustfilet"],
        ["Rote Bete", "Rote Beete", "Rote Rübe", "Rande"],
        ["Mais", "Zuckermais"],
        // English
        ["Spring onion", "Scallion", "Green onion"],
        ["Coriander", "Cilantro"],
        ["Eggplant", "Aubergine", "Melanzani"],
        ["Zucchini", "Zucchetti", "Courgette"],
        ["Bell pepper", "Capsicum", "Sweet pepper"],
        ["Heavy cream", "Double cream", "Whipping cream", "Heavy whipping cream"],
        ["Powdered sugar", "Icing sugar", "Confectioners sugar", "Confectioner's sugar"],
        ["Cornstarch", "Cornflour", "Corn starch"],
        ["Baking soda", "Bicarbonate of soda", "Bicarb soda", "Sodium bicarbonate"],
        ["Ground beef", "Minced beef", "Beef mince"],
        ["Shrimp", "Prawn"],
        ["Chickpea", "Garbanzo bean"],
        ["Arugula", "Rocket"],
        ["Flour", "All purpose flour", "Plain flour", "All-purpose flour"],
        ["Breadcrumbs", "Bread crumbs", "Panko"],
        ["Chicken stock", "Chicken broth"],
        ["Beef stock", "Beef broth"],
        ["Vegetable stock", "Vegetable broth"],
        ["Canola oil", "Rapeseed oil"],
        ["Chili flakes", "Red pepper flakes", "Crushed red pepper", "Chilli flakes"],
        ["Tomato paste", "Tomato puree", "Tomato purée"],
        ["Tomato sauce", "Passata"],
        ["Canned tomatoes", "Tinned tomatoes"],
        ["Chili pepper", "Chilischote", "Chili", "Chilli", "Chile", "Peperoni"],
        ["Sausage", "Banger"],
    ]

    /// The synonyms as stemmed phrases, each with the stems of its group's first name, longest first.
    static let synonymPhrases: [(phrase: [String], canonical: [String])] = {
        var phrases: [(phrase: [String], canonical: [String])] = []
        for group in synonymGroups {
            let stemmed = stemmedPhrases(group)
            guard let canonical = stemmed.first else { continue }
            for phrase in stemmed.dropFirst() where phrase != canonical {
                phrases.append((phrase, canonical))
            }
        }
        return phrases.sorted { $0.phrase.count > $1.phrase.count }
    }()

    // MARK: - Parts of a product

    /// Ends of compound words that name a part or a portion of a product, so the compound is the product:
    /// "Knoblauchzehe" is "Knoblauch", "Lorbeerblätter" are "Lorbeer".
    static let unitParts: Set<String> = stemmedWords(["zehe", "zehen", "blatt", "blätter", "stange", "stangen", "schote", "schoten", "knolle", "knollen"])

    /// Ends of compound words that name something made from a product, which is likely, but not certainly, the product:
    /// "Lachsfilet" is likely "Lachs", "Zitronensaft" likely "Zitronen".
    static let likelyParts: Set<String> = stemmedWords([
        "filet", "filets", "saft", "schale", "abrieb", "körner", "gelb", "weiß", "klar", "würfel", "scheiben", "ringe", "streifen", "stücke",
    ])

    // MARK: - Not products

    /// Things in ingredient lists that aren't products to keep in stock: water, cling film, kitchen tools.
    static let nonProducts: Set<[String]> = Set(
        stemmedPhrases([
            "Wasser", "Leitungswasser", "Eiswasser", "Salzwasser", "Fett", "Klarsichtfolie", "Frischhaltefolie", "Backpapier", "Alufolie",
            "Aluminiumfolie", "Nudelmaschine", "Küchengarn", "Holzspieße", "Spieße", "Schaschlikspieße", "Zahnstocher", "Eiswürfel",
            "Water", "Tap water", "Ice water", "Cling film", "Plastic wrap", "Parchment paper", "Baking paper", "Aluminum foil",
            "Aluminium foil", "Kitchen twine", "Skewers", "Toothpicks", "Ice", "Ice cubes", "Cooking spray",
        ])
    )

    /// What an ingredient is for, which doesn't name a product: "Fett für die Form", "flour for dusting".
    static let purposePhrases: [[String]] = stemmedPhrases([
        "für die Form", "für das Blech", "für die Arbeitsfläche", "zum Einfetten", "zum Bestäuben", "zum Bestreuen", "zum Braten",
        "zum Servieren", "zum Garnieren", "zum Kochen", "for greasing", "for the pan", "for dusting", "for serving", "for garnish",
        "for frying", "to serve", "to garnish", "kochend", "heiß", "boiling", "hot",
    ])

    // MARK: - Helpers

    static func stemmedWords(_ words: [String]) -> Set<String> {
        Set(words.map { RecipeImportMapper.stem(RecipeImportMapper.normalizedName($0)) })
    }

    static func stemmedPhrases(_ phrases: [String]) -> [[String]] {
        phrases.map { phrase in
            RecipeImportMapper.normalizedName(phrase).split(separator: " ").map { RecipeImportMapper.stem(String($0)) }
        }
        .filter { !$0.isEmpty }
    }

    /// Stems with the synonyms replaced by the first name of their group.
    static func canonicalizingSynonyms(_ stems: [String]) -> [String] {
        var result = stems
        for (phrase, canonical) in synonymPhrases {
            result = replacing(phrase, with: canonical, in: result)
        }
        return result
    }

    /// Stems without the phrases, e.g. without descriptive words.
    static func removing(_ phrases: [[String]], from stems: [String]) -> (remaining: [String], removed: [String]) {
        var remaining = stems
        var removed: [String] = []
        for phrase in phrases.sorted(by: { $0.count > $1.count }) {
            while let range = range(of: phrase, in: remaining) {
                removed.append(contentsOf: remaining[range])
                remaining.removeSubrange(range)
            }
        }
        return (remaining, removed)
    }

    private static func replacing(_ phrase: [String], with replacement: [String], in stems: [String]) -> [String] {
        var result = stems
        var searchStart = 0
        while let range = range(of: phrase, in: result, from: searchStart) {
            result.replaceSubrange(range, with: replacement)
            searchStart = range.lowerBound + replacement.count
        }
        return result
    }

    private static func range(of phrase: [String], in stems: [String], from start: Int = 0) -> Range<Int>? {
        guard !phrase.isEmpty, stems.count >= phrase.count, start <= stems.count - phrase.count else { return nil }
        for index in start...(stems.count - phrase.count) where Array(stems[index..<(index + phrase.count)]) == phrase {
            return index..<(index + phrase.count)
        }
        return nil
    }
}
