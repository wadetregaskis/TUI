//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsPanelTests.swift
//
//  The settings panel on F2 (the owner, 2026-11-08): in every app, menu bar
//  or not; the app's own F2 first; the `Settings` scene's tab view's tabs,
//  then TUI's own four after a divider, which the app may hide
//  or replace; the Accessibility tab's checks the View menu's own, kept in
//  the program's own store: another TestApp, another store, starts afresh.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
@testable import TUIScenes
import TUITabs
import TUITesting

// MARK: - Fixtures

/// What the page read, written by the view that reads it.
@MainActor
private final class MotionProbe {
    var reduceMotion: Bool?
}

/// Reads Reduce Motion, and offers a button the app may put on F2.
private struct MotionPage: View {
    let probe: MotionProbe
    var bindsF2 = false
    @State private var presses = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        probe.reduceMotion = reduceMotion
        return VStack {
            Text(verbatim: "motion \(reduceMotion ? "reduced" : "full") presses=\(presses)")
            if bindsF2 {
                Button("mine") { presses += 1 }
                    .keyboardShortcut(KeyEquivalent("\u{F705}"), modifiers: [])
            }
        }
    }
}

/// An app with a menu bar and no `Settings` scene.
private struct PlainApp: App {
    let probe: MotionProbe
    var bindsF2 = false

    init() { self.init(probe: MotionProbe()) }

    init(probe: MotionProbe, bindsF2: Bool = false) {
        self.probe = probe
        self.bindsF2 = bindsF2
    }

    var body: some Scene {
        WindowGroup { MotionPage(probe: probe, bindsF2: bindsF2) }
            .commands { CommandMenu("Note") {} }
    }
}

/// An app whose settings are a tab view.
private struct TabbedSettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
        Settings {
            TabView {
                Tab("General", systemImage: "gear") { Text("GENERAL SETTINGS") }
                Tab("Advanced", systemImage: "star") { Text("ADVANCED SETTINGS") }
            }
        }
    }
}

/// SwiftUI's documented settings: a view of the app's own whose body is a
/// tab view under modifiers (TUI spells `.tabItem`, which SwiftUI replaced,
/// as `Tab`); the first tab bound to the view's own `@State`.
private struct SettingsView: View {
    @State private var bumps = 0

    var body: some View {
        TabView {
            Tab("General", systemImage: "gear") { Button("bumped \(bumps)") { bumps += 1 } }
            Tab("Advanced", systemImage: "star") { Text("ADVANCED SETTINGS") }
        }
        .padding(1)
        .frame(width: 30)
    }
}

/// `Settings { SettingsView() }`.
private struct CustomViewSettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
        Settings { SettingsView() }
    }
}

/// An app that leaves out TUI's View tab, replaces its Accessibility tab and
/// moves the panel to F3.
private struct CustomizedApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
            .builtInSettingsTab(.view, visibility: .hidden)
            .builtInSettingsTab(.accessibility) { Text("MY ACCESSIBILITY") }
            .settingsPanelKey(.f3)
    }
}

/// Where an app keeps its palette itself.
@MainActor
private final class PaletteBox {
    var palette: any Palette = SystemPalette(.amber)
}

/// An app that states its own palette at the scene, handing its state to
/// `DisplayCommands` where `bound`, and otherwise not.
private struct OwnPaletteApp: App {
    let box: PaletteBox
    let bound: Bool

    init() { self.init(box: PaletteBox(), bound: false) }

    init(box: PaletteBox, bound: Bool) {
        self.box = box
        self.bound = bound
    }

    var body: some Scene {
        let box = box
        let binding = Binding<any Palette>(get: { box.palette }, set: { box.palette = $0 })
        return WindowGroup { Text("PAGE") }
            .palette(box.palette)
            .commands {
                if bound { DisplayCommands(palette: binding) } else { CommandMenu("Note") {} }
            }
    }
}

/// An app with no tab for the panel at all.
private struct NoTabsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
            .builtInSettingsTab(.view, visibility: .hidden)
            .builtInSettingsTab(.input, visibility: .hidden)
            .builtInSettingsTab(.scrolling, visibility: .hidden)
            .builtInSettingsTab(.accessibility, visibility: .hidden)
    }
}

// MARK: - Tests

@MainActor
@Suite("The settings panel", .serialized)
struct SettingsPanelTests {
    private var now: Int64 = 0

    private mutating func press(_ key: Key, in app: TestApp) {
        app.send(KeyEvent(key: key))
        frame(app)
    }

    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
        now += 20_000_000
        app.frame(atNanos: now)
    }

    private mutating func launched<A: App>(_ app: A, width: Int = 80) -> TestApp {
        let headless = TestApp(app, width: width, height: 22)
        frame(headless)
        return headless
    }

    private func screen(_ app: TestApp) -> String {
        app.screen.lines.joined(separator: "\n")
    }

    /// Chooses the tab `index` places right of the one shown, from the strip.
    private mutating func choose(tab index: Int, in app: TestApp) {
        for _ in 0..<index { press(.right, in: app) }
        press(.space, in: app)
    }

    /// The rows of the View menu, with the submenu `submenu` rows down it open
    /// where there is one, opened from the bar and closed again.
    private mutating func viewMenu(_ app: TestApp, submenu: Int? = nil) -> [String] {
        let titles = app.screen.lines[0].split(separator: " ").map(String.init)
        let rights = titles.firstIndex(of: "View") ?? 0
        for key: Key in [.f10] + Array(repeating: .right, count: rights) + [.down] { press(key, in: app) }
        for _ in 0..<(submenu ?? 0) { press(.down, in: app) }
        if submenu != nil { press(.right, in: app) }
        let rows = app.screen.lines
        if submenu != nil { press(.escape, in: app) }
        press(.escape, in: app)
        press(.escape, in: app)
        return rows
    }

    @Test("F2 opens the panel in an app with no Settings scene, with TUI's tabs, and F2 or Escape closes it")
    mutating func f2OpensAndCloses() {
        let app = launched(PlainApp())
        #expect(!app.scenes.isPresentingSettings)
        press(.f2, in: app)
        #expect(app.scenes.isPresentingSettings)
        let text = screen(app)
        #expect(text.contains("View │ Input │ Scrolling │ Accessibility"), "\(text)")
        #expect(text.contains("Palette") && text.contains("Border Style") && text.contains("Control Style"), "\(text)")
        press(.f2, in: app)
        #expect(!app.scenes.isPresentingSettings)
        press(.f2, in: app)
        press(.escape, in: app)
        #expect(!app.scenes.isPresentingSettings)
        #expect(app.quitsRequested == 0)
    }

    @Test("An app's own F2 comes first, and the panel is still reached another way")
    mutating func appsF2Wins() {
        let app = launched(PlainApp(probe: MotionProbe(), bindsF2: true))
        press(.f2, in: app)
        #expect(!app.scenes.isPresentingSettings)
        #expect(screen(app).contains("presses=1"), "\(screen(app))")
        app.scenes.actions.openSettings()
        frame(app)
        #expect(app.scenes.isPresentingSettings, "openSettings, SettingsLink and Settings… still open it")
    }

    @Test("Toggling in the Accessibility tab changes what views read, matches the View menu, and is kept only in its own store")
    mutating func accessibilityTab() {
        let probe = MotionProbe()
        let app = launched(PlainApp(probe: probe))
        #expect(probe.reduceMotion == false)
        #expect(!viewMenu(app).contains { $0.contains("Reduce Motion") && $0.contains("■") })
        press(.f2, in: app)
        choose(tab: 3, in: app)
        #expect(screen(app).contains("Differentiate Without Colour"), "\(screen(app))")
        // Each setting's box, then its check: Differentiate Without Color's
        // two, then Reduce Motion's.
        for _ in 0..<4 { press(.tab, in: app) }
        #expect(app.focusedID == "tui.settings.reduceMotion")
        press(.space, in: app)
        #expect(probe.reduceMotion == true)
        press(.escape, in: app)
        #expect(screen(app).contains("motion reduced"), "\(screen(app))")
        let menu = viewMenu(app)
        #expect(menu.contains { $0.contains("Reduce Motion") && $0.contains("■") }, "\(menu.joined(separator: "\n"))")

        let probe2 = MotionProbe()
        let next = launched(PlainApp(probe: probe2))
        #expect(probe2.reduceMotion == false, "another app with a store of its own starts from the settings")
        withExtendedLifetime(next) {}
    }

    @Test("A Settings scene's tab view gives a tab each, before TUI's, after a divider")
    mutating func tabViewTabs() {
        let app = launched(TabbedSettingsApp())
        press(.f2, in: app)
        let text = screen(app)
        let strip = app.screen.lines.first { $0.contains("Accessibility") } ?? ""
        #expect(strip.contains("General │") && strip.contains("Advanced ┃ View │ Input │ Scrolling │ Accessibility"), "\(text)")
        #expect(text.contains("GENERAL SETTINGS"), "the app's first tab is shown first: \(text)")
        press(.right, in: app)
        press(.space, in: app)
        #expect(screen(app).contains("ADVANCED SETTINGS"), "\(screen(app))")
    }

    @Test("In a terminal too narrow for the whole strip, the tabs are a menu, which has them all")
    mutating func narrowStrip() {
        let app = launched(TabbedSettingsApp(), width: 60)
        press(.f2, in: app)
        #expect(!screen(app).contains("│ Input"), "\(screen(app))")
        #expect(screen(app).contains("GENERAL SETTINGS"), "\(screen(app))")
        press(.space, in: app)
        #expect(screen(app).contains("Scrolling") && screen(app).contains("Accessibility"), "\(screen(app))")
        for _ in 0..<5 { press(.down, in: app) }
        press(.enter, in: app)
        #expect(screen(app).contains("Differentiate Without Colour"), "\(screen(app))")
    }

    @Test("A tab view in the body of a view of the app's own gives its tabs to the panel, its state kept")
    mutating func customViewTabViewTabs() {
        let app = launched(CustomViewSettingsApp())
        press(.f2, in: app)
        let text = screen(app)
        let strips = app.screen.lines.filter { $0.contains("General") }
        #expect(strips.count == 1, "one tab strip, not one inside another: \(text)")
        let strip = strips.first ?? ""
        #expect(strip.contains("General │") && strip.contains("Advanced ┃ View │ Input │ Scrolling │ Accessibility"), "\(text)")
        #expect(text.contains("bumped 0"), "\(text)")
        // The tab's button, bound to the custom view's `@State`, counts.
        press(.tab, in: app)
        press(.space, in: app)
        press(.space, in: app)
        #expect(screen(app).contains("bumped 2"), "\(screen(app))")
    }

    @Test("TUI's tabs can be hidden or replaced, and the key moved")
    mutating func customized() {
        let app = launched(CustomizedApp())
        press(.f2, in: app)
        #expect(!app.scenes.isPresentingSettings, "the key moved to F3")
        press(.f3, in: app)
        #expect(app.scenes.isPresentingSettings)
        let text = screen(app)
        #expect(!text.contains("Palette") && !text.contains("View"), "the View tab is left out: \(text)")
        choose(tab: 2, in: app)
        #expect(screen(app).contains("MY ACCESSIBILITY"), "\(screen(app))")
    }

    @Test("With no tab at all, the panel has nothing to show and nothing opens it")
    mutating func noTabs() {
        let app = launched(NoTabsApp())
        press(.f2, in: app)
        #expect(!app.scenes.isPresentingSettings)
        #expect(!OpenSettingsAction(handler: app.scenes.actions).isAvailable)
    }

    @Test("F1's list names F2, and names the app's F2 instead where the app binds it")
    mutating func listedInF1() {
        let app = launched(PlainApp())
        press(.f1, in: app)
        let rows = app.screen.lines
        #expect(rows.contains { $0.contains("F2") && $0.contains("Settings…") }, "\(rows.joined(separator: "\n"))")
        press(.escape, in: app)

        let binding = launched(PlainApp(probe: MotionProbe(), bindsF2: true))
        press(.f1, in: binding)
        let listed = binding.screen.lines
        #expect(listed.contains { $0.contains("F2") && $0.contains("mine") }, "\(listed.joined(separator: "\n"))")
        #expect(!listed.contains { $0.contains("F2") && $0.contains("Settings…") })
    }

    @Test("The Input tab has the View menu's Focus and Keys checks, and not the Accessibility tab's")
    mutating func inputTabChecks() throws {
        let app = launched(PlainApp())
        press(.f2, in: app)
        #expect(screen(app).contains("Palette") && !screen(app).contains("Breathing Focus"), "\(screen(app))")
        choose(tab: 1, in: app)
        let view = screen(app)
        for title in ["Text Cursor", "Breathing Focus", "Spell Out Keys", "Focus Follows Pointer", "Arrows Follow Layout"] {
            #expect(view.contains(title), "\(title): \(view)")
        }
        #expect(!view.contains("Reduce Motion"), "\(view)")
        #expect(app.arrowFocus == .tabOrder, "geometric arrows are off unless asked for")
        try app.click("Arrows Follow Layout")
        frame(app)
        #expect(app.arrowFocus == .geometric, "\(screen(app))")
        press(.escape, in: app)
        let menu = viewMenu(app, submenu: 6)
        #expect(menu.contains { $0.contains("Arrows Follow Layout") && $0.contains("■") }, "\(menu)")
        press(.f2, in: app)
        choose(tab: 2, in: app)  // from Input, where the panel was left
        let accessibility = screen(app)
        #expect(accessibility.contains("Reduce Motion") && !accessibility.contains("Breathing Focus"), "\(accessibility)")
    }

    @Test("A display option the scene states is disabled with the reason in place, unless DisplayCommands has its state")
    mutating func displayOptionSetByTheApp() {
        let reason = "The app sets this itself"
        let unbound = launched(OwnPaletteApp())
        press(.f2, in: unbound)
        #expect(screen(unbound).contains(reason), "\(screen(unbound))")

        let box = PaletteBox()
        let bound = launched(OwnPaletteApp(box: box, bound: true))
        press(.f2, in: bound)
        #expect(!screen(bound).contains(reason), "\(screen(bound))")
    }
}
