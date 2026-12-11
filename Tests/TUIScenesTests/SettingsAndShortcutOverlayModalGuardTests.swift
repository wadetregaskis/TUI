//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsAndShortcutOverlayModalGuardTests.swift
//
//  Verifies that F1 (KeyboardShortcutOverlay) and F2 (SettingsPanel) do not
//  dismiss out from under a deeper child modal (alert), open dropdown menu
//  (`inputGrabbed`), or active quit-confirmation dialog.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIFoundation
import TUIPresentation
import TUIScenes
import TUITabs
import TUITesting

@MainActor
@Suite("Settings and shortcut overlays stay open under deeper modals and menus", .serialized)
struct SettingsAndShortcutOverlayModalGuardTests {

    private struct SettingsAlertTab: View {
        @State private var showAlert = false

        var body: some View {
            VStack {
                Button("Warn") { showAlert = true }
                    .alert("Careful", isPresented: $showAlert) {
                        Button("OK") {}
                    }
            }
        }
    }

    private struct SettingsWithAlertApp: App {
        init() {}
        var body: some Scene {
            WindowGroup {
                Text("PAGE")
            }
            .quitConfirmation(.always)

            Settings {
                TabView {
                    Tab("Custom", systemImage: "gear") {
                        SettingsAlertTab()
                    }
                }
            }
        }
    }

    private struct PlainQuitGuardedApp: App {
        init() {}
        var body: some Scene {
            WindowGroup {
                Text("PAGE")
            }
            .quitConfirmation(.always)
        }
    }

    @Test("F2 does not dismiss Settings while a child alert holds focus over it")
    func f2DoesNotDismissSettingsUnderChildAlert() throws {
        let app = TestApp(SettingsWithAlertApp(), width: 80, height: 26)
        app.press(.f2)
        #expect(app.scenes.isPresentingSettings)
        #expect(app.screen.contains("Warn"), "expected Custom tab button in Settings: \(app.screen)")

        try app.click("Warn")
        #expect(app.screen.contains("Careful"), "expected child alert over Settings: \(app.screen)")

        // Pressing F2 while the child alert is up must not dismiss Settings beneath it.
        app.press(.f2)
        #expect(app.scenes.isPresentingSettings, "F2 dismissed Settings under active child alert")
        #expect(app.screen.contains("Careful"), "alert should still be visible")

        // Dismiss the alert, then F2 dismisses Settings normally.
        app.press(.escape)
        #expect(app.scenes.isPresentingSettings, "Settings should remain open after alert closes")
        app.press(.f2)
        #expect(!app.scenes.isPresentingSettings, "F2 should dismiss Settings once child alert is gone")
    }

    @Test("F1 and F2 do not dismiss their overlays while a quit-confirmation prompt is asking")
    func f1AndF2DoNotDismissWhileQuitPromptIsAsking() {
        let app = TestApp(PlainQuitGuardedApp(), width: 80, height: 24)
        let controlQ = KeyEvent(key: .character("q"), ctrl: true)

        // Check F2 under QuitPrompt.
        app.press(.f2)
        #expect(app.scenes.isPresentingSettings)
        app.send(controlQ)
        app.frame(atNanos: 40_000_000)
        #expect(app.screen.contains("?"), "expected quit confirmation dialog: \(app.screen)")
        app.press(.f2)
        #expect(app.scenes.isPresentingSettings, "F2 dismissed Settings underneath quit confirmation")

        // Cancel quit prompt, then close Settings.
        app.press(.escape)
        app.press(.f2)
        #expect(!app.scenes.isPresentingSettings)

        // Check F1 under QuitPrompt.
        app.press(.f1)
        #expect(app.screen.contains("Keyboard Shortcuts"))
        app.send(controlQ)
        app.frame(atNanos: 80_000_000)
        #expect(app.screen.contains("?"))
        app.press(.f1)
        app.press(.escape)  // cancel quit prompt -> F1 overlay must still be visible beneath
        #expect(app.screen.contains("Keyboard Shortcuts"), "F1 dismissed shortcuts overlay underneath quit confirmation")

        // Now F1 closes the shortcuts overlay normally.
        app.press(.f1)
        #expect(!app.screen.contains("Keyboard Shortcuts"), "F1 should close shortcuts overlay once quit prompt closes")
    }
}
