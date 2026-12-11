//  🖥️ TUI — A Terminal UI framework for Swift
//  ImagePlaceholderSubtreeLocaleTests.swift
//
//  Verifies imagePlaceholder(LocalizedStringKey) re-localizes inside
//  subtrees that override \.locale.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIBitmaps
@testable import TUIFoundation
@testable import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Image placeholder subtree locale", .rendersEnglishUI)
struct ImagePlaceholderSubtreeLocaleTests {
    @Test("imagePlaceholder(LocalizedStringKey) re-localizes under subtree locale")
    func imagePlaceholderKeyFollowsSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": ["test.image.placeholder": "Please wait"],
            "de": ["test.image.placeholder": "Bitte warten"],
        ])
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        let tuiContext = TUIContext(
            lifecycle: LifecycleManager(firesEffects: false),
            keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage())
        let context = RenderContext(
            availableWidth: 30, availableHeight: 6,
            environment: environment, tuiContext: tuiContext
        ).isolatingRenderCache()

        let view = Image(.file("/nope.png"))
            .imagePlaceholder("test.image.placeholder")
            .imagePlaceholderSpinner(false)
            .environment(\.locale, Locale(identifier: "de"))
        let text = renderToBuffer(view, context: context).lines.map(\.stripped).joined(separator: "\n")
        #expect(text.contains("Bitte warten"), "expected German placeholder, got:\n\(text)")
        #expect(!text.contains("Please wait"))
    }
}
