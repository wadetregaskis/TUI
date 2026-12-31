//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilitiesPublishingTests.swift
//
//  `\.terminalCapabilities` as the run loop publishes it: what a launch
//  settles, the progress bar's answer as the loop learns whether it shows
//  (under tmux, from the clients attached), a key that shows Option is sent
//  as Meta, and a memoized view that reads it drawn again when it changes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
import TUITesting

// MARK: - Fixtures

/// Says what `\.terminalCapabilities` tells it of Option as Meta and of
/// links. Equatable, and drawn behind `.equatable()`, so that it is served
/// from the render cache unless the loop sees the environment change.
private struct CapabilitiesReader: View, Equatable {
    @Environment(\.terminalCapabilities) private var terminal

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }

    var body: some View {
        VStack {
            Text(verbatim: "meta \(Self.word(terminal.status(of: .optionAsMeta)))")
            Text(verbatim: "links \(Self.word(terminal.status(of: .hyperlinks)))")
        }
    }

    private static func word(_ status: TerminalCapabilities.Status) -> String {
        switch status {
        case .supported: "yes"
        case .unsupported: "no"
        case .undetermined: "unknown"
        }
    }
}

private struct CapabilitiesApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { CapabilitiesReader().equatable() }
    }
}

// MARK: - Tests

@MainActor
@Suite("What the terminal can do, as the run loop publishes it", .serialized)
struct TerminalCapabilitiesPublishingTests {
    private var now: Int64 = 0

    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
    }

    private static func shows(_ app: TestApp, _ text: String) -> Bool {
        app.screen.lines.joined(separator: "\n").contains(text)
    }

    @Test("A memoized view reads what was published, and draws again when it changes")
    mutating func viewsFollowTheValue() {
        let app = TestApp(CapabilitiesApp(), width: 30, height: 4)
        frame(app)
        #expect(Self.shows(app, "links unknown"), "nothing known outside a run")

        app.headless.terminalCapabilities = TerminalCapabilities.nothingKnown.settling(.hyperlinks, as: .supported, by: .configured)
        frame(app)
        #expect(Self.shows(app, "links yes"))

        app.headless.terminalCapabilities = app.headless.terminalCapabilities.settling(.hyperlinks, as: .unsupported, by: .configured)
        frame(app)
        #expect(Self.shows(app, "links no"))
    }

    @Test("An Option chord read from the terminal settles Option as Meta, and the view says so")
    mutating func optionChordReachesViews() {
        let app = TestApp(CapabilitiesApp(), width: 30, height: 4)
        frame(app)
        #expect(Self.shows(app, "meta unknown"))

        // ⌥← in a terminal whose key map sends `ESC b` shows nothing.
        app.send(KeyEvent(key: .character("b"), alt: true))
        frame(app)
        #expect(Self.shows(app, "meta unknown"))
        #expect(app.terminalCapabilities.status(of: .optionAsMeta) == .undetermined)

        app.send(KeyEvent(key: .character("x"), alt: true))
        frame(app)
        #expect(Self.shows(app, "meta yes"))
    }

    /// What tmux says of the clients attached: whether every one draws the
    /// progress bar tmux passes on.
    private static func clients(drawProgressBars: Bool) -> ClientCapabilities {
        ClientCapabilities(
            emojiChrome: false, skinTonesSafe: true, blockElementsFillTheLine: true, cornerTrianglesFillTheCell: true,
            drawsProgressBars: drawProgressBars, mayImproveShortly: false)
    }

    @Test(
        "The progress bar's answer follows whether it shows, and under tmux the clients attached",
        arguments: [
            // isTmux, sends, clients draw it, its absence, status
            (false, true, false, .unsupported, .supported),
            (true, true, true, .unsupported, .supported),
            (true, true, false, .unsupported, .unsupported),
            (false, false, false, .unsupported, .unsupported),
            (false, false, false, .undetermined, .undetermined),
        ] as [(Bool, Bool, Bool, TerminalCapabilities.Status, TerminalCapabilities.Status)])
    func progressFollowsTheLoop(
        isTmux: Bool, sends: Bool, clientsDrawIt: Bool, absence: TerminalCapabilities.Status,
        status: TerminalCapabilities.Status
    ) {
        let harness = RenderLoopHarness()
        let loop = harness.loop(
            CapabilitiesApp(), isTmux: isTmux, clientCapabilities: Self.clients(drawProgressBars: clientsDrawIt))
        loop.sendsProgressReports = sends
        loop.progressEvidence.absence = TerminalCapabilities.Answer(absence, by: .configured)
        _ = loop.render()
        #expect(harness.tuiContext.terminalCapabilities.status(of: .progressReports) == status)
        #expect(
            harness.tuiContext.terminalCapabilities.settling(.progressReports, as: .undetermined, by: .configured) == .nothingKnown,
            "nothing else settled")
    }

    @Test("A launch settles the keyboard from the negotiation, whatever the terminal")
    func launchSettlesTheKeyboard() {
        let all = TerminalCapabilities.atLaunch(
            features: .none,
            reporting: KeyboardReporting(flags: [
                .disambiguateEscapeCodes, .reportEventTypes, .reportAlternateKeys, .reportAllKeysAsEscapeCodes,
                .reportAssociatedText,
            ]),
            environment: [:])
        #expect(all.supported.isSuperset(of: TerminalCapabilities.negotiatedKeyboard))
        #expect(all.status(of: .optionAsMeta) == .undetermined, "only a key shows it")
        #expect(all.status(of: .progressReports) == .undetermined, "the loop's to publish")

        let legacy = TerminalCapabilities.atLaunch(features: .none, reporting: .legacy, environment: [:])
        #expect(legacy.unsupported.isSuperset(of: TerminalCapabilities.negotiatedKeyboard))
    }

    @Test("A switch settles notifications and pointer shapes at launch, wherever the app runs")
    func launchHonoursSwitches() {
        let on = TerminalCapabilities.atLaunch(
            features: TerminalFeatures(pointerShapes: true, postsNotifications: true), reporting: .legacy,
            environment: ["TUI_NOTIFICATIONS": "1", "TUI_POINTER_SHAPES": "apps"])
        #expect(on.supports([.notifications, .pointerShapes]))
        let off = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy,
            environment: ["TUI_NOTIFICATIONS": "0", "TUI_POINTER_SHAPES": "0"])
        #expect(off.status(of: [.notifications, .pointerShapes]) == .unsupported)
    }

    @Test("A bar that does not show says nothing of a terminal TUI did not identify, or of xterm.js, unless switched off")
    func progressAbsence() {
        for program: TerminalClient.Program in [.unidentified, .xtermJS] {
            #expect(TerminalCapabilities.progressAbsence(program: program, environment: [:]).status == .undetermined)
            #expect(
                TerminalCapabilities.progressAbsence(program: program, environment: ["TUI_PROGRESS": "0"]).status
                    == .unsupported)
        }
        for program in TerminalClient.Program.allCases where program != .unidentified && program != .xtermJS {
            #expect(TerminalCapabilities.progressAbsence(program: program, environment: [:]).status == .unsupported)
        }
    }

    /// The survey measured none of notifications, progress or clipboard
    /// writes on xterm.js, where each is the page's to handle: TUI sends none
    /// of them, and publishes "undetermined", not "unsupported".
    @Test("xterm.js's notifications and clipboard writes are undetermined, unless switched off")
    func xtermJSHostIntegrationIsUndetermined() {
        let launch = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: [:], program: .xtermJS)
        #expect(launch.status(of: .notifications) == .undetermined)
        let off = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: ["TUI_NOTIFICATIONS": "0"], program: .xtermJS)
        #expect(off.status(of: .notifications) == .unsupported)
        let known = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: [:], program: .appleTerminal)
        #expect(known.status(of: .notifications) == .unsupported)

        #expect(
            TerminalCapabilities.clipboardWritesAnswer(program: .xtermJS, writes: .unsupported, forced: false).status
                == .undetermined)
        #expect(
            TerminalCapabilities.clipboardWritesAnswer(program: .xtermJS, writes: .unsupported, forced: true).status
                == .unsupported)
        #expect(
            TerminalCapabilities.clipboardWritesAnswer(program: .appleTerminal, writes: .unsupported, forced: false).status
                == .unsupported)
        #expect(
            TerminalCapabilities.clipboardWritesAnswer(program: .unidentified, writes: .unsupported, forced: false).status
                == .undetermined)
    }

    @Test(
        "colorEmoji settles from host, plain-text mode, Linux console, and TUI_COLOR_EMOJI",
        arguments: [
            (TerminalClient.Program.appleTerminal, [:] as [String: String], TerminalCapabilities.Status.supported),
            (.iTerm2, [:], .supported),
            (.ghostty, [:], .supported),
            (.warp, [:], .supported),
            (.gnomeTerminal, [:], .supported),
            (.windowsConsole, [:], .unsupported),
            (.tmux, [:], .undetermined),
            (.unidentified, [:], .undetermined),
            (.unidentified, ["TERM": "xterm-kitty"], .supported),
            (.unidentified, ["TERM": "wezterm"], .supported),
            (.unidentified, ["TERM": "foot-extra"], .supported),
            (.unidentified, ["TERM_PROGRAM": "kitty"], .supported),
            (.unidentified, ["TERM_PROGRAM": "WezTerm"], .supported),
            (.unidentified, ["TERM_PROGRAM": "foot"], .supported),
            (.unidentified, ["TERM": "linux"], .unsupported),
            (.ghostty, ["TUI_PLAIN_TEXT": "1"], .unsupported),
            (.ghostty, ["TUI_PLAIN_TEXT": "transliterate"], .unsupported),
            (.unidentified, ["TUI_COLOR_EMOJI": "1"], .supported),
            (.ghostty, ["TUI_COLOR_EMOJI": "0"], .unsupported),
            (.windowsConsole, ["TUI_COLOR_EMOJI": "1"], .supported),
            (.ghostty, ["TUI_PLAIN_TEXT": "1", "TUI_COLOR_EMOJI": "1"], .supported),
        ] as [(TerminalClient.Program, [String: String], TerminalCapabilities.Status)])
    func colorEmojiAtLaunch(
        program: TerminalClient.Program, environment: [String: String], expected: TerminalCapabilities.Status
    ) {
        let caps = TerminalCapabilities.atLaunch(
            features: .none, reporting: .legacy, environment: environment, program: program)
        #expect(caps.status(of: .colorEmoji) == expected)
    }

    @Test("atLaunch carries the ambiguous-width probe result onto TerminalCapabilities")
    func drawsAmbiguousWideAtLaunch() {
        for value in [nil, true, false] as [Bool?] {
            let caps = TerminalCapabilities.atLaunch(
                features: .none, reporting: .legacy, environment: [:], program: .ghostty,
                drawsAmbiguousWide: value)
            #expect(caps.drawsAmbiguousWide == value)
        }
    }
}
