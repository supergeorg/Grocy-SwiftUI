//
//  AppLanguageTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 09.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("App language from the system or the Grocy server")
struct AppLanguageTests {
    @Test(
        "Grocy's locales map to the app's languages",
        arguments: [
            ("de", "de"),
            ("en", "en"),
            ("en_GB", "en-GB"),
            ("fr", "fr-FR"),
            ("pt_BR", "pt-BR"),
            ("pt_PT", "pt-PT"),
            ("zh_CN", "zh-Hans"),
            ("zh_TW", "zh-Hant"),
            ("no", "nb"),
            ("el_GR", "el"),
            ("ko_KR", "ko"),
            ("he_IL", "he"),
            ("et_EE", "et"),
            ("sk_SK", "sk"),
            ("ro_RO", "ro"),
        ]
    )
    func mapsGrocyLocale(grocyLocale: String, tag: String) {
        #expect(AppLanguage.tag(forGrocyLocale: grocyLocale) == tag)
    }

    @Test("A language the app doesn't have falls back to English", arguments: ["bg_BG", "ru", "sv_SE", "xx"])
    func fallsBackToEnglish(grocyLocale: String) {
        #expect(AppLanguage.tag(forGrocyLocale: grocyLocale) == "en")
    }

    @Test("Every mapped tag is a language of the setting")
    func mappedTagsAreChoosable() {
        let tags = Set(AppLanguage.all.map(\.tag))
        for grocyLocale in ["de", "fr", "no", "zh_CN", "zh_TW", "en_GB", "pt_BR"] {
            #expect(tags.contains(AppLanguage.tag(forGrocyLocale: grocyLocale)))
        }
    }

    @Test(
        "The system's language is the first preferred language the app has",
        arguments: [
            (["de-DE", "en-US"], "de"),
            (["fr-CA"], "fr-FR"),
            (["ru-RU", "it-IT"], "it"),
            (["ru-RU", "bg"], "en"),
            (["en-GB"], "en-GB"),
            (["zh-Hant-TW"], "zh-Hant"),
            ([], "en"),
        ]
    )
    func systemLanguage(preferredLanguages: [String], tag: String) {
        #expect(AppLanguage.systemLanguageTag(preferredLanguages: preferredLanguages) == tag)
    }

    @Test("A new install follows the system, a language chosen before is kept")
    func followsSystemByDefault() throws {
        try withDefaults { defaults in
            #expect(AppLanguage.mode(in: defaults) == .system)
            // Following the system stores the language; it keeps following.
            defaults.set("de", forKey: "localizationKey")
            #expect(AppLanguage.mode(in: defaults) == .system)
        }
        try withDefaults { defaults in
            defaults.set("fr-FR", forKey: "localizationKey")
            #expect(AppLanguage.mode(in: defaults) == .chosen)
        }
    }

    @Test("Development builds that followed the server by default now follow the system")
    func migratesFollowsServer() throws {
        try withDefaults { defaults in
            defaults.set("de", forKey: "localizationKey")
            defaults.set(true, forKey: "localizationFollowsServer")
            #expect(AppLanguage.mode(in: defaults) == .system)
            #expect(defaults.object(forKey: "localizationFollowsServer") == nil)
        }
        try withDefaults { defaults in
            defaults.set("de", forKey: "localizationKey")
            defaults.set(false, forKey: "localizationFollowsServer")
            #expect(AppLanguage.mode(in: defaults) == .chosen)
        }
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suiteName = "AppLanguageTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(defaults)
    }
}
