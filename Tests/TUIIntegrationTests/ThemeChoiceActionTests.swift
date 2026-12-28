//  🖥️ TUI — A Terminal UI framework for Swift
//  ThemeChoiceActionTests.swift
//
//  `\.choosePalette`, `\.chooseAppearance` and `\.chooseControlStyle`: a view
//  choosing the app's look as it runs.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIChrome
import TUICommands
@testable import TUIFoundation
import TUITesting

// MARK: - Fixtures

/// A palette an app made: under an identifier of its own, or under one of
/// TUI's.
private struct OwnPalette: Palette {
    var id = "harbour"
    var name = "Harbour"
    var background: Color = .hex(0x000000)
    var foreground: Color = .hex(0x123456)
    var accent: Color = .hex(0x00FF00)
    var success: Color = .hex(0x00FF00)
    var warning: Color = .hex(0xFFFF00)
    var error: Color = .hex(0xFF0000)
    var info: Color = .hex(0x00FFFF)
    var border: Color = .hex(0x808080)
}

/// What the page draws with, and a button for each choice.
private struct ChoicesPage: View {
    @Environment(\.palette) private var palette
    @Environment(\.appearance) private var appearance
    @Environment(\.controlStyle) private var controlStyle
    @Environment(\.choosePalette) private var choosePalette
    @Environment(\.chooseAppearance) private var chooseAppearance
    @Environment(\.chooseControlStyle) private var chooseControlStyle

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: "DRAWN=\(palette.id)/\(appearance.id)/\(controlStyle.id)")
            HStack {
                Button("P-next") { choosePalette.next() }
                Button("P-back") { choosePalette.previous() }
                Button("P-own") { choosePalette(OwnPalette()) }
                Button("P-like") { choosePalette(OwnPalette(id: PaletteRegistry.all[0].id)) }
            }
            HStack {
                Button("A-next") { chooseAppearance.next() }
                Button("A-back") { chooseAppearance.previous() }
                Button("A-heavy") { chooseAppearance(.heavy) }
            }
            HStack {
                Button("C-next") { chooseControlStyle.next() }
                Button("C-back") { chooseControlStyle.previous() }
                Button("C-lines") { chooseControlStyle(.lines) }
            }
        }
        .statusBarSystemItems(theme: true, appearance: true)
    }
}

private struct ChoicesApp: App {
    var body: some Scene {
        WindowGroup { ChoicesPage() }
            .commandsRemoved()
            .commands { DisplayCommands() }
    }
}

/// A scene that states its own.
private struct StatedApp: App {
    var body: some Scene {
        WindowGroup { ChoicesPage() }
            .palette(PaletteRegistry.all[2])
            .appearance(.doubleLine)
            .environment(\.controlStyle, .lines)
    }
}

/// How often a body ran.
@MainActor
private final class Runs {
    var count = 0
}

/// A page with nothing that breathes: a focused button would be drawn anew each
/// frame whatever it read.
private struct ReadsActions: View, Equatable {
    let runs: Runs
    @Environment(\.choosePalette) private var choosePalette

    var body: some View {
        runs.count += 1
        return Text(choosePalette == ChoosePaletteAction(manager: nil) ? "outside" : "inside")
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.runs === rhs.runs }
}

// MARK: - Tests

@MainActor
@Suite("Choosing the look from a view", .serialized)
struct ThemeChoiceActionTests {
    private let palettes = PaletteRegistry.all.map(\.id)
    private let appearances = AppearanceRegistry.all.map(\.id)
    private let styles = ControlStyle.standardStyles.map(\.id)

    private func drawn(_ app: TestApp) -> [String] {
        guard let line = app.screen.line(containing: "DRAWN="), let range = line.range(of: "DRAWN=") else { return [] }
        return line[range.upperBound...].prefix { $0 != " " }.split(separator: "/").map(String.init)
    }

    private func launched<A: App>(_ app: A) -> TestApp {
        let app = TestApp(app, width: 90, height: 24)
        app.advance(by: .milliseconds(20))
        return app
    }

    private func click(_ title: String, in app: TestApp) throws {
        try app.click(title)
        app.advance(by: .milliseconds(20))
    }

    @Test("next() and previous() go through TUI's own, round each end")
    func throughTUIsOwn() throws {
        let app = launched(ChoicesApp())
        let first = drawn(app)
        #expect(first == [palettes[0], appearances[0], styles[0]], "\(app.screen)")
        for title in ["P-next", "A-next", "C-next"] { try click(title, in: app) }
        #expect(drawn(app) == [palettes[1], appearances[1], styles[1]])
        for title in ["P-back", "A-back", "C-back"] { try click(title, in: app) }
        #expect(drawn(app) == first)
        for title in ["P-back", "A-back", "C-back"] { try click(title, in: app) }
        #expect(drawn(app) == [palettes.last, appearances.last, styles.last].map { $0 ?? "" })
    }

    @Test("Calling an action with a choice makes it")
    func calledWithAChoice() throws {
        let app = launched(ChoicesApp())
        for title in ["A-heavy", "C-lines"] { try click(title, in: app) }
        #expect(drawn(app) == [palettes[0], "heavy", ControlStyle.lines.id])
    }

    @Test("A palette the app made is drawn, and t goes on from the last of TUI's")
    func palettesOfTheApps() throws {
        let app = launched(ChoicesApp())
        try click("P-next", in: app)
        try click("P-own", in: app)
        #expect(drawn(app).first == "harbour")
        let colour = app.screen.style(of: "DRAWN=")?.foreground
        #expect(colour == .rgb(red: 0x12, green: 0x34, blue: 0x56), "\(String(describing: colour))")
        app.press(.character("t"))
        app.advance(by: .milliseconds(20))
        #expect(drawn(app).first == palettes[2])
    }

    // The manager told palettes apart by identifier, so one under a built-in's
    // drew the built-in's colours.
    @Test("A palette the app made under a built-in's identifier draws its own colours")
    func paletteUnderABuiltInsIdentifier() throws {
        let app = launched(ChoicesApp())
        try click("P-like", in: app)
        #expect(drawn(app).first == palettes[0])
        #expect(app.screen.style(of: "DRAWN=")?.foreground == .rgb(red: 0x12, green: 0x34, blue: 0x56))
    }

    @Test("A choice and the a key go on from each other")
    func withTheKey() throws {
        let app = launched(ChoicesApp())
        app.press(.character("a"))
        try click("A-next", in: app)
        #expect(drawn(app)[1] == appearances[2])
        app.press(.character("a"))
        app.advance(by: .milliseconds(20))
        #expect(drawn(app)[1] == appearances[3])
    }

    @Test("Where the scene states its own, that one is drawn whatever is chosen")
    func sceneStatesItsOwn() throws {
        let app = launched(StatedApp())
        let stated = drawn(app)
        #expect(stated == [palettes[2], "doubleLine", ControlStyle.lines.id])
        for title in ["P-own", "A-heavy", "C-next"] { try click(title, in: app) }
        #expect(drawn(app) == stated)
    }

    @Test("Outside a running app the actions do nothing")
    func outsideARunningApp() {
        let environment = EnvironmentValues()
        environment.choosePalette(OwnPalette())
        environment.choosePalette.next()
        environment.choosePalette.previous()
        environment.chooseAppearance(.heavy)
        environment.chooseAppearance.next()
        environment.chooseAppearance.previous()
        environment.chooseControlStyle(.lines)
        environment.chooseControlStyle.next()
        environment.chooseControlStyle.previous()
        #expect(environment.palette.id == EnvironmentValues().palette.id)
        #expect(environment.appearance == EnvironmentValues().appearance)
        #expect(environment.controlStyle == EnvironmentValues().controlStyle)
    }

    @Test("Actions are equal while they reach the same app")
    func equality() {
        let one = ThemeManager(items: PaletteRegistry.all), other = ThemeManager(items: PaletteRegistry.all)
        let action = ChoosePaletteAction(manager: one)
        #expect(action == ChoosePaletteAction(manager: one))
        #expect(ChoosePaletteAction(manager: one) != ChoosePaletteAction(manager: other))
        #expect(ChoosePaletteAction(manager: one) != ChoosePaletteAction(manager: nil))
        let outside = EnvironmentValues()
        #expect(outside.chooseAppearance == ChooseAppearanceAction(manager: nil))
        #expect(outside.chooseControlStyle == ChooseControlStyleAction(manager: nil))
    }

    @Test("An equatable view that reads an action is skipped on a frame that changes nothing")
    func readingAnActionKeepsTheMemo() {
        let runs = Runs()
        let app = TestApp(width: 40, height: 6) { ReadsActions(runs: runs).equatable() }
        for _ in 0..<4 { app.advance(by: .milliseconds(20)) }
        #expect(app.screen.contains("inside"))
        let settled = runs.count
        for _ in 0..<4 { app.advance(by: .milliseconds(20)) }
        #expect(runs.count == settled)
    }
}
