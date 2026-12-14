//  🖥️ TUI — A Terminal UI framework for Swift
//  FillingButtonLabelMeasureTests.swift
//
//  A button with a `@ViewBuilder` label is sized by drawing its row, unless
//  the row's measure gives an answer the drawing must agree with. A row that
//  fills its offer — a navigation link's `Text`, `Spacer`, `Text` — is now
//  one: the drawing would draw it the whole width and then ask the same
//  measure whether it fills. Drawn to be measured and drawn again to be
//  shown, the note list's links were 16.7% of `session/notes` (REBUILD-ONCE).
//  Which way a label is sized is learned for its type: one whose row did not
//  fill is only drawn, as before, since measuring a rigid label and then
//  drawing it cost a launcher 5% a frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// How many times the counter was drawn while measuring, and to be shown.
private final class DrawLog {
    var measuring = 0
    var showing = 0
}

/// A cell that counts its draws.
private struct DrawCounter: View, Renderable, Layoutable {
    let log: DrawLog

    var body: Never { fatalError("DrawCounter renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if context.isMeasuring { log.measuring += 1 } else { log.showing += 1 }
        return FrameBuffer(lines: ["*"], width: 1)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(1, 1)
    }
}

/// What the page reads: a count, written once a frame.
@Observable
private final class Ticker {
    var tick = 0
}

/// A button whose label fills its row, redrawn at every tick.
private struct LinkRowPage: View {
    let ticker: Ticker
    let log: DrawLog

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(
                action: {},
                label: {
                    HStack(spacing: 1) {
                        Text(verbatim: "note \(ticker.tick)")
                        Spacer()
                        DrawCounter(log: log)
                    }
                })
        }
    }
}

/// Whether the switching label is wide, written between frames.
@Observable
private final class Width {
    var wide = false
}

/// A button whose label fills its row only while `width` says it is wide:
/// one label type, which fills at one frame and not at another.
private struct SwitchingRowPage: View {
    let width: Width
    let log: DrawLog

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(
                action: {},
                label: {
                    HStack(spacing: 1) {
                        DrawCounter(log: log)
                        if width.wide { Spacer() }
                        Text(verbatim: "end")
                    }
                })
        }
    }
}

@MainActor
@Suite("A button whose label fills its row is sized by measuring it")
struct FillingButtonLabelMeasureTests {
    private func context(width: Int) -> RenderContext {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        return RenderContext(availableWidth: width, availableHeight: 4, environment: environment, tuiContext: tui)
    }

    @Test("Its label is drawn to be shown, never to be measured")
    func notDrawnToMeasure() {
        let ticker = Ticker()
        let log = DrawLog()
        let app = TestApp(width: 30, height: 4) { LinkRowPage(ticker: ticker, log: log) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        for tick in 1...3 {
            let before = (log.measuring, log.showing)
            ticker.tick = tick
            frame()
            #expect(log.measuring - before.0 == 0, "tick \(tick)")
            #expect(log.showing - before.1 >= 1, "tick \(tick)")
        }
        let row = app.screen.styledLines.map(\.stripped).first ?? ""
        #expect(row.contains("note 3") && row.contains("*"), "|\(row)|")
    }

    /// Which way a label is sized is learned for its type, and a type learned
    /// not to fill is only drawn; one that comes to fill is drawn once more,
    /// found to fill, and measured from then on.
    @Test("A label type that did not fill is drawn to be sized, until it fills")
    func learnedForTheLabelType() {
        let width = Width()
        let log = DrawLog()
        let app = TestApp(width: 30, height: 4) { SwitchingRowPage(width: width, log: log) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        var measuringDraws: [Int] = []
        var rows: [String] = []
        for wide in [false, false, true, true, true] {
            let before = log.measuring
            width.wide = wide
            frame()
            measuringDraws.append(log.measuring - before)
            rows.append(app.screen.styledLines.map(\.stripped).first ?? "")
        }
        // Drawn to be sized while it hugs, and the first frame it fills; then
        // measured. (The first frame, which learns, is not counted.)
        #expect(Array(measuringDraws.dropFirst()) == [1, 1, 0, 0] as [Int], "\(measuringDraws)")
        #expect(rows[1].hasPrefix("▐ * end ▌"), "|\(rows[1])|")
        for row in rows[2...] {
            #expect(row.hasSuffix("end ▌") && row.count == 30, "|\(row)|")
        }
    }

    /// The measure stands for the drawing only while the two agree: every
    /// face with caps, against labels that fill in different ways.
    @Test(
        "Measured as drawn, whatever fills the label",
        arguments: [ButtonStyleCase.default, .primary, .destructive])
    func measuredAsDrawn(style: ButtonStyleCase) {
        let labels: [(String, AnyView)] = [
            ("spacer", AnyView(HStack(spacing: 1) { Text(verbatim: "left"); Spacer(); Text(verbatim: "right") })),
            ("frame", AnyView(Text(verbatim: "wide").frame(maxWidth: .infinity, alignment: .leading))),
            ("nested", AnyView(HStack(spacing: 0) { HStack { Text(verbatim: "a"); Spacer() }; Text(verbatim: "b") })),
            ("two lines", AnyView(VStack(alignment: .leading, spacing: 0) { Text(verbatim: "top"); HStack { Spacer() } })),
        ]
        for (name, label) in labels {
            let button = style.apply(to: Button(action: {}, label: { label }))
            for width in [12, 20, 60] {
                let proposal = ProposedViewSize(width: width, height: nil)
                let measured = measureChild(button, proposal: proposal, context: context(width: width))
                let drawn = renderToBuffer(button, context: context(width: width))
                #expect(measured.width == drawn.width, "\(style) \(name) at \(width): \(measured) vs \(drawn.width)")
                #expect(measured.height == drawn.height, "\(style) \(name) at \(width): \(measured) vs \(drawn.height)")
                #expect(measured.isWidthFlexible, "\(style) \(name) at \(width): \(measured)")
            }
        }
    }
}
