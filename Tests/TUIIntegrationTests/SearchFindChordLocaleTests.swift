//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchFindChordLocaleTests.swift
//
//  Verifies _SearchFindChord registers shortcut listing titles in the
//  subtree's locale.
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

@MainActor
@Suite("Search Find chord subtree locale", .rendersEnglishUI)
struct SearchFindChordLocaleTests {
    @Test("_SearchFindChord shortcut listing title follows subtree locale")
    func searchFindChordFollowsSubtreeLocale() {
        let fr = Locale(identifier: "fr")
        let expected = LocalizationService.shared.frameworkReading(
            LocalizationKey.Menu.find.rawValue, in: "fr"
        ).text
        let english = LocalizationService.shared.frameworkReading(
            LocalizationKey.Menu.find.rawValue, in: "en"
        ).text
        #expect(expected != english)

        let context = makeRenderContext(width: 60, height: 10) { environment, tui in
            environment.applyRuntimeServices(from: tui)
        }
        let registry = context.environment.keyboardShortcutRegistry!
        registry.beginRenderPass()
        _ = renderToBuffer(
            Text("Page")
                .searchable(text: .constant(""))
                .environment(\.locale, fr),
            context: context)
        let listed = registry.listing()
        #expect(
            listed.contains { $0.title == expected },
            "Expected French Find shortcut '\(expected)', got \(listed.map(\.title))")
    }
}
