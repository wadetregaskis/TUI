//  🖥️ TUI — A Terminal UI framework for Swift
//  HiddenViewHelpTests.swift
//
//  A view inside `.hidden()` has no tooltip, as SwiftUI's has none (measured
//  on macOS 15.8.3: `Tools/SwiftUIProbes/What a hidden view keeps (Q-B)/`):
//  its help reaches no one's help key, status-bar hint or tooltip. A help
//  inside a hidden subtree within a focused `.focusable()` view was that
//  view's help for the help key, because the stop gathers the help its
//  content draws (`EnvironmentValues.focusStopHelp`) and a hidden view's
//  content still draws (Q-B, 2026-12-14). Its status-bar items stay, as
//  SwiftUI keeps a hidden view's toolbar items (measured there too).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
import TUITesting

/// A focusable card with a help inside it, hidden or not, and maybe one on
/// the card itself, in an app with the tooltips in the status bar or floated.
private struct CardApp: App {
    var hides = true
    var outerHelp = false
    var style: TooltipStyle = .popover
    var trigger: TooltipTrigger = .automatic

    init() {}

    init(hides: Bool, outerHelp: Bool = false, style: TooltipStyle = .popover, trigger: TooltipTrigger = .automatic) {
        self.hides = hides
        self.outerHelp = outerHelp
        self.style = style
        self.trigger = trigger
    }

    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 0) {
                Button("first") {}
                card
                Spacer()
            }
            .tooltipStyle(style)
            .environment(\.tooltipTrigger, trigger)
            .tooltipDelay(0)
        }
    }

    @ViewBuilder private var card: some View {
        let inner = HStack(spacing: 1) {
            Text(verbatim: "card")
            if hides {
                Text(verbatim: "secret").help("INNER TIP").hidden()
            } else {
                Text(verbatim: "secret").help("INNER TIP")
            }
        }
        .focusable()
        if outerHelp { inner.help("OUTER TIP") } else { inner }
    }
}

/// A text with status-bar items, hidden or not, in an app with a status bar.
private struct ItemsApp: App {
    var hides = true

    init() {}

    init(hides: Bool) { self.hides = hides }

    var body: some Scene {
        WindowGroup {
            VStack {
                Text(verbatim: "shown")
                if hides {
                    Text(verbatim: "subject").statusBarItems { StatusBarItem(shortcut: "r", label: "refresh") }.hidden()
                } else {
                    Text(verbatim: "subject").statusBarItems { StatusBarItem(shortcut: "r", label: "refresh") }
                }
            }
            .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
        }
    }
}

@MainActor
@Suite("A hidden view's help reaches no one")
struct HiddenViewHelpTests {
    @Test("A help inside a hidden subtree is not the focused view's help for the help key", arguments: [true, false])
    func helpKey(hides: Bool) {
        let app = TestApp(CardApp(hides: hides), width: 40, height: 12)
        app.press(.tab)
        #expect(app.focusedID?.hasPrefix("focusable") == true, "the card has the focus: \(app.focusedID ?? "none")")
        app.type("?")
        // The control: shown, the help inside is the card's.
        #expect(app.screen.contains("INNER TIP") == !hides, "\(app.screen.lines)")
    }

    @Test("A hidden help does not stand in front of the focused view's own")
    func outerHelpStays() {
        let app = TestApp(CardApp(hides: true, outerHelp: true), width: 40, height: 12)
        app.press(.tab)
        app.type("?")
        #expect(app.screen.contains("OUTER TIP"), "\(app.screen.lines)")
        #expect(!app.screen.contains("INNER TIP"), "\(app.screen.lines)")
    }

    @Test(
        "Nor is it the status bar's hint, by the help key or on the focus",
        arguments: [TooltipTrigger.automatic, .onFocus], [true, false])
    func statusBar(trigger: TooltipTrigger, hides: Bool) {
        let app = TestApp(CardApp(hides: hides, style: .statusBar, trigger: trigger), width: 40, height: 12)
        app.press(.tab)
        app.advance(by: .seconds(1))
        app.type("?")
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("INNER TIP") == !hides, "\(trigger): \(app.screen.lines)")
    }

    @Test(
        "Nor a tooltip, under the pointer or with every tooltip shown",
        arguments: [TooltipTrigger.automatic, .always], [true, false])
    func tooltip(trigger: TooltipTrigger, hides: Bool) throws {
        let app = TestApp(CardApp(hides: hides, trigger: trigger), width: 40, height: 12)
        let card = try #require(app.screen.location(of: "card"), "\(app.screen.lines)")
        // Where the text is, hidden or not: past "card ".
        app.hover(at: CellPoint(x: card.x + 6, y: card.y))
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("INNER TIP") == !hides, "\(trigger): \(app.screen.lines)")
    }

    @Test("A hidden view's status-bar items stay, as SwiftUI keeps its toolbar items", arguments: [true, false])
    func statusBarItemsStay(hides: Bool) {
        let app = TestApp(ItemsApp(hides: hides), width: 40, height: 8)
        #expect(app.screen.contains("subject") == !hides, "\(app.screen.lines)")
        #expect(app.screen.contains("refresh"), "\(app.screen.lines)")
    }
}
