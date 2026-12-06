//
//  CookingVoiceCommandTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 05.12.26.
//

import Testing

@testable import Grocy_Mobile

@Suite("Voice commands in cooking mode")
struct CookingVoiceCommandTests {
    private func command(_ text: String) -> CookingVoiceCommand? {
        CookingVoiceCommandParser.command(in: text)
    }

    @Test("Turning pages", arguments: ["Next", "Weiter", "Nächster Schritt", "Okay, next please", "next step"])
    func next(text: String) {
        #expect(command(text) == .next)
    }

    @Test("Going back", arguments: ["Back", "Go back", "Zurück", "Vorheriger Schritt"])
    func previous(text: String) {
        #expect(command(text) == .previous)
    }

    @Test("A step by its number")
    func goToStep() {
        #expect(command("Step 3") == .goToStep(3))
        #expect(command("Gehe zu Schritt drei") == .goToStep(3))
        #expect(command("go to step two") == .goToStep(2))
    }

    @Test("Reading again", arguments: ["Repeat", "Noch mal", "Nochmal", "Read the step", "Lies vor"])
    func repeatStep(text: String) {
        #expect(command(text) == .repeatStep)
    }

    @Test("The ingredients", arguments: ["Ingredients", "Zutaten", "What do I need", "Was brauche ich"])
    func ingredients(text: String) {
        #expect(command(text) == .ingredients)
    }

    @Test(
        "An ingredient's amount",
        arguments: [
            ("How much flour do I need?", "flour"),
            ("How many eggs", "eggs"),
            ("How much of the butter", "butter"),
            ("Wie viel Mehl brauche ich?", "mehl"),
            ("Wie viel von dem Zucker", "zucker"),
            ("Wieviele Eier", "eier"),
        ]
    )
    func amount(text: String, name: String) {
        #expect(command(text) == .amount(of: name))
    }

    @Test("Timers")
    func timers() {
        #expect(command("Timer for 5 minutes") == .startTimer(seconds: 300))
        #expect(command("Stelle einen Timer auf zehn Minuten") == .startTimer(seconds: 600))
        #expect(command("Start the timer") == .startTimer(seconds: nil))
        #expect(command("Stop the timer") == .stopTimer)
        #expect(command("Stop") == .stopTimer)
        #expect(command("Timer aus") == .stopTimer)
    }

    @Test("Turning the voice control off", arguments: ["Stop listening", "Hör auf", "Sprachsteuerung aus"])
    func stopListening(text: String) {
        #expect(command(text) == .stopListening)
    }

    @Test(
        "Talking in the kitchen isn't a command",
        arguments: ["", "Next we add the flour and stir it well", "Kannst du mir mal weiter oben den Löffel geben", "Hello"]
    )
    func noCommand(text: String) {
        #expect(command(text) == nil)
    }

    @Test("The command at the end of what was heard")
    func commandAtEnd() {
        #expect(CookingVoiceCommandParser.command(atEndOf: "Rühren bis die Masse glatt ist weiter") == .next)
        #expect(CookingVoiceCommandParser.command(atEndOf: "and stir it well stop the timer") == .stopTimer)
        #expect(CookingVoiceCommandParser.command(atEndOf: "add the eggs one by one how much flour do I need") == .amount(of: "flour"))
        #expect(CookingVoiceCommandParser.command(atEndOf: "Nächster Schritt") == .next)
        #expect(CookingVoiceCommandParser.command(atEndOf: "Fry the onions until golden") == nil)
        // The words the command was found in, to tell the app's own voice (echo) from the cook's.
        #expect(CookingVoiceCommandParser.commandAndWords(atEndOf: "dann weiter rühren")?.words == ["dann", "weiter", "ruhren"])
    }

    @Test("Finding the ingredient that was asked for")
    func ingredientMatch() {
        let names = ["Sugar", "Wheat flour", "Egg", "Ei", "Mehl"]
        #expect(CookingVoiceCommandParser.bestIngredientMatch(for: "flour", in: names) == 1)
        #expect(CookingVoiceCommandParser.bestIngredientMatch(for: "eggs", in: names) == 2)
        #expect(CookingVoiceCommandParser.bestIngredientMatch(for: "eier", in: names) == 3)
        #expect(CookingVoiceCommandParser.bestIngredientMatch(for: "mehl", in: names) == 4)
        #expect(CookingVoiceCommandParser.bestIngredientMatch(for: "chocolate", in: names) == nil)
    }
}

@MainActor
@Suite("Cooking session")
struct CookingSessionTests {
    private func makeSession() -> CookingSession {
        let session = CookingSession(recipeID: 1, recipeName: "Pancakes")
        session.steps = [
            RecipePreparationStep(section: nil, title: nil, text: "Mix the flour with the eggs."),
            RecipePreparationStep(section: nil, title: "Bake", text: "Bake for 3 minutes per side."),
        ]
        session.ingredients = [
            CookingIngredient(id: "1", name: "Wheat flour", amountText: "200 g", note: ""),
            CookingIngredient(id: "2", name: "Egg", amountText: "2 Pieces", note: ""),
            CookingIngredient(id: "3", name: "Milk", amountText: "300 ml", note: ""),
        ]
        return session
    }

    @Test("Pages stop at the mise en place and the finish page")
    func pages() {
        let session = makeSession()
        _ = session.previous()
        #expect(session.page == 0)
        _ = session.next()
        _ = session.next()
        _ = session.next()
        #expect(session.page == session.finishPage)
        _ = session.next()
        #expect(session.page == 3)
        _ = session.goToStep(9)
        #expect(session.page == 3)
        _ = session.goToStep(1)
        #expect(session.currentStep?.text == "Mix the flour with the eggs.")
    }

    @Test("A step's ingredients and a spoken ingredient")
    func ingredients() throws {
        let session = makeSession()
        let step = try #require(session.steps.first)
        #expect(CookingSession.ingredients(session.ingredients, mentionedIn: step).map(\.id) == ["2"])
        #expect(session.ingredient(matching: "flour")?.id == "1")
        #expect(session.ingredient(matching: "eggs")?.id == "2")
        #expect(session.ingredient(matching: "butter") == nil)
    }
}
