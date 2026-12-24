//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsSceneTests.swift
//
//  The `Settings` scene (lane O9; decisions A26's settings scene): the first
//  tab of the settings panel, presented as a sheet over the window in front by
//  `openSettings` and `SettingsLink`, closed by Escape or `dismiss()`, its own
//  modifiers reaching its content alone; and the panel with TUI's tabs alone
//  where the app declares none (the owner's panel, 2026-11-08).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPresentation
@testable import TUIScenes
import TUITabs
import TUITesting

// MARK: - Fixtures

/// A value a scene's environment carries.
private struct SceneNoteKey: EnvironmentKey {
    static let defaultValue = "unset"
}

extension EnvironmentValues {
    fileprivate var sceneNote: String {
        get { self[SceneNoteKey.self] }
        set { self[SceneNoteKey.self] = newValue }
    }
}

/// The main window: the note it sees, a counter, and the ways to the
/// settings.
private struct MainPage: View {
    @Environment(\.openSettings) private var openSettings
    @Environment(\.sceneNote) private var note
    @State private var count = 0

    var body: some View {
        VStack {
            Text("main note=\(note) count=\(count)")
            Button("bump") { count += 1 }
            Button("settings") { openSettings() }
            SettingsLink()
        }
    }
}

/// The settings' content.
private struct SettingsPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sceneNote) private var note

    var body: some View {
        VStack {
            Text("settings note=\(note)")
            Button("done") { dismiss() }
        }
    }
}

private struct SettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { MainPage() }
        Settings { SettingsPage() }
            .environment(\.sceneNote, "settings-only")
    }
}

private struct NoSettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { MainPage() }
    }
}

private struct SettingsLocaleApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { MainPage() }
        Settings {
            TabView {
                Tab("test.settings.tab", systemImage: "gear") {
                    Text("settings body")
                }
            }
        }
        .environment(\.locale, Locale(identifier: "de"))
    }
}

// MARK: - Tests

@MainActor
@Suite("The Settings scene", .serialized)
struct SettingsSceneTests {
    private var now: Int64 = 0

    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
        now += 20_000_000
        app.frame(atNanos: now)
    }

    private mutating func press(_ key: Key, in app: TestApp) {
        app.send(KeyEvent(key: key))
        frame(app)
    }

    private func screen(_ app: TestApp) -> String {
        app.screen.lines.joined(separator: "\n")
    }

    private mutating func launched<A: App>(_ app: A) -> TestApp {
        let headless = TestApp(app, width: 90, height: 14)
        frame(headless)
        return headless
    }

    @Test("openSettings presents the Settings scene as a sheet over the window, the window behind it")
    mutating func openSettingsPresentsSheet() {
        let app = launched(SettingsApp())
        #expect(!screen(app).contains("settings note"))
        press(.tab, in: app)
        press(.enter, in: app)  // settings
        let text = screen(app)
        #expect(text.contains("settings note=settings-only"), "\(text)")
        // The settings are the panel's first tab, named after the app, before
        // TUI's own. The panel, its strip over the tab, covers the page's
        // centred lines at this size, as the bare sheet it replaced did not:
        // the window is still there, behind it.
        #expect(text.contains("┃ View │ Input │ Scrolling │ Accessibility"), "\(text)")
        #expect(app.scenes.isPresentingSettings)
        #expect(app.scenes.windows.count == 1, "a sheet, not a window")
    }

    @Test("Escape closes the settings, and the window's state is as it was")
    mutating func escapeCloses() {
        let app = launched(SettingsApp())
        press(.enter, in: app)  // bump
        press(.tab, in: app)
        press(.enter, in: app)  // settings
        press(.escape, in: app)
        #expect(!app.scenes.isPresentingSettings)
        #expect(screen(app).contains("main note=unset count=1"), "\(screen(app))")
        #expect(app.quitsRequested == 0)
    }

    @Test("dismiss() in the settings closes them, not the app")
    mutating func dismissCloses() {
        let app = launched(SettingsApp())
        press(.tab, in: app)
        press(.enter, in: app)  // settings
        // The panel's tab strip is its first stop, and the app's tab is shown.
        press(.tab, in: app)
        press(.enter, in: app)  // done
        #expect(!app.scenes.isPresentingSettings)
        #expect(!screen(app).contains("settings note"))
        #expect(app.quitsRequested == 0)
    }

    @Test("A SettingsLink presents the settings, under its default label")
    mutating func settingsLink() {
        let app = launched(SettingsApp())
        #expect(screen(app).contains("Settings…"), "\(screen(app))")
        press(.tab, in: app)
        press(.tab, in: app)
        press(.enter, in: app)  // the link
        #expect(screen(app).contains("settings note=settings-only"), "\(screen(app))")
    }

    // Until 2026-11-08 an app with no `Settings` scene presented nothing: now
    // every app has the settings panel, whose TUI tabs need no scene.
    @Test("With no Settings scene, openSettings presents the panel with TUI's tabs alone")
    mutating func noSettingsScene() {
        let app = launched(NoSettingsApp())
        press(.tab, in: app)
        press(.enter, in: app)
        #expect(app.scenes.isPresentingSettings)
        #expect(OpenSettingsAction(handler: app.scenes.actions).isAvailable)
        let text = screen(app)
        #expect(text.contains("View │ Input │ Scrolling │ Accessibility"), "\(text)")
        #expect(!text.contains("┃"), "no app tabs, so no divider: \(text)")
    }

    @Test("Settings TabView tab titles follow a subtree's locale")
    mutating func settingsTabTitlesFollowSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": ["test.settings.tab": "General"],
            "de": ["test.settings.tab": "Allgemein"],
        ])
        let app = launched(SettingsLocaleApp())
        press(.tab, in: app)
        press(.enter, in: app)  // settings
        let text = screen(app)
        #expect(text.contains("Allgemein"), "settings tab title did not follow locale:\n\(text)")
        #expect(!text.contains("General"), "English leaked into Settings TabView:\n\(text)")
    }
}
