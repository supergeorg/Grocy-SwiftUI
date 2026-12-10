//
//  AppLanguage.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 09.12.26.
//

import Foundation

/// The languages of the app's language setting (`@AppStorage("localizationKey")`), and how it follows the system or the Grocy server.
///
/// By default the app uses the system's language: the first of the user's preferred languages that the app has
/// (also the app's own language in the system settings). `GrocyViewModel` sets `localizationKey` to it when the app
/// becomes active.
///
/// It can follow the Grocy server instead: the `LOCALE` of `system/config`, which is the user's own language in Grocy
/// or else the server's `DEFAULT_LOCALE`. Each time the config is loaded (also right after the login), `GrocyViewModel`
/// sets `localizationKey` to it; without a server (after the logout) the system's language is used.
///
/// Choosing a language in the settings keeps it.
nonisolated enum AppLanguage {
    /// Where the language comes from.
    enum Mode: String, Sendable {
        case system
        case server
        /// A language the user chose.
        case chosen
    }

    /// The `Mode`'s raw value.
    static let modeStorageKey = "localizationMode"
    /// Whether `localizationKey` followed the server, from development builds before `Mode` existed.
    private static let legacyFollowsServerStorageKey = "localizationFollowsServer"

    /// The picker's tags for "System language" and "Server language".
    static let systemTag = "system"
    static let serverTag = "server"

    /// A language to choose from: its tag for `localizationKey` and its name, in itself and in English.
    struct Language: Hashable, Sendable {
        let tag: String
        let name: String
    }

    /// The languages to choose from.
    static let all: [Language] = [
        Language(tag: "en", name: "🇺🇸 English"),
        Language(tag: "de", name: "🇩🇪 Deutsch (German)"),
        Language(tag: "fr-FR", name: "🇫🇷 Français (French)"),
        Language(tag: "nl", name: "🇳🇱 Nederlands (Dutch)"),
        Language(tag: "pl", name: "🇵🇱 Polska (Polish)"),
        Language(tag: "cs", name: "🇨🇿 Česky (Czech)"),
        Language(tag: "it", name: "🇮🇹 Italiano (Italian)"),
        Language(tag: "zh-Hans", name: "🇨🇳 汉文 (Chinese Simplified)"),
        Language(tag: "pt-PT", name: "🇵🇹 Português (Portuguese Portugal)"),
        Language(tag: "pt-BR", name: "🇧🇷 Português Brasileiro (Portuguese Brazil)"),
        Language(tag: "nb", name: "🇳🇴 Norsk (Norwegian Bokmål)"),
        Language(tag: "da", name: "🇩🇰 Dansk (Danish)"),
        Language(tag: "hu", name: "🇭🇺 Magyar (Hungarian)"),
        Language(tag: "zh-Hant", name: "🇹🇼 漢文 (Chinese Traditional)"),
        Language(tag: "fi", name: "🇫🇮 Suomi (Finnish)"),
        Language(tag: "ja", name: "🇯🇵 日本語 (Japanese)"),
        Language(tag: "uk", name: "🇺🇦 Українська (Ukrainian)"),
        Language(tag: "ca", name: "🏴󠁥󠁳󠁣󠁴󠁿 Català (Catalan)"),
        Language(tag: "el", name: "🇬🇷 Ellinika (Greek)"),
        Language(tag: "en-GB", name: "🇬🇧 British English"),
        Language(tag: "et", name: "🇪🇪 Eesti Keel (Estonian)"),
        Language(tag: "he", name: "🇮🇱 עִבְרִית (Hebrew)"),
        Language(tag: "ko", name: "🇰🇷 한국어 (Korean)"),
        Language(tag: "ro", name: "🇷🇴 Românește (Romanian)"),
        Language(tag: "sk", name: "🇸🇰 Slovenčina (Slovak)"),
        Language(tag: "sl", name: "🇸🇮 Slovenščina (Slovenian)"),
        Language(tag: "tr", name: "🇹🇷 Türkçe (Turkish)"),
        Language(tag: "lt", name: "🇱🇹 Lietuvių (Lithuanian)"),
        Language(tag: "ta", name: "🇮🇳 தமிழ் (Tamil)"),
    ]

    /// Grocy's locale names that differ from the app's tag in more than `_` instead of `-`.
    private static let grocyAliases: [String: String] = [
        "fr": "fr-FR",
        "no": "nb",
        "zh-CN": "zh-Hans",
        "zh-TW": "zh-Hant",
    ]

    /// The app's tag for a Grocy locale (`de`, `en_GB`, `pt_BR`, `zh_CN`, …), or English when the app doesn't have it.
    static func tag(forGrocyLocale grocyLocale: String) -> String {
        let identifier = grocyLocale.replacingOccurrences(of: "_", with: "-")
        let tags = Set(all.map(\.tag))
        if let alias = grocyAliases[identifier] { return alias }
        if tags.contains(identifier) { return identifier }
        // A language with a region the app doesn't distinguish, like Grocy's "el_GR" or "ko_KR".
        if let language = identifier.split(separator: "-").first.map(String.init) {
            if tags.contains(language) { return language }
            if let alias = grocyAliases[language] { return alias }
        }
        return "en"
    }

    /// The app's tag for the system's language: the first preferred language the app has, else English.
    static func systemLanguageTag(preferredLanguages: [String] = Bundle.main.preferredLocalizations) -> String {
        let tags = Set(all.map(\.tag))
        for language in preferredLanguages {
            // "zh-Hant-TW" → "zh-Hant" → "zh", "fr-CA" → "fr" (→ "fr-FR")
            let parts = language.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
            for count in stride(from: parts.count, through: 1, by: -1) {
                let identifier = parts.prefix(count).joined(separator: "-")
                if let alias = grocyAliases[identifier] { return alias }
                if tags.contains(identifier) { return identifier }
            }
        }
        return "en"
    }

    /// Where the language comes from. Without a stored value, it's the system, unless a language was chosen before
    /// this setting existed: then the choice is kept. The answer is stored the first time, because following the
    /// system or the server stores `localizationKey` too.
    static func mode(in defaults: UserDefaults = .standard) -> Mode {
        if let rawValue = defaults.string(forKey: modeStorageKey), let mode = Mode(rawValue: rawValue) {
            return mode
        }
        let mode: Mode
        if defaults.object(forKey: legacyFollowsServerStorageKey) != nil {
            // Following the server was the default then, not a choice.
            mode = defaults.bool(forKey: legacyFollowsServerStorageKey) ? .system : .chosen
            defaults.removeObject(forKey: legacyFollowsServerStorageKey)
        } else {
            mode = defaults.object(forKey: "localizationKey") == nil ? .system : .chosen
        }
        defaults.set(mode.rawValue, forKey: modeStorageKey)
        return mode
    }
}
