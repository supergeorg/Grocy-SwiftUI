//
//  CookingIntents.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.12.26.
//

import AppIntents
import Foundation

// Siri commands for the cooking mode, so it works with dough on the fingers: "Next step in Grocy Mobile",
// "How much flour do I need in Grocy Mobile". They act on the cooking mode in front (`CookingSession.active`) and
// say the same answers as the cooking mode's own voice control.
//
// The type names and parameter names are part of the people's saved shortcuts. Don't rename them.

extension CookingSession {
    /// The cooking mode in front, or an error Siri says if none is open.
    static func activeForIntent() throws -> CookingSession {
        guard let session = active else {
            throw GrocyIntentError.noCookingMode
        }
        return session
    }
}

// MARK: - Next and previous step

/// Turns to the next page of the cooking mode and reads it.
struct NextCookingStepIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Cooking Step"
    static let description = IntentDescription(
        "Goes to the next step of the recipe open in cooking mode and reads it.",
        categoryName: "Cooking",
        searchKeywords: ["next", "step", "recipe", "cooking", "continue"]
    )
    static let supportedModes: IntentModes = .background

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = try CookingSession.activeForIntent()
        return .result(dialog: IntentDialog(session.next()))
    }
}

/// Turns back to the page before and reads it.
struct PreviousCookingStepIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Cooking Step"
    static let description = IntentDescription(
        "Goes back to the previous step of the recipe open in cooking mode and reads it.",
        categoryName: "Cooking",
        searchKeywords: ["previous", "back", "step", "recipe", "cooking"]
    )
    static let supportedModes: IntentModes = .background

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = try CookingSession.activeForIntent()
        return .result(dialog: IntentDialog(session.previous()))
    }
}

// MARK: - Read step

/// Reads the current page of the cooking mode, or the given step.
struct ReadCookingStepIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Cooking Step"
    static let description = IntentDescription(
        "Reads the current step of the recipe open in cooking mode. With a step number, goes to that step first.",
        categoryName: "Cooking",
        searchKeywords: ["read", "repeat", "step", "recipe", "cooking"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Step", description: "The number of the step to go to. Leave it empty for the current step.")
    var step: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Read step \(\.$step)")
    }

    init() {}

    init(step: Int? = nil) {
        self.step = step
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = try CookingSession.activeForIntent()
        if let step {
            return .result(dialog: IntentDialog(session.goToStep(step)))
        }
        return .result(dialog: IntentDialog(session.pageDescription()))
    }
}

// MARK: - Ingredient amount

/// Answers "How much flour do I need?" from the recipe open in cooking mode.
struct GetCookingIngredientAmountIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Ingredient Amount"
    static let description = IntentDescription(
        "Tells how much of an ingredient the recipe open in cooking mode needs.",
        categoryName: "Cooking",
        searchKeywords: ["ingredient", "amount", "how much", "recipe", "cooking"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Ingredient")
    var ingredient: CookingIngredientEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get the amount of \(\.$ingredient)")
    }

    init() {}

    init(ingredient: CookingIngredientEntity) {
        self.ingredient = ingredient
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let session = try CookingSession.activeForIntent()
        guard let current = session.ingredients.first(where: { $0.id == ingredient.id }) else {
            return .result(value: "", dialog: IntentDialog(session.amountDescription(of: ingredient.name)))
        }
        return .result(value: current.amountText, dialog: IntentDialog(session.amountDescription(of: current)))
    }
}

// MARK: - Timer

/// Starts a cooking timer: for the given time, or for the time the current step mentions.
struct StartCookingTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Cooking Timer"
    static let description = IntentDescription(
        "Starts a cooking timer in the cooking mode. Without a duration, it uses the time the current step mentions.",
        categoryName: "Cooking",
        searchKeywords: ["timer", "alarm", "minutes", "cooking", "recipe"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Duration", description: "Leave it empty for the time the current step mentions.")
    var duration: Measurement<UnitDuration>?

    static var parameterSummary: some ParameterSummary {
        Summary("Start a cooking timer for \(\.$duration)")
    }

    init() {}

    init(duration: Measurement<UnitDuration>? = nil) {
        self.duration = duration
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = try CookingSession.activeForIntent()
        let seconds = duration?.converted(to: .seconds).value
        let answer = await session.startTimer(seconds: seconds)
        return .result(dialog: IntentDialog(answer))
    }
}

// MARK: - Ingredient entity

/// An ingredient of the recipe open in cooking mode, as Siri sees it. Only valid while that cooking mode is open.
struct CookingIngredientEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Ingredient", numericFormat: "\(placeholder: .int) ingredients")
    static let defaultQuery = CookingIngredientEntityQuery()

    /// `CookingIngredient.id`: recipe, position and product.
    let id: String

    @Property(title: "Name")
    var name: String

    let amountText: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(amountText)", image: .init(systemName: MySymbols.miseEnPlace))
    }

    init(id: String, name: String, amountText: String) {
        self.id = id
        self.amountText = amountText
        self.name = name
    }

    init(_ ingredient: CookingIngredient) {
        self.init(id: ingredient.id, name: ingredient.name, amountText: ingredient.amountText)
    }
}

/// Finds the ingredients of the recipe open in cooking mode.
struct CookingIngredientEntityQuery: EntityStringQuery {
    init() {}

    @MainActor
    func entities(for identifiers: [String]) async throws -> [CookingIngredientEntity] {
        currentIngredients.filter { identifiers.contains($0.id) }.map(CookingIngredientEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [CookingIngredientEntity] {
        let ingredients = currentIngredients
        // The best fit first ("flour" for "wheat flour"), then the others that contain the text.
        let best = CookingVoiceCommandParser.bestIngredientMatch(for: string, in: ingredients.map(\.name)).map { ingredients[$0] }
        let others = ingredients.filter { $0.id != best?.id && $0.name.localizedStandardContains(string) }
        return ([best].compactMap(\.self) + others).map(CookingIngredientEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [CookingIngredientEntity] {
        currentIngredients.map(CookingIngredientEntity.init)
    }

    @MainActor
    private var currentIngredients: [CookingIngredient] {
        CookingSession.active?.ingredients ?? []
    }
}
