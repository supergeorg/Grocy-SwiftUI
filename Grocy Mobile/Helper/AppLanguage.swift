//
//  AppLanguage.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 09.12.26.
//

import Foundation

/// The languages of the app's language setting (`@AppStorage("localizationKey")`), and how it follows the Grocy server.
///
/// By default the app uses the language of the Grocy server: the `LOCALE` of `system/config`, which is the user's own
/// language in Grocy or else the server's `DEFAULT_LOCALE`. Each time the config is loaded (also right after the login),
/// `GrocyViewModel` sets `localizationKey` to it. Choosing a language in the settings turns this off.
nonisolated enum AppLanguage {
    /// Whether `localizationKey` follows the server's language.
    static let followsServerStorageKey = "localizationFollowsServer"

    /// The picker's tag for "Server language".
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

    /// Whether the language follows the server. Without a stored value, it does, unless a language was chosen before
    /// this setting existed: then the choice is kept. The answer is stored the first time, because following the server
    /// stores `localizationKey` too.
    static func followsServer(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: followsServerStorageKey) != nil {
            return defaults.bool(forKey: followsServerStorageKey)
        }
        let follows = defaults.object(forKey: "localizationKey") == nil
        defaults.set(follows, forKey: followsServerStorageKey)
        return follows
    }
}
