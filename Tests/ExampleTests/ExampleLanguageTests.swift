//  🖥️ TUI — A Terminal UI framework for Swift
//  ExampleLanguageTests.swift
//
//  Text of the Example's that stayed in English, or in the language its page
//  was opened in.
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

/// `page`, under a button that changes the app's language to German, as the
/// Theme page's picker does.
private struct Translated<Page: View>: View {
    @ViewBuilder let page: Page

    var body: some View {
        VStack(alignment: .leading) {
            Button("to German") { LocalizationService.shared.setLanguage(.german) }
            page
        }
    }
}

@MainActor
@Suite("The Example's text follows its language")
struct ExampleLanguageTests {
    @Test("A file browser's types, the bindable demo's switch and the key logger's paste are looked up")
    func lookedUp() {
        let url = URL(fileURLWithPath: "/a/b")
        func type(_ kind: BrowserEntry.Kind, name: String = "b") -> String {
            BrowserEntry(id: "b", name: name, kind: kind, url: url, size: "", modified: "").typeLabel
        }
        #expect(type(.parent) == L("component.fileBrowser.parent"))
        #expect(type(.directory) == L("component.fileBrowser.directory"))
        #expect(type(.file) == L("component.fileBrowser.file"))
        #expect(type(.file, name: "b.txt") == "txt")

        let state = TestApp(width: 120, height: 100) { StatePersistencePage() }
        #expect(state.screen.contains("Ada · page.state.no"), "\(state.screen)")

        let focus = TestApp(width: 120, height: 160) { FocusPage(quitKey: .constant(.ctrlQ)) }
        focus.press(KeyEvent(key: .paste("text")))
        #expect(focus.screen.contains("page.focus.paste"), "\(focus.screen)")
    }

    // MARK: - In a process of their own

    // The Example's strings are registered with the process's service, and the
    // suites beside this one read the keys, so these run in exit tests.

    /// That `page` shows `key` in English, and in German once it is chosen.
    private static func expectTranslated(_ key: String, on page: some View) throws {
        LocalizationService.shared.setLanguage(.english)
        let app = TestApp(width: 120, height: 200) { Translated { page } }
        let english = try #require(ExampleStrings.translations["en"]?[key])
        let german = try #require(ExampleStrings.translations["de"]?[key])
        #expect(app.screen.contains(english), "sanity: \(key) in English: \(app.screen)")
        try app.click("to German")
        #expect(app.screen.contains(german), "\(key): \(app.screen)")
    }

    private static func followsAChange() throws {
        registerExampleLocalizations()
        LocalizationService.shared.keepChoicesInMemory()
        try expectTranslated("page.mouse.phaseIdle", on: MousePage())
        try expectTranslated("page.textField.cannotEdit", on: TextInputPage())
    }

    /// The picture page's status-bar labels between Back and the zoom, whose
    /// number is the machine's to write.
    private static func pictureLabels() -> [String] {
        var settings = ImageDemoSettings()
        settings.colour = .grayscale
        settings.terminalGraphics = false
        let items = ImageDemoStatusBar.items(settings: .constant(settings), zoom: .constant(1), back: "back")
        return items.filter(\.displayInStatusBar).map(\.label).dropFirst().dropLast()
    }

    private static func pictureStatusBar() {
        registerExampleLocalizations()
        LocalizationService.shared.keepChoicesInMemory()
        LocalizationService.shared.setLanguage(.english)
        #expect(pictureLabels() == ["chars:blocks", "shape:off", "color:gray", "tone:off", "dither:off"])
        LocalizationService.shared.setLanguage(.german)
        #expect(pictureLabels() == ["Zeichen:Blöcke", "Form:aus", "Farbe:grau", "Ton:aus", "Dithering:aus"])
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        @Test("A page left open while the language changes changes with it")
        func openPage() async {
            await #expect(processExitsWith: .success) { try await Self.followsAChange() }
        }

        @Test("The picture page's status bar is in the app's language")
        func statusBar() async {
            await #expect(processExitsWith: .success) { await Self.pictureStatusBar() }
        }
    #endif
}

#endif
