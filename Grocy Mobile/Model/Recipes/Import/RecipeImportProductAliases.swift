//
//  RecipeImportProductAliases.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import Foundation

/// The products the person chose for ingredients of imported recipes, so the next import finds them:
/// after "Möhren" was linked to "Karotten" once, "Möhren" match "Karotten" exactly.
/// Stored on the device, by normalized names, as product IDs differ between servers.
enum RecipeImportProductAliases {
    static let storageKey = "recipeImportProductAliases"
    /// Older choices are dropped beyond this number.
    static let maximumCount = 500

    /// The stored choices: normalized ingredient name → normalized product name.
    static func load(from defaults: UserDefaults = .standard) -> [String: String] {
        (defaults.dictionary(forKey: storageKey) as? [String: String]) ?? [:]
    }

    /// Remembers the products the person chose for saved ingredients.
    /// Only their own choices are kept, not the matches found by name or suggested by Apple Intelligence.
    static func remember(_ ingredients: [ImportedIngredient], products: MDProducts, in defaults: UserDefaults = .standard) {
        let choices = ingredients.compactMap { ingredient -> (String, String)? in
            guard ingredient.productMatch == .manual, let product = products.first(where: { $0.id == ingredient.productID }) else { return nil }
            let ingredientName = RecipeImportMapper.normalizedName(ingredient.line.name)
            let productName = RecipeImportMapper.normalizedName(product.name)
            // The same name is found anyway
            guard !ingredientName.isEmpty, ingredientName != productName else { return nil }
            return (ingredientName, productName)
        }
        guard !choices.isEmpty else { return }
        var aliases = load(from: defaults)
        var order = defaults.stringArray(forKey: storageKey + "Order") ?? Array(aliases.keys)
        for (ingredientName, productName) in choices {
            aliases[ingredientName] = productName
            order.removeAll { $0 == ingredientName }
            order.append(ingredientName)
        }
        while order.count > maximumCount {
            aliases[order.removeFirst()] = nil
        }
        defaults.set(aliases, forKey: storageKey)
        defaults.set(order, forKey: storageKey + "Order")
    }

    /// Forgets all choices.
    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
        defaults.removeObject(forKey: storageKey + "Order")
    }
}
