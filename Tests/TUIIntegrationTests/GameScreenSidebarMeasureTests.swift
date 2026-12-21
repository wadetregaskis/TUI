//  🖥️ TUI — A Terminal UI framework for Swift
//  GameScreenSidebarMeasureTests.swift
//
//  A game's screen: its board beside a sidebar in an `HStack`, the board given
//  its room first, and the game's 60 Hz loop, a `TimelineView`, beside the
//  board, whose ticks move the board and now and then the score. Shaped like
//  fun's (née tuiarcade) `GameScreen`, whose row a profile of Lightfoot found laid out
//  again on every frame, running or standing still: no buffer above a live
//  timeline can be kept, so the row is drawn, and laid out, at every entry.
//
//  What that layout asks must be answered from what is kept: the sidebar's
//  contents by their own memos, which they were; the sidebar offered no width,
//  which a row whose children fit whole need not ask at all; and the board's
//  size, kept by its host's memo while the loop's frame pins its size, which
//  went unasked because the host's draw, never stored, cooled the memo for
//  both. And a changed score or a moved board must still be measured again.
//
//  Counted, not compared: a size served and one measured again draw the same.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Observation
import Testing
import TUIGrid
import TUITesting
@testable import TUIView

/// What the views below count. Globals, not captures, so that no view holds
/// anything that would make it compare unequal.
@MainActor private var sidebarMeasures = 0
@MainActor private var columnMeasures = 0
@MainActor private var columnMinimumMeasures = 0
@MainActor private var boardMeasures = 0

/// A leaf that counts its measures where it is put, and the column's offered
/// no width apart.
private struct Probe: View, Renderable, Layoutable {
    enum Place { case sidebar, column }

    let place: Place

    var body: Never { fatalError("Probe renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        switch place {
        case .sidebar:
            sidebarMeasures += 1
        case .column:
            columnMeasures += 1
            if proposal.width == 0 { columnMinimumMeasures += 1 }
        }
        return ViewSize.fixed(1, 1)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer { FrameBuffer(text: "·") }
}

/// Its content, counting the measures that reach it: what measures the host
/// through rather than taking a size its memo kept. Its draw measures nothing,
/// so the draws at each entry, which a live timeline below asks for, count
/// none.
private struct MeasureCounter<Content: View>: View, Renderable, Layoutable {
    let content: Content

    var body: Never { fatalError("MeasureCounter renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        boardMeasures += 1
        return measureChild(content, proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

/// The game's rules as a value, as a `GameRules` is.
private struct Rules: Equatable {
    var tick = 0
    var score = 0
}

/// The game under way, stepped by the loop: the board moves at each tick
/// while `moves`, and the score every `scoreEvery` ticks.
@MainActor
@Observable
private final class Session {
    var game = Rules()
    @ObservationIgnored var moves = true
    @ObservationIgnored var scoreEvery = 30

    func step() {
        guard moves else { return }
        game.tick += 1
        if game.tick.isMultiple(of: scoreEvery) { game.score += 10 }
    }
}

/// The board: a canvas of its own size, drawn from the tick.
private struct Board: View, Equatable {
    let tick: Int

    var body: some View {
        Canvas { context, _ in
            context.draw(Text(verbatim: "t\(tick % 10)"), in: CGRect(x: 0, y: 0, width: 4, height: 2))
        }
        .frame(width: 20, height: 6)
    }
}

/// The loop beside the board, as `GameHost` hosts it, with its frame pinned
/// round the timeline (`pinsLoop`) or round the timeline's content.
private struct Host<Content: View>: View {
    let session: Session
    let pinsLoop: Bool
    let content: Content

    init(session: Session, pinsLoop: Bool, @ViewBuilder content: () -> Content) {
        self.session = session
        self.pinsLoop = pinsLoop
        self.content = content()
    }

    var body: some View {
        MeasureCounter(content: loop)
    }

    private var loop: some View {
        ZStack(alignment: .topLeading) {
            content
            if pinsLoop {
                TimelineView(.animation) { timeline in
                    Color.clear.onChange(of: timeline.date, initial: true) { _, _ in session.step() }
                }
                .frame(width: 0, height: 0)
            } else {
                TimelineView(.animation) { timeline in
                    Color.clear
                        .frame(width: 0, height: 0)
                        .onChange(of: timeline.date, initial: true) { _, _ in session.step() }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
    }
}

/// The score and the keys.
private struct Sidebar: View, Equatable {
    let score: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            VStack(alignment: .leading, spacing: 0) {
                Text("GAME").bold()
                Text(verbatim: "Score  \(score)")
                Probe(place: .sidebar)
            }
            .layoutPriority(1)
            ViewThatFits(in: .horizontal) {
                Text("Arrows run   P pauses")
                VStack(alignment: .leading, spacing: 0) {
                    Text("Arrows run")
                    Text("P pauses")
                }
            }
            .foregroundStyle(.secondary)
        }
    }
}

/// The best scores, as `HighScoresPanel` shows them: the table that fits.
private struct Panel: View {
    let entries: [Int]

    var body: some View {
        ViewThatFits(in: [.horizontal, .vertical]) {
            list.frame(width: 14, alignment: .leading)
            list
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Best Scores").bold()
            Grid(alignment: .leading, horizontalSpacing: 1) {
                ForEach(Array(entries.enumerated()), id: \.offset) { place, score in
                    GridRow {
                        Text(verbatim: "\(place + 1)").gridColumnAlignment(.trailing)
                        Text(verbatim: "AAA")
                        Text(verbatim: "\(score)").gridColumnAlignment(.trailing)
                    }
                }
            }
        }
    }
}

/// The screen, whose body reads the game, so runs again at every tick that
/// moves it: the board in its border, given its room first, beside the
/// sidebar and the table.
private struct Screen: View {
    let pinsLoop: Bool
    let moves: Bool
    let scoreEvery: Int
    @State private var session = Session()

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            Host(session: session, pinsLoop: pinsLoop) {
                Board(tick: session.game.tick).equatable()
            }
            .border(Color.gray)
            .layoutPriority(1)

            VStack(alignment: .leading, spacing: 1) {
                Sidebar(score: session.game.score).equatable()
                    .layoutPriority(1)
                Panel(entries: [500, 400, 300])
                Probe(place: .column)
            }
            .frame(alignment: .leading)
        }
        .padding(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            session.moves = moves
            session.scoreEvery = scoreEvery
        }
    }
}

@MainActor
@Suite("A game screen's sidebar beside its running board", .serialized)
struct GameScreenSidebarMeasureTests {
    /// What the probes counted over a stretch of the loop, once the screen
    /// had settled, and the screen after it.
    private struct Run {
        var sidebar = 0
        var column = 0
        var columnMinimum = 0
        var board = 0
        var before = ""
        var screen = ""
    }

    private func run(
        pinsLoop: Bool = true, moves: Bool, scoreEvery: Int = 1_000, for duration: Duration = .seconds(1)
    ) -> Run {
        let app = TestApp(width: 60, height: 14) {
            Screen(pinsLoop: pinsLoop, moves: moves, scoreEvery: scoreEvery)
        }
        _ = app.screen
        app.advance(by: .milliseconds(200))
        let before = app.screen.text
        sidebarMeasures = 0
        columnMeasures = 0
        columnMinimumMeasures = 0
        boardMeasures = 0
        app.advance(by: duration)
        return Run(
            sidebar: sidebarMeasures, column: columnMeasures, columnMinimum: columnMinimumMeasures,
            board: boardMeasures, before: before, screen: app.screen.text)
    }

    @Test("An unchanged sidebar is not measured again at the loop's ticks", arguments: [true, false])
    func unchangedSidebarIsServed(moves: Bool) {
        let counted = run(moves: moves)
        #expect(counted.sidebar == 0, "the score did not change: \(counted.sidebar) measures")
        #expect(counted.screen.contains("Score  0"))
    }

    @Test("A changed score is measured again and drawn")
    func changedScoreIsMeasured() {
        let counted = run(moves: true, scoreEvery: 30)
        #expect(counted.sidebar > 0)
        #expect(counted.screen.contains("Score  20"), "two scores in 72 ticks: \(counted.screen)")
    }

    @Test("The sidebar is not asked its minimum while the board and the sidebar fit whole")
    func noMinimumWhileEverythingFits() {
        let counted = run(moves: false)
        #expect(counted.column >= 55, "the row is laid out at each of the loop's entries: \(counted.column)")
        #expect(counted.columnMinimum == 0, "measured offered no width \(counted.columnMinimum) times")
    }

    @Test("A board whose loop's frame is pinned keeps its size while it stands still")
    func stillBoardKeepsItsSize() {
        let counted = run(moves: false)
        #expect(counted.board == 0, "nothing on the board moved: \(counted.board) measures")
    }

    @Test("A board that moves is measured again and drawn", arguments: [true, false])
    func movingBoardIsMeasured(pinsLoop: Bool) {
        // A quarter of a second: some 15 ticks, which moves the board's digit.
        let counted = run(pinsLoop: pinsLoop, moves: true, for: .milliseconds(250))
        #expect(counted.board >= 12, "the board moved at each entry: \(counted.board) measures")
        #expect(counted.screen != counted.before, "\(counted.screen)")
    }
}
