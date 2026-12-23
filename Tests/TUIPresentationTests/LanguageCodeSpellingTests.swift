//  🖥️ TUI — A Terminal UI framework for Swift
//  LanguageCodeSpellingTests.swift
//
//  One language under two codes, and a script named the way a POSIX locale
//  names it: `no` and `nb` are both Norwegian Bokmål, and `sr_RS@latin` is
//  Serbian in Latin letters.
//
//  Here beside the other languages' tests, whose `TableBundle` it uses.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

@Suite("A language's other codes, and a POSIX locale's script")
final class LanguageCodeSpellingTests {
    let configDir = TestFiles.path + "tui-codes-\(UUID().uuidString)"

    deinit {
        try? FileManager.default.removeItem(atPath: configDir)
    }

    // MARK: - One language, two codes

    @Test(
        "Two codes for one language read as one",
        arguments: [("no", "nb"), ("no_NO", "nb-NO"), ("iw", "he"), ("in_ID", "id-ID"), ("tl", "fil")])
    func aliases(_ old: String, _ new: String) {
        #expect(LanguageTag(old) == LanguageTag(new), "\(String(describing: LanguageTag(old)?.lookupCodes))")
    }

    @Test("Nynorsk is not Bokmål")
    func nynorsk() {
        #expect(LanguageTag("nn_NO")?.lookupCodes == ["nn-NO", "nn"])
    }

    @Test("A folder is found under either code, by its own name")
    func folders() {
        let match = BundleStringTables.localization(for:among:)
        #expect(match("nb-NO", ["en", "no"]) == "no")
        #expect(match("no-NO", ["en", "nb"]) == "nb")
        #expect(match("he", ["en", "iw"]) == "iw")
        #expect(match("nn", ["en", "no"]) == nil)
    }

    @Test("An app's strings are read under either code, from its folders and its registrations")
    func service() throws {
        for (folder, language) in [("no", "nb_NO.UTF-8"), ("nb", "no_NO.UTF-8")] {
            let files = try TableBundle([
                "en": ["Localizable": ["greeting": "Hello"]], folder: ["Localizable": ["greeting": "Hei"]],
            ])
            let service = LocalizationService(
                configDirectoryPath: configDir, defaultBundle: files.bundle, environment: ["LANG": language])
            #expect(service.string(for: "greeting") == "Hei", "\(folder).lproj under \(language)")
            service.registerWithoutRendering(translations: [folder: ["test.codes.bye": "Ha det"]])
            #expect(service.string(for: "test.codes.bye") == "Ha det", "\(folder) under \(language)")
        }
    }

    // MARK: - The script after the @

    @Test("The script a POSIX locale names after its @ is read")
    func posixScripts() {
        #expect(LanguageTag("sr_RS@latin")?.lookupCodes == ["sr-Latn-RS", "sr-Latn"])
        #expect(LanguageTag("sr_RS.UTF-8@latin")?.lookupCodes == ["sr-Latn-RS", "sr-Latn"])
        #expect(LanguageTag("uz_UZ@cyrillic")?.lookupCodes == ["uz-Cyrl-UZ", "uz-Cyrl"])
        #expect(LanguageTag("ks_IN@devanagari")?.lookupCodes == ["ks-Deva-IN", "ks-Deva"])
        #expect(LanguageTag("sr_RS@cyrillic")?.lookupCodes == ["sr-RS", "sr"], "Serbian's own script")
    }

    @Test("What else follows an @ is no script")
    func otherModifiers() {
        #expect(LanguageTag("de_DE@euro")?.lookupCodes == ["de-DE", "de"])
        #expect(LanguageTag("ca_ES.UTF-8@valencia")?.lookupCodes == ["ca-ES", "ca"])
        #expect(LanguageTag("hi_IN@numbers=deva")?.lookupCodes == ["hi-IN", "hi"])
        #expect(LanguageTag("C@latin") == nil)
    }

    @Test("Under sr_RS@latin the months are in Latin letters")
    func months() {
        let service = LocalizationService(configDirectoryPath: configDir, environment: ["LANG": "sr_RS.UTF-8@latin"])
        #expect(service.currentLocale.language.script?.identifier == "Latn", "\(service.currentLocale.identifier)")
    }
}
