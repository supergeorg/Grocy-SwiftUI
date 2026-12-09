//
//  AppLanguageTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 09.12.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@Suite("App language from the Grocy server")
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

    @Test("A new install follows the server, a language chosen before is kept")
    func followsServerByDefault() throws {
        let suiteName = "AppLanguageTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(AppLanguage.followsServer(in: defaults))
        // Following the server stores the language; it keeps following.
        defaults.set("de", forKey: "localizationKey")
        #expect(AppLanguage.followsServer(in: defaults))

        let chosenSuiteName = "AppLanguageTests-\(UUID().uuidString)"
        let chosen = try #require(UserDefaults(suiteName: chosenSuiteName))
        defer { chosen.removePersistentDomain(forName: chosenSuiteName) }
        chosen.set("fr-FR", forKey: "localizationKey")
        #expect(!AppLanguage.followsServer(in: chosen))
    }
}
