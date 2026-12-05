//
//  CookingSession.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.12.26.
//

import AppIntents
import Foundation
import SwiftUI

/// The state of one open cooking mode: which page is shown, the steps and the ingredients.
///
/// The cooking mode's view owns it. The one in front is `CookingSession.active`, which Siri (`CookingIntents.swift`)
/// and the cooking mode's voice control act on, so the cook can turn pages, hear a step, ask for an ingredient's
/// amount and start timers without touching the screen. Every answer is a `LocalizedStringResource`, so Siri and the
/// voice control say the same.
@Observable
final class CookingSession {
    /// The cooking mode in front, or `nil` if none is open.
    private(set) static weak var active: CookingSession?

    let recipeID: Int
    var recipeName: String
    var steps: [RecipePreparationStep] = []
    var ingredients: [CookingIngredient] = []
    /// Page 0 is the mise en place, then one page per step, then the finish page.
    var page: Int = 0
    /// Set by the view, so pages turned by voice don't animate either when Reduce Motion is on.
    @ObservationIgnored var reduceMotion = false

    init(recipeID: Int, recipeName: String) {
        self.recipeID = recipeID
        self.recipeName = recipeName
    }

    // MARK: Activation

    /// Makes this the cooking mode Siri acts on (when it appears or its window becomes the key window).
    func activate() {
        guard CookingSession.active !== self else { return }
        CookingSession.active = self
        // Siri's ingredient phrases name this recipe's ingredients.
        GrocyAppShortcuts.updateAppShortcutParameters()
    }

    func deactivate() {
        if CookingSession.active === self {
            CookingSession.active = nil
        }
    }

    // MARK: Pages

    var pageCount: Int { steps.count + 2 }
    var finishPage: Int { pageCount - 1 }

    /// The step on the current page, if it's a step's page.
    var currentStep: RecipePreparationStep? {
        steps.indices.contains(page - 1) ? steps[page - 1] : nil
    }

    func goTo(page newPage: Int) {
        let target = min(max(newPage, 0), finishPage)
        withAnimation(reduceMotion ? nil : .smooth) {
            page = target
        }
    }

    /// The ingredients a step mentions by name, matched at the start of a word (so "egg" also finds "eggs", but "Ei" not "weiter").
    static func ingredients(_ ingredients: [CookingIngredient], mentionedIn step: RecipePreparationStep) -> [CookingIngredient] {
        let text = [step.title, step.text].compactMap(\.self).joined(separator: " ")
        return ingredients.filter { ingredient in
            guard let pattern = ingredient.mentionPattern else { return false }
            return text.range(of: pattern, options: CookingIngredient.mentionOptions) != nil
        }
    }

    // MARK: Commands

    /// Carries out a spoken command and returns what to say. `stopListening` is the voice control's own and does nothing here.
    func perform(_ command: CookingVoiceCommand) async -> LocalizedStringResource? {
        switch command {
        case .next: return next()
        case .previous: return previous()
        case .goToStep(let number): return goToStep(number)
        case .repeatStep: return pageDescription()
        case .ingredients: return ingredientsDescription()
        case .amount(let name): return amountDescription(of: name)
        case .startTimer(let seconds): return await startTimer(seconds: seconds)
        case .stopTimer: return stopTimers()
        case .stopListening: return nil
        }
    }

    func next() -> LocalizedStringResource {
        guard page < finishPage else { return "This is the last page." }
        goTo(page: page + 1)
        return pageDescription()
    }

    func previous() -> LocalizedStringResource {
        guard page > 0 else { return "This is the first page." }
        goTo(page: page - 1)
        return pageDescription()
    }

    func goToStep(_ number: Int) -> LocalizedStringResource {
        guard steps.indices.contains(number - 1) else {
            return "This recipe has \(steps.count) steps."
        }
        goTo(page: number)
        return pageDescription()
    }

    /// What the current page says, to read it aloud.
    func pageDescription() -> LocalizedStringResource {
        if page == 0 {
            let list = ingredientList(ingredients)
            return list.isEmpty ? "Mise en place. Get all ingredients ready before you start cooking." : "Mise en place. Get these ingredients ready: \(list)."
        }
        guard let step = currentStep else {
            return "Finished. Enjoy your meal!"
        }
        let title = [step.section, step.title].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
        let text = step.text.replacingOccurrences(of: "\n", with: " ")
        if title.isEmpty {
            return "Step \(page) of \(steps.count). \(text)"
        }
        return "Step \(page) of \(steps.count), \(title). \(text)"
    }

    /// The ingredients of the current step, or of the whole recipe on the other pages.
    func ingredientsDescription() -> LocalizedStringResource {
        let shown = currentStep.map { Self.ingredients(ingredients, mentionedIn: $0) } ?? ingredients
        guard !shown.isEmpty else {
            return currentStep == nil ? "This recipe has no ingredients." : "This step doesn't mention any ingredients."
        }
        return "You need \(ingredientList(shown))."
    }

    /// The amount of the ingredient that fits a spoken name.
    func amountDescription(of spokenName: String) -> LocalizedStringResource {
        guard let ingredient = ingredient(matching: spokenName) else {
            return "\(spokenName) isn't an ingredient of this recipe."
        }
        return amountDescription(of: ingredient)
    }

    func amountDescription(of ingredient: CookingIngredient) -> LocalizedStringResource {
        if ingredient.note.isEmpty {
            return "You need \(ingredient.amountText) \(ingredient.name)."
        }
        return "You need \(ingredient.amountText) \(ingredient.name), \(ingredient.note)."
    }

    func ingredient(matching spokenName: String) -> CookingIngredient? {
        CookingVoiceCommandParser.bestIngredientMatch(for: spokenName, in: ingredients.map(\.name)).map { ingredients[$0] }
    }

    /// Starts a timer for `seconds`, or for the first time the current step mentions.
    func startTimer(seconds: TimeInterval?) async -> LocalizedStringResource {
        let stepNumber = currentStep == nil ? nil : page
        guard let duration = seconds ?? currentStep.flatMap({ CookingDurationParser.durations(in: $0.text).first?.seconds }), duration > 0 else {
            return "This step doesn't mention a time. Say for example “Timer for 5 minutes”."
        }
        await CookingTimerStore.shared.start(duration: duration, recipeID: recipeID, recipeName: recipeName, stepNumber: stepNumber)
        GrocyLogger.info("Started a cooking timer of \(duration) seconds by voice.")
        return "Timer for \(Self.durationText(duration)) started."
    }

    /// Stops the timers that are ringing, or else the only running one.
    func stopTimers() -> LocalizedStringResource {
        let store = CookingTimerStore.shared
        var stopping = store.timers.filter(\.isFinished)
        if stopping.isEmpty, store.timers.count == 1 {
            stopping = store.timers
        }
        guard !stopping.isEmpty else {
            return store.timers.isEmpty ? "No timer is running." : "No timer is ringing."
        }
        for timer in stopping {
            store.remove(timer.id)
        }
        return "Timer stopped."
    }

    // MARK: Helpers

    private func ingredientList(_ ingredients: [CookingIngredient]) -> String {
        ingredients.map { "\($0.amountText) \($0.name)" }.formatted(.list(type: .and))
    }

    /// "5 minutes", "1 hour, 30 minutes".
    static func durationText(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes, .seconds], width: .wide))
    }
}
