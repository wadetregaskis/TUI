//  🖥️ TUI — A Terminal UI framework for Swift
//  ThemeAndPickerLocalizationTests.swift
//
//  `PickerPage`, `RadioButtonPage`, and `ThemePage` must localise their
//  current-selection readouts, picker option labels, and semantic role previews
//  instead of rendering raw English tags or literals, without mutating shared
//  localization state in tests.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("Example page localization (Theme, Picker, RadioButton)")
struct ThemeAndPickerLocalizationTests {
    private func settledScreen(_ view: some View, width: Int = 120, height: Int = 60) -> String {
        let app = TestApp(width: width, height: height) { view }
        app.advance(by: .milliseconds(20))
        return app.screen.lines.joined(separator: "\n")
    }

    private func line(containing needle: String, in screen: String) -> String? {
        screen.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .first { $0.contains(needle) }
    }

    @Test("PickerPage current-selections readout renders localization keys instead of raw selection tags")
    func pickerPageLocalizesCurrentSelections() {
        let screen = settledScreen(PickerPage())
        let fruitLine = line(containing: L("page.picker.fruitLabel"), in: screen) ?? ""
        let sizeLine = line(containing: L("page.picker.sizeLabel"), in: screen) ?? ""
        #expect(fruitLine.contains(L("page.picker.apple")), "expected localized fruit key/value:\n\(screen)")
        #expect(sizeLine.contains(L("page.picker.medium")), "expected localized size key/value:\n\(screen)")
        #expect(!fruitLine.hasSuffix(" apple"), "raw tag 'apple' leaked into UI:\n\(fruitLine)")
        #expect(!sizeLine.hasSuffix(" medium"), "raw tag 'medium' leaked into UI:\n\(sizeLine)")
    }

    @Test("RadioButtonPage current-selections readout renders localization keys instead of raw choice tags")
    func radioButtonPageLocalizesCurrentSelections() {
        let screen = settledScreen(RadioButtonPage())
        let colorLine = line(containing: L("page.radioButton.color"), in: screen) ?? ""
        let sizeLine = line(containing: L("page.radioButton.size"), in: screen) ?? ""
        let layoutLine = line(containing: L("page.radioButton.layout"), in: screen) ?? ""
        #expect(colorLine.contains(L("page.radioButton.blue")), "expected localized colour key/value:\n\(screen)")
        #expect(sizeLine.contains(L("page.radioButton.medium")), "expected localized size key/value:\n\(screen)")
        #expect(layoutLine.contains(L("page.radioButton.vertical")), "expected localized layout key/value:\n\(screen)")
        #expect(!colorLine.hasSuffix(" blue"), "raw tag 'blue' leaked into UI:\n\(colorLine)")
        #expect(!layoutLine.hasSuffix(" vertical"), "raw tag 'vertical' leaked into UI:\n\(layoutLine)")
    }

    @Test("ThemePage localizes tint options, toggle character set names, and live preview labels")
    func themePageLocalizesControlsAndPreview() {
        let view = ThemePage(
            palette: .constant(CustomizablePalette(from: PaletteRegistry.all[0])),
            styling: .constant(ExampleStyling())
        )
        let screen = settledScreen(view, width: 160, height: 300)
        for key in [
            "page.theme.tint.none",
            "page.theme.toggleCharacterSet.automatic",
            "page.theme.semantic.accent",
            "page.theme.semantic.success",
            "page.theme.semantic.warning",
            "page.theme.semantic.error",
            "page.theme.semantic.info",
        ] {
            #expect(screen.contains(L(key)), "missing rendered label for \(key):\n\(screen)")
        }
    }

    @Test("ExampleStrings provides all seven languages and expected German entries for Theme, Picker and RadioButton")
    func translationTablesCompleteAcrossAllLanguages() throws {
        let requiredKeys = Array((ExampleStrings.g30["en"] ?? [:]).keys) + [
            "page.picker.apple",
            "page.picker.medium",
            "page.radioButton.blue",
            "page.radioButton.medium",
            "page.radioButton.vertical",
        ]
        for language in ["en", "de", "fr", "it", "es", "zh", "ja"] {
            let table = try #require(ExampleStrings.translations[language], "missing language \(language)")
            for key in requiredKeys {
                let value = try #require(table[key], "missing \(key) in \(language)")
                #expect(!value.isEmpty, "empty translation for \(key) in \(language)")
            }
        }
        let german = try #require(ExampleStrings.translations["de"])
        #expect(german["page.picker.apple"] == "Apfel")
        #expect(german["page.picker.medium"] == "Mittel")
        #expect(german["page.radioButton.blue"] == "Blau")
        #expect(german["page.radioButton.vertical"] == "Vertikal")
        #expect(german["page.theme.tint.none"] == "Keine")
        #expect(german["page.theme.toggleCharacterSet.automatic"] == "Automatisch")
        #expect(german["page.theme.semantic.accent"] == "Akzent")
        #expect(german["page.theme.semantic.warning"] == "Warnung")
        #expect(german["page.theme.semantic.error"] == "Fehler")
    }
}

#endif
