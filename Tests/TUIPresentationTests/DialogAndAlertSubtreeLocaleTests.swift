//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogAndAlertSubtreeLocaleTests.swift
//
//  Verifies subtree locale propagation for keyed Dialog titles and
//  alert/dialog status-bar hints.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUIStrings
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
private struct LocalesAlertApp: App {
    init() {}

    var body: some Scene {
        WindowGroup {
            Text("Base")
                .alert("Title", isPresented: .constant(true)) {
                    Button("OK") {}
                }
                .toolbar {
                    ToolbarItem(placement: .bottomBar) { StatusBar() }
                }
                .environment(\.locale, Locale(identifier: "fr"))
        }
    }
}

@MainActor
@Suite("Dialog and alert subtree locale", .rendersEnglishUI)
struct DialogAndAlertSubtreeLocaleTests {
    private func renderedLines(_ view: some View, width: Int = 50, height: Int = 10) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height))
            .lines.map(\.stripped)
    }

    @Test("Dialog(title: LocalizedStringKey) re-reads subtree locale")
    func dialogTitleFollowsSubtreeLocale() {
        let key = "test.presentation.dialog.title"
        LocalizationService.shared.register(translations: ["en": [key: "English"], "de": [key: "Deutsch"]])

        let german = Locale(identifier: "de")
        let plain = renderedLines(
            Dialog(title: LocalizedStringKey(stringLiteral: "test.presentation.dialog.title")) {
                Text("Body")
            }
            .environment(\.locale, german)
        ).joined(separator: "\n")
        #expect(plain.contains("Deutsch"), "\(plain)")

        let footered = renderedLines(
            Dialog(title: LocalizedStringKey(stringLiteral: "test.presentation.dialog.title")) {
                Text("Body")
            } footer: {
                Button("OK") {}
            }
            .environment(\.locale, german)
        ).joined(separator: "\n")
        #expect(footered.contains("Deutsch"), "\(footered)")
    }

    @Test("AlertPresentationModifier dismiss hint follows subtree locale")
    func alertDismissHintFollowsSubtreeLocale() {
        let expected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.dismiss.rawValue, in: "fr"
        ).text
        let english = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.dismiss.rawValue, in: "en"
        ).text
        #expect(expected != english)

        let app = TUITesting.TestApp(LocalesAlertApp(), width: 80, height: 18)
        #expect(app.screen.contains(expected), "Alert status bar did not use French '\(expected)':\n\(app.screen)")
    }

    @Test("DialogDrag keyboard hints follow subtree locale")
    func dialogDragHintsFollowSubtreeLocale() {
        let fr = Locale(identifier: "fr")
        let resizeExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.resize.rawValue, in: "fr"
        ).text
        let resetExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.resetSize.rawValue, in: "fr"
        ).text
        let moveExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.move.rawValue, in: "fr"
        ).text
        let centreExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.centre.rawValue, in: "fr"
        ).text

        let harness = InputChainHarness(width: 100, height: 20) { environment in
            environment.terminalWidth = 100
            environment.overlayContentHeight = 20
        }
        let view = Text("Base")
            .modal(isPresented: .constant(true)) {
                Dialog(title: "Title") {
                    Button("Inside") {}
                }
            }
            .environment(\.locale, fr)
        func labels() -> [String: String] {
            _ = harness.frame(view)
            return Dictionary(
                harness.statusBar.currentItems.map { ($0.shortcut, $0.label) },
                uniquingKeysWith: { first, _ in first })
        }

        _ = harness.frame(view)
        _ = harness.frame(view)
        harness.press(KeyEvent(key: .tab))
        let resizeLabels = labels()
        #expect(resizeLabels[Shortcut.arrowsAll] == resizeExpected, "\(resizeLabels)")
        #expect(resizeLabels[Shortcut.home] == resetExpected, "\(resizeLabels)")

        harness.press(KeyEvent(key: .tab))
        let moveLabels = labels()
        #expect(moveLabels[Shortcut.arrowsAll] == moveExpected, "\(moveLabels)")
        #expect(moveLabels[Shortcut.home] == centreExpected, "\(moveLabels)")
    }
}
