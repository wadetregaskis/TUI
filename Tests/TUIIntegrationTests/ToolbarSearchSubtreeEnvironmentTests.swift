//  🖥️ TUI — A Terminal UI framework for Swift
//  ToolbarSearchSubtreeEnvironmentTests.swift
//
//  Verifies DefaultToolbarItem(kind: .search) preserves the offering
//  subtree's disabled state and locale.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUISearch
@testable import TUIStrings
@testable import TUIStyling
import TUITesting
@testable import TUITestSupport

private final class ToolbarSearchQuery: @unchecked Sendable {
    var text = ""
    var binding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
}

private struct DisabledGermanSearchToolbarApp: App {
    static let query = ToolbarSearchQuery()
    init() {}

    var body: some Scene {
        WindowGroup {
            Text("BODY")
                .searchable(text: Self.query.binding, prompt: "test.toolbar.search.prompt")
                .disabled(true)
                .environment(\.locale, Locale(identifier: "de"))
                .toolbar {
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
        }
    }
}

@MainActor
@Suite("Toolbar search subtree environment", .rendersEnglishUI)
struct ToolbarSearchSubtreeEnvironmentTests {
    @Test("DefaultToolbarItem(.search) preserves offering subtree disabled state and locale")
    func defaultToolbarSearchPreservesOfferingEnvironment() {
        let key = "test.toolbar.search.prompt"
        LocalizationService.shared.register(translations: [
            "en": [key: "EnglishSearchPrompt"],
            "de": [key: "DeutschSuchFeld"],
        ])
        DisabledGermanSearchToolbarApp.query.text = ""

        let app = TestApp(DisabledGermanSearchToolbarApp(), width: 80, height: 14)
        var now: Int64 = 0
        for _ in 0..<3 {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        let frameText = app.screen.lines.joined(separator: "\n")
        #expect(frameText.contains("DeutschSuchFeld"), "Toolbar search item lost subtree locale:\n\(frameText)")
        #expect(!frameText.contains("EnglishSearchPrompt"), "Toolbar search item leaked English:\n\(frameText)")

        // Try Tab + typing into the search field; because .searchable subtree is .disabled(true), it must ignore input.
        _ = app.send(KeyEvent(key: .tab))
        now += 16_666_667
        app.frame(atNanos: now)
        _ = app.send(KeyEvent(character: "x"))
        now += 16_666_667
        app.frame(atNanos: now)
        #expect(DisabledGermanSearchToolbarApp.query.text.isEmpty, "Disabled toolbar search field accepted typing")
    }
}
