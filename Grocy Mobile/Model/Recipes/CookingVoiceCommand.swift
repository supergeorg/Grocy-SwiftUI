//
//  CookingVoiceCommand.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.12.26.
//

import Foundation

/// What the cook can say in cooking mode, to Siri or to the cooking mode's own voice control.
nonisolated enum CookingVoiceCommand: Equatable, Sendable {
    /// The next page ("next", "weiter").
    case next
    /// The page before ("back", "zurück").
    case previous
    /// A step by its number ("step 3", "Schritt drei").
    case goToStep(Int)
    /// Reads the current page again ("repeat", "nochmal").
    case repeatStep
    /// The ingredients of the current step, or of the recipe ("ingredients", "was brauche ich").
    case ingredients
    /// The amount of an ingredient ("how much flour", "wie viel Mehl"), with the name as said.
    case amount(of: String)
    /// Starts a timer ("timer", "timer for 5 minutes"). Without a time, the current step's time.
    case startTimer(seconds: TimeInterval?)
    /// Stops the timers that are ringing ("stop", "Timer aus").
    case stopTimer
    /// Turns the voice control off ("stop listening", "hör auf").
    case stopListening
}

/// Understands the cook's spoken commands, in German and English. Pure functions, so they're unit-tested.
///
/// The navigation commands only count in short utterances, so a sentence that happens to contain "next" or "weiter"
/// while talking to someone in the kitchen doesn't turn the page.
nonisolated enum CookingVoiceCommandParser {
    /// A short command and the words around it, like "okay next please".
    private static let maximumExtraWords = 3

    private static let stopListeningPhrases = [
        "stop listening", "stop voice control", "voice control off", "turn off voice control",
        "hor auf zuzuhoren", "hor auf", "nicht mehr zuhoren", "sprachsteuerung aus", "sprachsteuerung beenden",
    ]
    private static let stopTimerPhrases = [
        "stop the timer", "stop timer", "timer off", "stop the alarm", "stop", "silence",
        "timer stoppen", "stoppe den timer", "timer aus", "wecker aus", "alarm aus", "ruhe",
    ]
    private static let ingredientsPhrases = [
        "which ingredients", "what ingredients", "what do i need", "ingredients",
        "welche zutaten", "was brauche ich", "was brauch ich", "zutaten",
    ]
    private static let repeatPhrases = [
        "repeat", "again", "say again", "read the step", "read step", "read it", "read", "what was that",
        "wiederholen", "wiederhole", "nochmal", "noch mal", "noch einmal", "vorlesen", "lies vor", "lies den schritt vor", "wie bitte",
    ]
    private static let previousPhrases = [
        "go back", "back", "previous step", "previous page", "previous", "last step",
        "zuruck", "geh zuruck", "gehe zuruck", "vorheriger schritt", "voriger schritt", "letzter schritt", "vorherige seite",
    ]
    private static let nextPhrases = [
        "next step", "next page", "next", "continue", "go on", "forward",
        "weiter", "nachster schritt", "nachste seite", "vorwarts", "mach weiter",
    ]

    private static let stepNumberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5,
        "eins": 1, "ein": 1, "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9,
        "zehn": 10, "elf": 11, "zwolf": 12,
    ]

    private static let amountPrefixes = ["how much", "how many", "wie viel", "wieviel", "wie viele", "wieviele", "amount of", "menge"]
    private static let amountFillerStart = ["of the", "of", "the", "von dem", "vom", "von der", "von", "an", "der", "die", "das", "den"]
    private static let amountFillerEnd = [
        "do i need", "do we need", "do i have to add", "do i add", "is needed", "goes in", "in the recipe", "please",
        "brauche ich", "brauch ich", "brauchen wir", "muss rein", "kommt rein", "kommt hinein", "im rezept", "bitte", "brauche",
    ]

    /// The command in what the cook said, or `nil` if it's none.
    static func command(in transcript: String) -> CookingVoiceCommand? {
        let words = normalizedWords(transcript)
        guard !words.isEmpty else { return nil }

        if matches(words, stopListeningPhrases) { return .stopListening }
        if let name = amountQuery(in: words) { return .amount(of: name) }
        if matches(words, stopTimerPhrases) { return .stopTimer }
        if words.contains(where: { ["timer", "wecker", "kurzzeitwecker", "eieruhr"].contains($0) }) {
            // "… stop the timer", "den Timer bitte ausmachen".
            if words.contains(where: { ["stop", "stoppen", "stoppe", "aus", "ausmachen", "off", "beenden"].contains($0) }) {
                return .stopTimer
            }
            return .startTimer(seconds: CookingDurationParser.durations(in: transcript.lowercased()).first?.seconds)
        }
        if let step = stepNumber(in: words) { return .goToStep(step) }
        if matches(words, ingredientsPhrases) { return .ingredients }
        if matches(words, repeatPhrases) { return .repeatStep }
        if matches(words, previousPhrases) { return .previous }
        if matches(words, nextPhrases) { return .next }
        return nil
    }

    /// The command the cook said last: the longest end of the transcript, of at most `maximumTailWords` words, that is a
    /// command. So "… und dann weiter" turns the page after other talk, or after a rest of the app's own voice
    /// (echo) in the transcript, and "stop the timer" isn't mistaken for "timer".
    static func command(atEndOf transcript: String) -> CookingVoiceCommand? {
        commandAndWords(atEndOf: transcript)?.command
    }

    /// The command at the end of the transcript and the (normalized) words it was found in.
    static func commandAndWords(atEndOf transcript: String) -> (command: CookingVoiceCommand, words: [String])? {
        let tokens = transcript.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return nil }
        for length in stride(from: min(tokens.count, maximumTailWords), through: 1, by: -1) {
            let tail = tokens.suffix(length).joined(separator: " ")
            if let command = command(in: tail) {
                return (command, normalizedWords(tail))
            }
        }
        return nil
    }

    /// The longest command with words around it: "wie viel von dem Mehl brauche ich bitte".
    private static let maximumTailWords = 9

    // MARK: Ingredients

    /// The ingredient that best fits a spoken name, as an index into `names`: the same name, then a name that contains
    /// what was said or the other way round ("flour" for "wheat flour"), then a word with the same start ("eggs", "Eier"
    /// for "Ei"). `nil` if none fits.
    static func bestIngredientMatch(for spokenName: String, in names: [String]) -> Int? {
        let spoken = normalizedWords(spokenName).joined(separator: " ")
        guard !spoken.isEmpty else { return nil }
        var best: (index: Int, score: Int)?
        for (index, name) in names.enumerated() {
            let candidate = normalizedWords(name).joined(separator: " ")
            guard !candidate.isEmpty else { continue }
            let score: Int
            if candidate == spoken {
                score = 3
            } else if containsWords(candidate, spoken) || containsWords(spoken, candidate) {
                score = 2
            } else if sharesWordStem(candidate, spoken) {
                score = 1
            } else {
                continue
            }
            if score > (best?.score ?? 0) {
                best = (index, score)
            }
        }
        return best?.index
    }

    // MARK: Helpers

    /// Lowercased words without accents and punctuation ("Zurück!" is "zuruck"), so the phrases match
    /// whatever the speech recognizer writes.
    static func normalizedWords(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// Whether a phrase is in the words, and the words are not much more than the phrase.
    private static func matches(_ words: [String], _ phrases: [String]) -> Bool {
        phrases.contains { phrase in
            let phraseWords = phrase.split(separator: " ").map(String.init)
            return words.count <= phraseWords.count + maximumExtraWords && range(of: phraseWords, in: words) != nil
        }
    }

    private static func range(of phrase: [String], in words: [String]) -> Range<Int>? {
        guard !phrase.isEmpty, phrase.count <= words.count else { return nil }
        for start in 0...(words.count - phrase.count) where Array(words[start..<start + phrase.count]) == phrase {
            return start..<start + phrase.count
        }
        return nil
    }

    private static func containsWords(_ text: String, _ part: String) -> Bool {
        range(of: part.split(separator: " ").map(String.init), in: text.split(separator: " ").map(String.init)) != nil
    }

    /// A word of one starts with a word of the other, with at most three more letters ("egg" and "eggs", "Ei" and "Eier").
    private static func sharesWordStem(_ first: String, _ second: String) -> Bool {
        let firstWords: [String] = first.split(separator: " ").map(String.init).filter { $0.count >= 2 }
        let secondWords: [String] = second.split(separator: " ").map(String.init).filter { $0.count >= 2 }
        for word in firstWords {
            for other in secondWords where isStem(word, of: other) || isStem(other, of: word) {
                return true
            }
        }
        return false
    }

    /// `word` is the start of `longer`, with at most three more letters.
    private static func isStem(_ word: String, of longer: String) -> Bool {
        longer.hasPrefix(word) && longer.count - word.count <= 3
    }

    /// "how much flour do I need" is "flour".
    private static func amountQuery(in words: [String]) -> String? {
        for prefix in amountPrefixes {
            let prefixWords = prefix.split(separator: " ").map(String.init)
            guard let found = range(of: prefixWords, in: words) else { continue }
            var rest = Array(words[found.upperBound...])
            var changed = true
            while changed {
                changed = false
                for filler in amountFillerEnd {
                    let fillerWords = filler.split(separator: " ").map(String.init)
                    if rest.count > fillerWords.count, Array(rest.suffix(fillerWords.count)) == fillerWords {
                        rest.removeLast(fillerWords.count)
                        changed = true
                    }
                }
            }
            for filler in amountFillerStart {
                let fillerWords = filler.split(separator: " ").map(String.init)
                if rest.count > fillerWords.count, Array(rest.prefix(fillerWords.count)) == fillerWords {
                    rest.removeFirst(fillerWords.count)
                    break
                }
            }
            return rest.isEmpty ? nil : rest.joined(separator: " ")
        }
        return nil
    }

    /// "step 3", "go to step three", "Schritt drei".
    private static func stepNumber(in words: [String]) -> Int? {
        guard words.count <= 2 + maximumExtraWords,
            let index = words.firstIndex(where: { $0 == "step" || $0 == "schritt" }),
            index + 1 < words.count
        else { return nil }
        let word = words[index + 1]
        if let number = Int(word) { return number }
        return stepNumberWords[word]
    }
}
