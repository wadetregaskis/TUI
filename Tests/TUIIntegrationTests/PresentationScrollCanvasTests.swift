//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationScrollCanvasTests.swift
//
//  A presentation is attached inside the content that presents it and drawn
//  over the screen. It used to inherit the canvas a scroll view published for
//  that content — the viewport, the whole-width mark, the visible window, the
//  content's origin — so a sheet presented from a horizontal strip laid itself
//  out as if it were the strip. These pin that it starts clean — and that it
//  leaves behind the trailing lines a `LabeledContent`'s value asks of its
//  own text, which a popover in the value inherited too.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIForms
@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
private final class CanvasLog {
    var isUp = false
    /// What each render of the presented content saw: the whole-width mark, and
    /// whether a viewport was published.
    var seen: [(wholeWidth: Bool, viewport: Bool)] = []
    /// Whether each render of the presented content was still marked as inside
    /// the strip's content — the origin a lazy stack asks to learn it is nested
    /// in scroll content, and so must be measured over every row it reaches.
    var markedOrigin: [Bool] = []
}

/// Records the scroll canvas it is drawn in.
private struct CanvasSpy: View {
    let log: CanvasLog
    @Environment(\.asksWholeContentWidth) private var wholeWidth
    @Environment(\.scrollViewportSize) private var viewport

    var body: some View {
        log.seen.append((wholeWidth, viewport != nil))
        return OriginSpy(log: log)
    }
}

/// Records the content origin its context carries — a field of the context,
/// not an environment value, so only a `Renderable` can see it.
private struct OriginSpy: View, Renderable {
    let log: CanvasLog
    var body: Never { fatalError("OriginSpy renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        log.markedOrigin.append(context.scrollContentOriginDepth != 0)
        return FrameBuffer(text: "presented")
    }
}

/// A horizontal strip that presents from inside its content.
private struct StripApp: App {
    let log: CanvasLog
    let popover: Bool

    init() { self.init(log: CanvasLog(), popover: false) }
    init(log: CanvasLog, popover: Bool) {
        self.log = log
        self.popover = popover
    }

    var body: some Scene {
        WindowGroup {
            ScrollView(.horizontal) {
                strip
            }
        }
    }

    @ViewBuilder private var strip: some View {
        let isUp = Binding(get: { log.isUp }, set: { log.isUp = $0 })
        let content = Text(String(repeating: "x", count: 80))
        if popover {
            content.popover(isPresented: isUp) { CanvasSpy(log: log) }
        } else {
            content.sheet(isPresented: isUp) { CanvasSpy(log: log) }
        }
    }
}

/// The BUGS13 lane's second review's input: a `LabeledContent` whose value
/// presents two lines of text, in a popover or a sheet.
private struct LabeledValueApp: App {
    let log: CanvasLog
    let popover: Bool

    init() { self.init(log: CanvasLog(), popover: false) }
    init(log: CanvasLog, popover: Bool) {
        self.log = log
        self.popover = popover
    }

    var body: some Scene {
        WindowGroup {
            LabeledContent("Server") { value }
        }
    }

    @ViewBuilder private var value: some View {
        let isUp = Binding(get: { log.isUp }, set: { log.isUp = $0 })
        let details = Text("first line\na much longer second line")
        if popover {
            Text("Details").popover(isPresented: isUp) { details }
        } else {
            Text("Details").sheet(isPresented: isUp) { details }
        }
    }
}

@MainActor
@Suite("Presentations start outside the scroll canvas")
struct PresentationScrollCanvasTests {
    @Test("A sheet or popover presented from a horizontal scroll view sees no scroll canvas", arguments: [false, true])
    func presentedContentLeavesTheCanvas(popover: Bool) {
        let log = CanvasLog()
        let app = TestApp(StripApp(log: log, popover: popover), width: 40, height: 16)
        app.frame(atNanos: 0)
        log.isUp = true
        app.frame(atNanos: 16_666_667)
        app.frame(atNanos: 33_333_334)
        #expect(!log.seen.isEmpty, "precondition: the presented content was drawn")
        #expect(
            log.seen.allSatisfy { !$0.wholeWidth && !$0.viewport },
            "the presented content inherited the strip's canvas: \(log.seen)")
        #expect(!log.markedOrigin.isEmpty, "precondition: the presented content was rendered")
        #expect(
            !log.markedOrigin.contains(true),
            "the presented content was marked as inside the strip's content")
    }

    /// Found by the BUGS13 lane's second review: the automatic
    /// `LabeledContent` style trailed its value's lines with
    /// `.multilineTextAlignment(.trailing)` on the whole content, and a
    /// presentation inherits its presenter's environment, so a popover or a
    /// sheet presented from the value ended each of its lines at its trailing
    /// edge. The value's trailing lines are its own drawing's.
    @Test("A popover or sheet presented from a LabeledContent's value leads its lines", arguments: [false, true])
    func presentedFromAValueLeads(popover: Bool) throws {
        let log = CanvasLog()
        let app = TestApp(LabeledValueApp(log: log, popover: popover), width: 50, height: 16)
        app.frame(atNanos: 0)
        log.isUp = true
        app.frame(atNanos: 16_666_667)
        app.frame(atNanos: 33_333_334)
        let lines = app.screen.lines
        func start(of text: String) -> Int? {
            lines.lazy.compactMap { line in
                line.range(of: text).map { line.distance(from: line.startIndex, to: $0.lowerBound) }
            }.first
        }
        let first = try #require(start(of: "first line"), "precondition: presented: \(lines)")
        #expect(first == start(of: "a much longer second line"), "its lines trail: \(lines)")
    }
}
