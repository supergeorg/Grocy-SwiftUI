//
//  RecipePreparationWriter.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import Foundation
import FoundationModels

/// The preparation of a recipe, as the on-device model writes it.
@Generable
struct GeneratedRecipePreparation {
    @Guide(description: "The preparation steps in the order they are done")
    var steps: [GeneratedRecipeStep]
}

@Generable
struct GeneratedRecipeStep {
    @Guide(description: "The name of the part of the recipe the step belongs to, e.g. \"Dough\" or \"Sauce\". Empty when the recipe has no separate parts.")
    var section: String
    @Guide(description: "One step: one action in one or two short sentences")
    var text: String
}

/// Writes a recipe's preparation steps with Apple Intelligence, from the recipe's name and ingredients,
/// or rewrites them as the person asks.
///
/// The result is in the app's step format (`RecipePreparationFormat`), so the cooking mode shows it step by step.
enum RecipePreparationWriter {
    private static let instructions = """
        You write the preparation of cooking recipes as clear steps a home cook can follow.
        Rules:
        - Use the given ingredients. Besides them, only water, salt, pepper and cooking oil may be used.
        - Use every given ingredient.
        - Each step is one action, in one or two short sentences.
        - Give temperatures and times where they matter, e.g. "Bake for 25 minutes at 180 °C".
        - Don't add an introduction, tips, variations or serving suggestions.
        """

    private static let rewriteInstructions = """
        You rewrite the preparation of cooking recipes as the cook asks.
        Rules:
        - Make the requested changes and keep everything else as it is.
        - Keep the language of the preparation.
        - Each step is one action, in one or two short sentences.
        - Give temperatures and times where they matter, e.g. "Bake for 25 minutes at 180 °C".
        - Don't add an introduction, tips, variations or serving suggestions.
        """

    /// Writes the preparation and reports the steps written so far while the model works.
    /// - Parameters:
    ///   - name: The recipe's name.
    ///   - servings: The servings the ingredients make.
    ///   - ingredients: One line per ingredient, e.g. "200 g Flour", grouped lines prefixed with their group.
    ///   - languageCode: The language to write in, e.g. "de".
    ///   - onProgress: Called with the steps written so far.
    /// - Returns: The preparation HTML.
    static func write(
        name: String,
        servings: Double,
        ingredients: [String],
        languageCode: String,
        onProgress: ([RecipePreparationStep]) -> Void
    ) async throws -> String {
        try await generate(
            instructions: instructions,
            prompt: prompt(name: name, servings: servings, ingredients: ingredients, languageCode: languageCode),
            onProgress: onProgress
        )
    }

    /// Rewrites the preparation as `request` asks (e.g. "make it vegetarian") and reports the steps written so far while the model works.
    /// - Parameters:
    ///   - steps: The current preparation steps.
    ///   - request: The changes the person asks for.
    /// - Returns: The preparation HTML.
    static func rewrite(
        steps: [RecipePreparationStep],
        request: String,
        name: String,
        servings: Double,
        ingredients: [String],
        onProgress: ([RecipePreparationStep]) -> Void
    ) async throws -> String {
        try await generate(
            instructions: rewriteInstructions,
            prompt: rewritePrompt(steps: steps, request: request, name: name, servings: servings, ingredients: ingredients),
            onProgress: onProgress
        )
    }

    private static func generate(instructions: String, prompt: String, onProgress: ([RecipePreparationStep]) -> Void) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        let stream = session.streamResponse(
            to: prompt,
            generating: GeneratedRecipePreparation.self,
            options: GenerationOptions(temperature: 0.3)
        )
        for try await snapshot in stream {
            let partialSteps = (snapshot.content.steps ?? []).compactMap { step in
                step.text.map { (section: step.section, text: $0) }
            }
            onProgress(steps(from: partialSteps))
        }
        let response = try await stream.collect()
        return RecipePreparationFormat.html(
            steps: steps(from: response.content.steps.map { step -> (section: String?, text: String) in (step.section, step.text) })
        )
    }

    private static func steps(from generated: [(section: String?, text: String)]) -> [RecipePreparationStep] {
        generated.compactMap { step in
            let text = step.text.collapsingWhitespace
            guard !text.isEmpty else { return nil }
            let section = step.section?.collapsingWhitespace
            return RecipePreparationStep(section: section?.isEmpty == false ? section : nil, title: nil, text: text)
        }
    }

    static func prompt(name: String, servings: Double, ingredients: [String], languageCode: String) -> String {
        let language = Locale(identifier: "en").localizedString(forLanguageCode: languageCode) ?? "English"
        var prompt = "Recipe: \(name)\n"
        if servings > 0 {
            prompt += "Servings: \(servings.formatted())\n"
        }
        if ingredients.isEmpty {
            prompt += "No ingredients are listed. Choose the usual ingredients of this dish.\n"
        } else {
            prompt += "Ingredients:\n" + ingredients.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }
        prompt += "\nWrite the preparation steps of this recipe in \(language)."
        return prompt
    }

    static func rewritePrompt(steps: [RecipePreparationStep], request: String, name: String, servings: Double, ingredients: [String]) -> String {
        var prompt = "Recipe: \(name)\n"
        if servings > 0 {
            prompt += "Servings: \(servings.formatted())\n"
        }
        if !ingredients.isEmpty {
            prompt += "Ingredients:\n" + ingredients.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }
        prompt += "\nCurrent preparation:\n"
        for (index, step) in steps.enumerated() {
            let section = step.section.map { "[\($0)] " } ?? ""
            let title = step.title.map { "\($0): " } ?? ""
            prompt += "\(index + 1). \(section)\(title)\(step.text.replacingOccurrences(of: "\n", with: " "))\n"
        }
        prompt += "\nRewrite the preparation with these changes: \(request)"
        return prompt
    }
}
