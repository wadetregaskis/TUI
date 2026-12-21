//  🖥️ TUI — A Terminal UI framework for Swift
//  EquatableBesideOverlayMemoTests.swift
//
//  fun's card launcher (LAUNCHER-2): each card an `.equatable()` button with
//  a preview laid over it, in `ForEach` rows. A preview moving dropped the
//  card it is laid over, and the card's body ran again at every move.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITesting
@testable import TUIView

/// What the previews read, one tick moved by the test, and the first card's
/// number.
@MainActor @Observable private final class PreviewClock {
    var tick = 0
    var firstCard = 0
}

/// How often each card's body ran.
@MainActor private final class BodyCount {
    var cards = 0
}

/// A card: its body counted, compared by its index alone.
private struct Card: View, Equatable {
    let index: Int
    let count: BodyCount

    var body: some View {
        let _ = count.cards += 1  // swiftlint:disable:this redundant_discardable_let
        Text(verbatim: "card \(index)").frame(width: 12, height: 2, alignment: .topLeading)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.index == rhs.index }
}

/// What is laid over a card: the clock's tick, moving.
private struct Preview: View {
    let clock: PreviewClock

    var body: some View {
        Text(verbatim: "t\(clock.tick)")
    }
}

/// Six cards in two rows of three, each previewed, in a scroll view: the
/// launcher's shape.
private struct Launcher: View {
    let clock: PreviewClock
    let count: BodyCount

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 1) {
                        ForEach(row * 3..<row * 3 + 3, id: \.self) { index in
                            Card(index: index == 0 ? clock.firstCard : index, count: count)
                                .equatable()
                                .overlay(alignment: .bottomTrailing) { Preview(clock: clock) }
                        }
                    }
                }
            }
        }
    }
}

@MainActor
@Suite("An equatable view keeps its picture while what is laid over it changes")
struct EquatableBesideOverlayMemoTests {
    @Test("A preview moving over a card does not run the card's body again")
    func previewMovingKeepsTheCard() {
        let clock = PreviewClock()
        let count = BodyCount()
        let app = TestApp(width: 48, height: 8) { Launcher(clock: clock, count: count) }
        _ = app.screen
        clock.tick += 1
        _ = app.screen
        count.cards = 0
        for _ in 0..<5 {
            clock.tick += 1
            _ = app.screen
        }
        #expect(app.screen.text.contains("t6"), "the previews moved: \(app.screen.text)")
        #expect(count.cards == 0, "card bodies run in five ticks: \(count.cards)")
    }

    /// The other half: what the card itself holds still redraws it.
    @Test("A card whose value changes is drawn again")
    func changedCardIsDrawnAgain() {
        let clock = PreviewClock()
        let count = BodyCount()
        let app = TestApp(width: 48, height: 8) { Launcher(clock: clock, count: count) }
        _ = app.screen
        clock.firstCard = 9
        #expect(app.screen.text.contains("card 9"), "the new card: \(app.screen.text)")
        #expect(!app.screen.text.contains("card 0"), "the old card: \(app.screen.text)")
    }
}
