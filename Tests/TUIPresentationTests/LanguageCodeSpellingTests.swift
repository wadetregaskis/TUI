//  🖥️ TUI — A Terminal UI framework for Swift
//  LanguageCodeSpellingTests.swift
//
//  One language under two codes: `no` and `nb` are both Norwegian Bokmål.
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

@Suite("A language's other codes")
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
}
