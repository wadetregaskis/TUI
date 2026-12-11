//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlaysPageAlertTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("Example OverlaysPage alert demos use default .alert presentation")
struct OverlaysPageAlertTests {
    private var okLabel: String {
        LocalizationService.shared.string(for: LocalizationKey.Button.ok)
    }

    @Test("Alert (Standard) presents with implicit OK button, is non-resizable, and dismisses cleanly")
    func standardAlertUsesDefaultBehaviour() {
        let app = TestApp(width: 100, height: 32) {
            OverlaysPage(onBack: {})
        }
        // Focus starts on Alert (Standard) in the menu; Return opens it.
        app.press(.enter)
        #expect(app.screen.contains(L("page.overlays.alert.standardTitle")), "\(app.screen)")
        #expect(app.screen.contains(L("page.overlays.alert.standardMessage")), "\(app.screen)")
        #expect(app.screen.contains(okLabel), "alert must show implicit OK button:\n\(app.screen)")
        // Alerts have only the action button focus stop (no Resize or Move border stop).
        let beforeTab = app.screen.text
        app.press(.tab)
        #expect(app.screen.text == beforeTab, "Tab must not move focus to any resize border stop")
        app.press(.enter)
        #expect(!app.screen.contains(L("page.overlays.alert.standardMessage")), "\(app.screen)")
    }

    @Test("Alert (Warning) and Alert (Error) present with their severity marks and OK button")
    func semanticAlertsPresentAndDismiss() {
        let app = TestApp(width: 100, height: 32) {
            OverlaysPage(onBack: {})
        }
        // Down once selects Alert (Warning).
        app.press(.down)
        app.press(.enter)
        #expect(app.screen.contains("\u{26A0}\u{FE0F}"))
        #expect(app.screen.contains(L("page.overlays.alert.warningTitle")))
        #expect(app.screen.contains(okLabel))
        app.press(.escape)
        #expect(!app.screen.contains(L("page.overlays.alert.warningMessage")))

        // Down again selects Alert (Error).
        app.press(.down)
        app.press(.enter)
        #expect(app.screen.contains("\u{1F6D1}"))
        #expect(app.screen.contains(L("page.overlays.alert.errorTitle")))
        #expect(app.screen.contains(okLabel))
        app.press(.enter)
        #expect(!app.screen.contains(L("page.overlays.alert.errorMessage")))
    }

    @Test("Dialog demo continues to open via .modal without inheriting alert severity marks")
    func dialogDemoRemainsModalWithoutSeverityLeak() {
        let app = TestApp(width: 100, height: 32) {
            OverlaysPage(onBack: {})
        }
        // Index 5 in OverlayDemo is .dialog.
        for _ in 0..<5 { app.press(.down) }
        app.press(.enter)
        #expect(app.screen.contains(L("page.overlays.dialog.settingsTitle")), "\(app.screen)")
        #expect(!app.screen.contains("\u{26A0}\u{FE0F}"), "Dialog must not inherit critical severity")
        #expect(!app.screen.contains(okLabel), "Dialog demo has no footer button")
        app.press(.escape)
        #expect(!app.screen.contains(L("page.overlays.dialog.settingsTitle")))
    }
}

#endif
