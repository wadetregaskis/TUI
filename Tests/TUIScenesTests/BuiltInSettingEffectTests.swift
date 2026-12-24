//  🖥️ TUI — A Terminal UI framework for Swift
//  BuiltInSettingEffectTests.swift
//
//  What each of TUI's own settings does, saved for the program and read back
//  by a run of it: what is drawn, or done, with it and without it. The ones
//  that were there first (the palette, Reduce Motion, Breathing Focus and the
//  rest) are in the suites of what they change.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICommands
@testable import TUIFoundation
import TUITesting
import TUITextInput
import TUIView

/// What a page read of the environment, for a setting whose effect needs a
/// terminal the tests have none of.
@MainActor
private final class EnvironmentProbe {
    var environment = EnvironmentValues()
}

private struct ProbePage: View {
    let probe: EnvironmentProbe
    @Environment(\.terminalGraphics) private var graphics
    @Environment(\.springLoadingDelay) private var springLoading
    @Environment(\.requestAttention) private var requestAttention

    var body: some View {
        probe.environment.terminalGraphics = graphics
        probe.environment.springLoadingDelay = springLoading
        return Button("Attend") { requestAttention("LOOK") }
    }
}

/// Forty lines in eight rows, under a button that has the focus first.
private struct ScrollPage: View {
    var lines = 40
    var body: some View {
        VStack(alignment: .leading) {
            Button("Before") {}
            ScrollView {
                VStack(alignment: .leading) { ForEach(0..<lines, id: \.self) { Text(verbatim: "line \($0)") } }
            }
            .focusID("scroller")
            .frame(width: 30, height: 8)
        }
    }
}

private struct FieldPage: View {
    @State private var text = ""
    var body: some View { TextField("", text: $text).frame(width: 20) }
}

private struct WordsPage: View {
    @State private var text = "alpha beta"
    var body: some View { TextField("", text: $text).frame(width: 20) }
}

private struct EditorPage: View {
    @State private var text = (0..<40).map { "row \($0)" }.joined(separator: "\n")
    var body: some View { TextEditor(text: $text).frame(width: 20, height: 6) }
}

private struct HelpPage: View {
    var body: some View {
        VStack {
            Button("Plain") {}
            Button("Helped") {}.help("SOME HELP")
        }
    }
}

@MainActor
@Suite("What each of TUI's settings does")
struct BuiltInSettingEffectTests {
    /// A run of an app of `page` with `saved` saved for it, its first frames
    /// drawn.
    private func run(
        _ saved: [UserSetting: SettingValue] = [:], @ViewBuilder page: @escaping () -> some View
    ) -> TestApp {
        let app = SettingsFiles(program: saved).launch(page: page)
        app.advance(by: .milliseconds(20))
        return app
    }

    private func screen(_ app: TestApp) -> String { app.screen.lines.joined(separator: "\n") }

    /// The first line of `ScrollPage` on screen.
    private func firstLine(_ app: TestApp) -> String? {
        app.screen.lines.first { $0.contains("line ") }.flatMap { row in
            row.range(of: "line ").map { String(row[$0.lowerBound...].prefix { $0 != " " || true }.prefix(7)) }
        }.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: The Text Cursor

    @Test("Text Cursor Shape draws a bar or an underline in place of the block")
    func cursorShape() {
        #expect(!screen(run { FieldPage() }).contains("▎"))
        #expect(screen(run([.value(.textCursorShape): "bar"]) { FieldPage() }).contains("▎"))
        #expect(screen(run([.value(.textCursorShape): "underscore"]) { FieldPage() }).contains("▁"))
    }

    /// What the focused control of `page` shows as it animates, with `saved`
    /// saved, and how long it takes: the looks of its longest animation, and
    /// its cycle in ticks. A `TestApp` holds these at the start of their
    /// cycle, so they are read from the run loop, which plays them.
    private func animation(
        _ saved: [UserSetting: SettingValue], still: Bool = false, @ViewBuilder page: @escaping () -> some View
    ) -> (looks: Int, ticks: Int) {
        let loop = RenderLoopHarness().loop(SettingsPageApp(page: { AnyView(page()) }, excluded: []))
        loop.viewPreferenceOverrides.adopt(programStore: SettingsFiles(program: saved).store, allProgramsFile: nil)
        if still { loop.viewPreferenceOverrides.host.inputTimings.textCursorBlinks = false }
        loop.render()
        loop.render()
        let runs = (loop.replayable?.runs ?? []).filter { $0.clock == .cursor }
        return (
            runs.map { Set($0.frames).count }.max() ?? 1, runs.map { $0.frames.count * $0.frameTicks }.max() ?? 0
        )
    }

    @Test("Text Cursor Animation blinks between two looks, pulses through several, or holds still")
    func cursorAnimation() {
        #expect(animation([.value(.textCursorAnimation): "none"]) { FieldPage() }.looks == 1)
        #expect(animation([.value(.textCursorAnimation): "blink"]) { FieldPage() }.looks == 2)
        #expect(animation([:]) { FieldPage() }.looks > 2, "pulses by default")
    }

    @Test("Text Cursor Speed makes its cycle shorter or longer")
    func cursorSpeed() {
        let usual = animation([:]) { FieldPage() }.ticks
        let fast = animation([.value(.textCursorSpeed): 2]) { FieldPage() }.ticks
        let slow = animation([.value(.textCursorSpeed): 0.5]) { FieldPage() }.ticks
        #expect(fast < usual && usual < slow, "\(fast) \(usual) \(slow)")
    }

    @Test("A cursor animation the person chose goes over the computer's own that doesn't blink")
    func cursorAnimationOverHost() {
        #expect(animation([:], still: true) { FieldPage() }.looks == 1)
        #expect(animation([.value(.textCursorAnimation): "blink"], still: true) { FieldPage() }.looks == 2)
    }

    @Test("Terminal Cursor Follows Focus shows the terminal's cursor on the control, and hides it again once off")
    func cursorFollowsFocus() {
        let app = run([.value(.textCursorFollowsFocus): "shown"]) { ScrollPage() }
        #expect(app.headless.cursorVisible)
        app.headless.viewPreferenceOverrides.choose(.value(.textCursorFollowsFocus), "off")
        app.advance(by: .milliseconds(20))
        #expect(!app.headless.cursorVisible)
        app.headless.viewPreferenceOverrides.choose(.value(.textCursorFollowsFocus), "shown")
        app.advance(by: .milliseconds(20))
        #expect(app.headless.cursorVisible, "and shows it again with nothing else changed")
    }

    // MARK: The Focus, and the Pointer

    @Test("Breathing Speed makes the focused control's breath shorter or longer")
    func breathingSpeed() {
        let usual = animation([:]) { ScrollPage() }.ticks
        let fast = animation([.value(.focusBreathingSpeed): 2]) { ScrollPage() }.ticks
        let slow = animation([.value(.focusBreathingSpeed): 0.5]) { ScrollPage() }.ticks
        #expect(0 < fast && fast < usual && usual < slow, "\(fast) \(usual) \(slow)")
    }

    @Test("Double-Click Within decides whether a slow second click makes a double-click")
    func doubleClick() throws {
        /// What is left of "alpha beta" after two clicks `gap` apart on
        /// "beta", then a letter typed over what they selected.
        func typedOver(_ saved: [UserSetting: SettingValue]) throws -> Bool {
            let app = run(saved) { WordsPage() }
            let word = try #require(app.screen.location(of: "beta"))
            app.click(at: word)
            app.advance(by: .milliseconds(700))
            app.click(at: word)
            app.type("Z")
            return !screen(app).contains("beta")
        }
        #expect(try !typedOver([:]), "0.7 s is too long by default")
        #expect(try typedOver([.value(.doubleClickInterval): 1]))
    }

    @Test("Spring-Loading Delay reaches the views a drag springs open")
    func springLoading() {
        let probe = EnvironmentProbe()
        withExtendedLifetime(run([.value(.springLoadingDelay): 2]) { ProbePage(probe: probe) }) {}
        #expect(probe.environment.springLoadingDelay == .seconds(2))
    }

    // MARK: Scrolling

    @Test("Show Scroll Bars: beside the content while there is more, over it on hover, always, or never")
    func scrollBarsShown() {
        let shown = UserSetting.value(.scrollBarsShown)
        #expect(screen(run { ScrollPage() }).contains("▼"), "beside it, by default")
        #expect(
            !screen(run([shown: "onHoverOrFocus"]) { ScrollPage() }).contains("▼"),
            "no pointer over it, and the focus elsewhere")
        #expect(screen(run([shown: "whenNeeded"]) { ScrollPage() }).contains("▼"))
        #expect(!screen(run([shown: "whenNeeded"]) { ScrollPage(lines: 3) }).contains("▼"), "all of it fits")
        #expect(screen(run([shown: "always"]) { ScrollPage(lines: 3) }).contains("▼"))
        let never = run([shown: "never"]) { ScrollPage() }
        never.press(.tab)
        #expect(never.focusedID == "scroller")
        #expect(!screen(never).contains("▼"))
    }

    @Test("Show Them As: lines of text in place of a bar")
    func indicatorStyle() {
        let saved: [UserSetting: SettingValue] = [
            .value(.scrollBarsShown): "whenNeeded", .value(.scrollIndicatorStyle): "text",
        ]
        #expect(screen(run(saved) { ScrollPage() }).contains("more lines below"))
    }

    /// `ScrollPage` with its bar beside it, and `saved` besides.
    private func barred(_ saved: [UserSetting: SettingValue]) -> TestApp {
        run([UserSetting.value(.scrollBarsShown): "whenNeeded"].merging(saved) { $1 }) { ScrollPage() }
    }

    /// The columns of `app`'s vertical bar on its row of `▼`: how many cells
    /// of the row it takes.
    private func barWidth(_ app: TestApp) -> Int {
        app.screen.lines.map { $0.count { "▼◥◤".contains($0) } }.max() ?? 0
    }

    @Test("Wide Scroll Bars are two cells wide")
    func wideBars() {
        let (narrow, wide) = (barred([:]), barred([.preference(.wideScrollBars): true]))
        #expect(barWidth(narrow) == 1, "\(screen(narrow))")
        #expect(barWidth(wide) == 2, "\(screen(wide))")
    }

    @Test("Arrow Buttons: none, one at each end, or both at each end")
    func arrows() {
        let arrows = UserSetting.value(.scrollBarArrows)
        func count(_ value: SettingValue) -> Int { screen(barred([arrows: value])).count { "▲▼".contains($0) } }
        #expect(count("none") == 0)
        #expect(count("single") == 2)
        #expect(count("double") == 4)
    }

    @Test("Scroller Shows How Much Is Visible: off, the thumb is as short for a short page as for a long one")
    func proportionalThumb() {
        func rows(_ on: Bool, lines: Int) -> [String] {
            run([.value(.scrollBarsShown): "whenNeeded", .preference(.proportionalScrollThumb): .bool(on)]) {
                ScrollPage(lines: lines)
            }.screen.styledLines.map { $0.replacing(/line \d+/, with: "") }
        }
        #expect(rows(true, lines: 9) != rows(true, lines: 400))
        #expect(rows(false, lines: 9) == rows(false, lines: 400))
    }

    @Test("Click in Scroll Bar Goes To: the next page, or the spot clicked")
    func barClick() throws {
        func firstLineAfterClick(_ value: SettingValue) throws -> String? {
            let app = barred([.value(.scrollBarClick): value])
            let end = try #require(app.screen.location(of: "▼"))
            app.click(at: CellPoint(x: end.x, y: end.y - 1))
            return firstLine(app)
        }
        let (page, jump) = (try firstLineAfterClick("page"), try firstLineAfterClick("jump"))
        #expect(page == "line 7" || page == "line 8", "\(page ?? "none")")
        #expect(jump != page && jump != "line 0", "\(jump ?? "none")")
    }

    @Test("Lines for Each Wheel Step, in a scroll view and in a text editor")
    func wheel() throws {
        let app = run { ScrollPage() }
        try app.scroll(.down, over: "line 3")
        #expect(firstLine(app) == "line 3")
        let one = run([.value(.wheelScrollLines): 1]) { ScrollPage() }
        try one.scroll(.down, over: "line 3")
        #expect(firstLine(one) == "line 1")
        let editor = run([.value(.wheelScrollLines): 5]) { EditorPage() }
        try editor.scroll(.down, over: "row 2")
        #expect(screen(editor).contains("row 5") && !screen(editor).contains("row 4"), "\(screen(editor))")
    }

    @Test("Smooth Scrolling with Keys glides to where a key scrolls")
    func smoothKeys() {
        func afterPageDown(_ saved: [UserSetting: SettingValue]) -> (first: String?, last: String?) {
            let app = run(saved) { ScrollPage() }
            app.press(.tab)
            app.press(.pageDown)
            let first = firstLine(app)
            app.advance(by: .seconds(3))
            return (first, firstLine(app))
        }
        let (jumped, glided) = (afterPageDown([:]), afterPageDown([.preference(.smoothKeyScrolling): true]))
        #expect(jumped.first == jumped.last)
        #expect(glided.first != glided.last && glided.last == jumped.last, "\(glided) \(jumped)")
    }

    // MARK: Tooltips

    @Test("Show Tooltips: under the pointer, on the focus too, or never")
    func tooltipTrigger() throws {
        func showsHelp(_ value: SettingValue, hovering: Bool) throws -> Bool {
            let app = run([.value(.tooltipTrigger): value]) { HelpPage() }
            if hovering { try app.hover(over: "Helped") } else { app.press(.tab) }
            app.advance(by: .seconds(2))
            return screen(app).contains("SOME HELP")
        }
        #expect(try showsHelp("automatic", hovering: true))
        #expect(try !showsHelp("automatic", hovering: false))
        #expect(try showsHelp("onFocus", hovering: false))
        #expect(try !showsHelp("never", hovering: true))
    }

    @Test("The tooltip delay, and whether it shows in a bubble or in the status bar")
    func tooltipDelayAndStyle() throws {
        func rows(_ saved: [UserSetting: SettingValue], after wait: Duration) throws -> Int? {
            let app = run(saved) { HelpPage() }
            try app.hover(over: "Helped")
            app.advance(by: wait)
            return app.screen.lines.firstIndex { $0.contains("SOME HELP") }
        }
        #expect(try rows([:], after: .seconds(1)) != nil)
        #expect(try rows([.value(.tooltipDelay): 2], after: .seconds(1)) == nil)
        #expect(try rows([.value(.tooltipDelay): 2], after: .seconds(3)) != nil)
        let inBar = try #require(try rows([.value(.tooltipStyle): "statusBar"], after: .seconds(1)))
        #expect(try inBar > #require(try rows([:], after: .seconds(1))), "at the foot of the window")
    }

    // MARK: The Terminal

    @Test("High-Resolution Pictures, off, draws in characters where the terminal has pixels")
    func pictures() {
        let probe = EnvironmentProbe()
        withExtendedLifetime(run([.preference(.pictures): false]) { ProbePage(probe: probe) }) {}
        #expect(!probe.environment.terminalGraphics)
    }

    @Test("Links the Terminal Can Open, off, sends the terminal no link")
    func links() {
        func sendsLink(_ saved: [UserSetting: SettingValue]) -> Bool {
            TerminalHyperlink.withSupport(true) {
                run(saved) { Link("site", destination: .init(string: "https://example.com")!) }
                    .screen.styledLines.contains { $0.contains("https://example.com") }
            }
        }
        #expect(sendsLink([:]))
        #expect(!sendsLink([.preference(.terminalLinks): false]))
    }

    @Test("Alert Sound, off, never rings the bell; Desktop Notifications, off, rings it instead of posting")
    func attention() {
        func attended(_ saved: [UserSetting: SettingValue], posts: Bool) -> (bells: Int, posted: [String]) {
            let app = run(saved) { ProbePage(probe: EnvironmentProbe()) }
            app.services.terminalFeatures = TerminalFeatures(showsProgress: false, postsNotifications: posts)
            app.press(.enter)
            app.advance(by: .milliseconds(20))
            return (app.bellsRung, app.desktopNotifications)
        }
        #expect(attended([:], posts: false).bells == 1)
        #expect(attended([.preference(.alertSound): false], posts: false).bells == 0)
        #expect(attended([:], posts: true) == (0, ["LOOK"]))
        #expect(attended([.preference(.desktopNotifications): false], posts: true) == (1, []))
    }
}
