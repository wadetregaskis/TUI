//  🖥️ TUI — A Terminal UI framework for Swift
//  CutTextTooltipTests.swift
//
//  A text that is cut to fit shows the whole of itself as a tooltip, by the
//  pointer and by the help key.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
import TUICore
import TUIForms
@testable import TUIFoundation
import TUIGestures
import TUIPresentation
import TUITesting

/// Thirty cells, on one line of a tooltip.
private let whole = "alpha bravo charlie delta echo"

/// Long enough for the default delay.
private let rest = Duration.milliseconds(700)

@MainActor
@Observable
private final class Value {
    var text = whole
    var shown = false
}

@MainActor
@Suite("A text cut to fit shows the whole of itself as a tooltip")
struct CutTextTooltipTests {
    /// An app showing `content` at the top-left corner.
    private func app(
        width: Int = 50, height: Int = 12, @ViewBuilder _ content: @escaping () -> some View
    ) -> TestApp {
        TestApp(width: width, height: height) {
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// How the text in the frame is cut.
    enum Cut: CaseIterable {
        case tail, head, middle, lines, height
    }

    @ViewBuilder
    private func cut(_ how: Cut) -> some View {
        switch how {
        case .tail: Text(whole).lineLimit(1).frame(width: 12, alignment: .leading)
        case .head: Text(whole).lineLimit(1).truncationMode(.head).frame(width: 12, alignment: .leading)
        case .middle: Text(whole).lineLimit(1).truncationMode(.middle).frame(width: 12, alignment: .leading)
        case .lines: Text(whole).lineLimit(2).frame(width: 9, alignment: .leading)
        case .height: Text(whole).frame(width: 12, height: 1, alignment: .topLeading)
        }
    }

    @Test("Under the pointer, after the delay, however it is cut", arguments: Cut.allCases)
    func pointer(how: Cut) {
        let app = app { cut(how) }
        #expect(!app.screen.contains(whole), "precondition: it is cut")
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: .milliseconds(300))
        #expect(!app.screen.contains(whole), "before the delay")
        app.advance(by: rest)
        #expect(app.screen.contains(whole), "\(app.screen)")
        app.hover(at: CellPoint(x: 40, y: 0))
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains(whole), "the pointer has left")
    }

    @Test("A text shown whole shows none, and the space beside a cut one is not it")
    func notCut() {
        let app = app(width: 60) {
            Text(whole)
            Text(whole).lineLimit(1).frame(width: 9, alignment: .leading)
        }
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: rest)
        #expect(app.screen.lines.filter { $0.contains(whole) }.count == 1, "\(app.screen)")
        app.hover(at: CellPoint(x: 20, y: 1))
        app.advance(by: rest)
        #expect(app.screen.lines.filter { $0.contains(whole) }.count == 1, "\(app.screen)")
    }

    @Test("Help on it or round it is shown instead, whatever its delay; help with no words is none")
    func help() {
        let on = app { cut(.tail).help("HELP") }
        on.hover(at: CellPoint(x: 2, y: 0))
        on.advance(by: rest)
        #expect(on.screen.contains("HELP") && !on.screen.contains(whole), "\(on.screen)")

        let round = app { VStack { cut(.tail) }.padding(1).help("HELP") }
        round.hover(at: CellPoint(x: 2, y: 1))
        round.advance(by: rest)
        #expect(round.screen.contains("HELP") && !round.screen.contains(whole), "\(round.screen)")

        let slow = app { cut(.tail).help("HELP").tooltipDelay(5) }
        slow.hover(at: CellPoint(x: 2, y: 0))
        slow.advance(by: rest)
        #expect(!slow.screen.contains("HELP") && !slow.screen.contains(whole), "\(slow.screen)")

        let empty = app { cut(.tail).help("") }
        empty.hover(at: CellPoint(x: 2, y: 0))
        empty.advance(by: rest)
        #expect(empty.screen.contains(whole), "\(empty.screen)")
    }

    @Test("Nothing where tooltips are off, or the text is redacted")
    func silenced() {
        for app in [app { cut(.tail).tooltips(.never) }, app { cut(.tail).redacted(reason: .placeholder) }] {
            app.hover(at: CellPoint(x: 2, y: 0))
            app.advance(by: rest)
            #expect(!app.screen.contains("charlie"), "\(app.screen)")
            #expect(app.screen.lines.allSatisfy { !$0.contains("╭") && !$0.contains("┌") }, "\(app.screen)")
        }
    }

    @Test("What a text's data holds is shown as the text shows it")
    func sanitised() {
        let app = app {
            Text(verbatim: "\u{1B}[31mroses are red\u{1B}[0m, \u{7}violets").lineLimit(1).frame(width: 8, alignment: .leading)
            Text(verbatim: "日本語のとても長い文字列です").lineLimit(1).frame(width: 7, alignment: .leading)
            Text("shouted aloud").textCase(.uppercase).lineLimit(1).frame(width: 7, alignment: .leading)
        }
        for (row, words) in ["roses are red, violets", "日本語のとても長い文字列です", "SHOUTED ALOUD"].enumerated() {
            app.hover(at: CellPoint(x: 1, y: row))
            app.advance(by: rest)
            #expect(app.screen.contains(words), "\(app.screen)")
        }
    }

    @Test("A layer over it takes the pointer where it draws, and only there")
    func covered() {
        let app = app {
            ZStack(alignment: .topLeading) {
                Text(whole).lineLimit(1).frame(width: 20, alignment: .leading)
                Text("XXXX")
            }
        }
        app.hover(at: CellPoint(x: 1, y: 0))
        app.advance(by: rest)
        #expect(!app.screen.contains(whole), "\(app.screen)")
        app.hover(at: CellPoint(x: 10, y: 0))
        app.advance(by: rest)
        #expect(app.screen.contains(whole), "\(app.screen)")
    }

    @Test("Under a sheet or a popover it shows nothing, and in one it shows")
    func presented() {
        let value = Value()
        let app = TestApp(width: 50, height: 12) {
            VStack(alignment: .leading, spacing: 0) {
                cut(.tail)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .sheet(isPresented: Binding(get: { value.shown }, set: { value.shown = $0 })) {
                Text("in the sheet there is more to say").lineLimit(1).frame(width: 14, alignment: .leading)
            }
        }
        value.shown = true
        app.advance(by: rest)
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: rest)
        #expect(!app.screen.contains(whole), "\(app.screen)")
        #expect(throws: Never.self) { try app.hover(over: "in the sheet") }
        app.advance(by: rest)
        #expect(app.screen.contains("in the sheet there is more to say"), "\(app.screen)")
    }

    @Test("Scrolled, it is where it is drawn, and served from a memo it still answers")
    func scrolled() {
        let app = app(height: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<20, id: \.self) { index in
                        Text("row \(index) \(whole)").lineLimit(1).frame(width: 12, alignment: .leading)
                    }
                }
            }
        }
        app.scroll(.down, by: 1, at: CellPoint(x: 2, y: 2))
        app.advance(by: rest)
        let row = app.screen.lines[2].split(separator: " ").dropFirst().first.map(String.init) ?? "?"
        app.hover(at: CellPoint(x: 3, y: 2))
        app.advance(by: rest)
        #expect(app.screen.contains("row \(row) \(whole)"), "\(app.screen)")
    }

    @Test("A value that changes under the pointer keeps its tooltip, with the new words", arguments: TooltipStyle.allCases)
    func changes(style: TooltipStyle) {
        let value = Value()
        let app = app {
            Text(value.text).lineLimit(1).frame(width: 9, alignment: .leading).tooltipStyle(style)
        }
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: rest)
        #expect(app.screen.contains(whole))
        value.text = "foxtrot golf hotel"
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("foxtrot golf hotel"), "\(app.screen)")
        app.hover(at: CellPoint(x: 40, y: 5))
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains("foxtrot golf hotel"), "\(app.screen)")
    }

    @Test("In the status bar, where a subtree's tooltips go there", arguments: [false, true])
    func statusBar(atFoot: Bool) {
        let app = TestApp(width: 50, height: 6) {
            cut(.tail).tooltipStyle(.statusBar)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atFoot ? .bottomLeading : .topLeading)
        }
        let row = app.screen.lines.firstIndex { $0.contains("alpha") } ?? -1
        app.hover(at: CellPoint(x: 2, y: row))
        // Up, and up still: at the foot, the bar's row moves the text away
        // from under the pointer that asked for it.
        for _ in 0..<3 {
            app.advance(by: rest)
            #expect(app.screen.contains(whole), "\(app.screen)")
        }
        app.hover(at: CellPoint(x: 40, y: 0))
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains(whole), "\(app.screen)")
    }

    @Test("The help key shows what the focused control cut: a button's title, and its label")
    func helpKey() {
        for app in [
            app { Button(whole) {}.frame(width: 14, alignment: .leading) },
            app { Button {} label: { Text(whole).lineLimit(1) }.frame(width: 14, alignment: .leading) },
        ] {
            #expect(!app.screen.contains(whole), "precondition: it is cut\n\(app.screen)")
            #expect(app.press(.character("?")))
            app.advance(by: .milliseconds(50))
            #expect(app.screen.contains(whole), "\(app.screen)")
            #expect(app.press(.character("?")))
            app.advance(by: .milliseconds(50))
            #expect(!app.screen.contains(whole), "\(app.screen)")
        }
        let short = app { Button("short") {} }
        #expect(!short.press(.character("?")), "nothing is cut, so the key is not taken")
    }

    @Test("With tooltips that show at the focus, the focused control's cut title does")
    func onFocus() {
        let app = app { Button(whole) {}.frame(width: 14, alignment: .leading).tooltips(.onFocus) }
        app.advance(by: rest)
        #expect(app.screen.contains(whole), "\(app.screen)")
    }

    @Test("A text of any length is shown in what room there is, and says where it stops")
    func long() {
        let words = (0..<400).map { "w\($0)" }.joined(separator: " ")
        let app = app(width: 40, height: 10) { Text(words).lineLimit(1) }
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: rest)
        #expect(app.screen.contains("w40"), "\(app.screen)")
        #expect(app.screen.lines.dropFirst().contains { $0.contains("…") }, "\(app.screen)")
        #expect(app.screen.lines.last.map { !$0.contains("w") } == true, "its border is whole:\n\(app.screen)")
    }

    @Test("A panel that has to cover the text it is for stays up")
    func noRoom() {
        let app = app(width: 34, height: 3) { cut(.tail) }
        app.hover(at: CellPoint(x: 2, y: 0))
        app.advance(by: rest)
        for _ in 0..<5 {
            #expect(app.screen.contains(whole), "\(app.screen)")
            app.advance(by: .milliseconds(200))
        }
    }

    @Test("A drag has no tooltip, help's or a cut text's, until the pointer moves with no button held", arguments: [false, true])
    func drag(ontoCutText: Bool) {
        let help = "A tooltip of OTHER"
        let shown = ontoCutText ? whole : help
        let app = app {
            Text("HANDLE").help("How to drag it").gesture(DragGesture(minimumDistance: 1).onChanged { _ in })
            if ontoCutText { cut(.tail) } else { Text("OTHER").help(help) }
        }
        func send(_ phase: MousePhase, _ x: Int, _ y: Int) {
            app.mouse(MouseEvent(button: phase == .moved ? .none : .left, phase: phase, x: x, y: y))
        }
        app.hover(at: CellPoint(x: 1, y: 0))
        app.advance(by: rest)
        #expect(app.screen.contains("How to drag it"), "precondition: help is up\n\(app.screen)")
        send(.pressed, 1, 0)
        app.advance(by: rest)
        #expect(app.screen.contains("How to drag it"), "a press on its own leaves it\n\(app.screen)")
        send(.dragged, 2, 0)
        #expect(!app.screen.contains("How to drag it"), "the drag's first cell sends it away\n\(app.screen)")
        send(.dragged, 2, 1)
        app.advance(by: .seconds(3))
        #expect(!app.screen.contains(shown), "none opens under a drag\n\(app.screen)")
        send(.released, 2, 1)
        app.advance(by: .seconds(3))
        #expect(!app.screen.contains(shown), "nor where it was let go, before a move\n\(app.screen)")
        send(.moved, 3, 1)
        app.advance(by: rest)
        #expect(app.screen.contains(shown), "\(app.screen)")
    }

    @Test("A panel's title cut to its border ends in an ellipsis, and shows the whole of itself")
    func panelTitle() {
        let title = "com.apple.WebKit.WebContent · 12345"
        let app = TestApp(width: 40, height: 9) {
            VStack(alignment: .leading, spacing: 0) {
                Panel(title) { Text("x") }.frame(width: 24)
                Panel("short") { Text("x") }.frame(width: 24)
            }
        }
        let line = app.screen.lines.first { $0.contains("com.apple") } ?? ""
        #expect(line.contains("com.apple.WebKit.W…"), "\(app.screen)")
        #expect(line.contains("╮"), "\(app.screen)")
        app.hover(at: app.screen.location(of: "com.apple") ?? CellPoint(x: 0, y: 0))
        app.advance(by: rest)
        #expect(app.screen.contains(title), "\(app.screen)")
        app.hover(at: app.screen.location(of: "short") ?? CellPoint(x: 0, y: 0))
        app.advance(by: rest)
        #expect(app.screen.locations(of: "short").count == 1, "\(app.screen)")
    }

    @Test("The pointer's moves are reported where a text is cut, and never where the mouse is off")
    func reporting() {
        #expect(app { cut(.tail) }.mouseReporting.motion)
        #expect(!app { Text("short") }.mouseReporting.motion)
        #expect(!app { cut(.tail).mouseSupport(.disabled) }.mouseReporting.motion)
    }
}
