//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarStateItemTests.swift
//
//  A status bar item that is on or off: it draws its state's mark, and its key
//  and a click on it flip it. And any item disabled: still drawn, dimmed, with
//  its state, its key and a click doing nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

@MainActor
private final class Switches {
    var wraps = true
    var follows = false
    var runs = 0
    var wrap: Binding<Bool> { Binding(get: { self.wraps }, set: { self.wraps = $0 }) }
    var follow: Binding<Bool> { Binding(get: { self.follows }, set: { self.follows = $0 }) }
}

/// A page whose bar has an item on, one off and disabled, and plain ones; the
/// page's own body never reads the state.
private struct BarPage: View {
    let switches: Switches
    @State private var pins = false

    var body: some View {
        Text("page")
            .statusBarItems {
                StatusBarItem(shortcut: "w", label: "wrap", isOn: switches.wrap)
                StatusBarItem(shortcut: "f", label: "follow", isOn: switches.follow).disabled()
                StatusBarItem(shortcut: "p", label: "pin", isOn: $pins)
                StatusBarItem(shortcut: "r", label: "run") { switches.runs += 1 }
                StatusBarItem(shortcut: "x", label: "stop") { switches.runs += 100 }.disabled()
            }
            .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
    }
}

@MainActor
@Suite("A status bar item that is on or off, and a disabled one")
struct StatusBarStateItemTests {
    private func launched(_ switches: Switches) -> TestApp {
        let app = TestApp(width: 80, height: 8) { BarPage(switches: switches) }
        app.advance(by: .milliseconds(40))
        return app
    }

    private func press(_ character: Character, in app: TestApp, phase: KeyEvent.Phase = .press) {
        app.send(KeyEvent(key: .character(character), phase: phase))
        app.advance(by: .milliseconds(40))
    }

    // MARK: On and off

    @Test("It draws its state's mark between its key and its label, and its key flips it")
    func keyFlips() {
        let switches = Switches()
        let app = launched(switches)
        #expect(app.screen.contains("W ■ wrap"), "\(app.screen)")
        press("w", in: app)
        #expect(!switches.wraps)
        #expect(app.screen.contains("W □ wrap"), "\(app.screen)")
        press("w", in: app)
        #expect(switches.wraps)
    }

    @Test("State the page's body doesn't read is drawn as it changes")
    func ownState() {
        let app = launched(Switches())
        #expect(app.screen.contains("P □ pin"), "\(app.screen)")
        press("p", in: app)
        #expect(app.screen.contains("P ■ pin"), "\(app.screen)")
    }

    @Test("A click anywhere on it flips it", arguments: ["■ wrap", "wrap", "W ■"])
    func clickFlips(place: String) throws {
        let switches = Switches()
        let app = launched(switches)
        try app.click(place)
        app.advance(by: .milliseconds(40))
        #expect(!switches.wraps)
        #expect(app.screen.contains("W □ wrap"), "\(app.screen)")
    }

    @Test("A held key flips it once")
    func heldKey() {
        let switches = Switches()
        let app = launched(switches)
        press("w", in: app)
        press("w", in: app, phase: .repeat)
        press("w", in: app, phase: .repeat)
        #expect(!switches.wraps)
    }

    @Test("Its label's room, its mark counted, in every style", arguments: [ChromeStyle.compact, .rule, .bordered])
    func styles(style: ChromeStyle) {
        let bar = StatusBar(
            items: [
                StatusBarItem(shortcut: "w", label: "wrap", isOn: .constant(true)),
                StatusBarItem(shortcut: "f", label: "follow", isOn: .constant(false)),
            ], style: style, alignment: .leading)
        for width in 1...40 {
            let context = RenderContext(availableWidth: width, availableHeight: 5, tuiContext: TUIContext())
                .isolatingRenderCache()
            let lines = renderToBuffer(bar, context: context).lines.map(\.stripped)
            let text = lines.joined(separator: "\n")
            for line in lines { #expect(line.strippedLength <= width, "\(width):\n\(text)") }
            // Whole or not at all: a mark cut from its label says nothing.
            #expect(text.contains("■") == text.contains("W ■ wrap"), "\(width):\n\(text)")
            #expect(text.contains("□") == text.contains("F □ follow"), "\(width):\n\(text)")
        }
    }

    @Test("In ASCII its mark is a toggle's there")
    func ascii() {
        let bar = StatusBar(items: [StatusBarItem(shortcut: "w", label: "wrap", isOn: .constant(false))])
            .environment(\.toggleCharacterSet, .ascii)
        let context = RenderContext(availableWidth: 40, availableHeight: 5, tuiContext: TUIContext())
            .isolatingRenderCache()
        #expect(renderToBuffer(bar, context: context).lines.contains { $0.stripped.contains("W [ ] wrap") })
    }

    @Test("Its key still flips it where the bar has no room for it")
    func droppedKeyWorks() {
        let switches = Switches()
        let app = TestApp(width: 6, height: 8) { BarPage(switches: switches) }
        app.advance(by: .milliseconds(40))
        #expect(!app.screen.contains("wrap"), "\(app.screen)")
        press("w", in: app)
        #expect(!switches.wraps)
        press("x", in: app)
        #expect(switches.runs == 0, "and a disabled one's still does nothing")
    }

    // MARK: Disabled

    @Test("A disabled item is drawn with its state, dimmer, and neither its key nor a click does anything")
    func disabledState() throws {
        let switches = Switches()
        let app = launched(switches)
        #expect(app.screen.contains("F □ follow"), "\(app.screen)")
        press("f", in: app)
        try app.click("follow")
        app.advance(by: .milliseconds(40))
        #expect(!switches.follows)
        let enabled = try #require(app.screen.style(of: "wrap"))
        let disabled = try #require(app.screen.style(of: "follow"))
        #expect(disabled.foreground != enabled.foreground || disabled.isFaint, "\(disabled) beside \(enabled)")
        let place = try #require(app.screen.location(of: "F □ follow"))
        #expect(app.screen.style(at: place)?.foreground == disabled.foreground, "its key is as dim as its label")
    }

    @Test("A plain item can be disabled the same way")
    func disabledPlain() throws {
        let switches = Switches()
        let app = launched(switches)
        press("x", in: app)
        try app.click("stop")
        #expect(switches.runs == 0)
        press("r", in: app)
        #expect(switches.runs == 1, "the one beside it works")
    }

    @Test("A disabled item isn't underlined under the pointer, as one that can be clicked is")
    func disabledHover() throws {
        let app = launched(Switches())
        try app.hover(over: "wrap")
        app.advance(by: .milliseconds(40))
        #expect(app.screen.style(of: "wrap")?.underline != nil, "precondition: an enabled one is")
        try app.hover(over: "follow")
        app.advance(by: .milliseconds(40))
        #expect(app.screen.style(of: "follow")?.underline == nil)
    }

    @Test("A disabled item keeps its key: what else has the key doesn't get it, and neither rings the bell")
    func disabledKeepsItsKey() {
        let harness = InputChainHarness(width: 40, height: 3)
        harness.statusBar.setItems([StatusBarItem(shortcut: Shortcut.quit, label: "close") {}.disabled()])
        #expect(harness.handler.handle(KeyEvent(key: .character("q"), ctrl: true)))
        #expect(harness.quits == 0)
    }

    @Test("F1's list leaves a disabled item out, and doesn't name its key for something else")
    func disabledIsNotListed() {
        let harness = InputChainHarness(width: 40, height: 3)
        harness.statusBar.setItems([
            StatusBarItem(shortcut: Shortcut.quit, label: "close") {}.disabled(),
            StatusBarItem(shortcut: "w", label: "wrap", isOn: .constant(true)),
        ])
        let rows = harness.handler.shortcutOverlayListing().sections.flatMap(\.rows)
        #expect(!rows.contains { $0.title == "close" || $0.keys.contains("⌃Q") }, "\(rows)")
        #expect(rows.contains { $0.title == "wrap" && $0.keys == ["W"] }, "\(rows)")
    }

    @Test("`disabled(false)` is an item as it was, and an item says which it is")
    func properties() {
        let switches = Switches()
        let item = StatusBarItem(shortcut: "w", label: "wrap", isOn: switches.wrap)
        #expect(item.isOn == true && item.isEnabled && item.hasAction)
        #expect(!item.disabled().isEnabled && item.disabled().isOn == true)
        #expect(item.disabled().disabled(false).isEnabled)
        item.disabled().execute()
        #expect(switches.wraps)
        item.execute()
        #expect(item.isOn == false, "the state as it is now")
        #expect(StatusBarItem(shortcut: "q", label: "quit").isOn == nil)
    }

    @Test("Where colour can't say it, a disabled item is faint, and the one beside it isn't")
    func withoutColour() {
        ColorDepth.withCurrent(.noColor) {
            let app = launched(Switches())
            #expect(app.screen.style(of: "follow")?.isFaint == true, "\(app.screen)")
            #expect(app.screen.style(of: "wrap")?.isFaint == false)
            #expect(app.screen.contains("F □ follow"))
        }
    }
}
