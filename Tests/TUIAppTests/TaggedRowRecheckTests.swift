//  🖥️ TUI — A Terminal UI framework for Swift
//  TaggedRowRecheckTests.swift
//
//  A tagged row, `Text(name).tag(id)`, is re-checked after a write above it,
//  by its value, as a row of plain `Text`s is: the tag wrapper is `Equatable`
//  where its content is (RECHECK-FIELDS), equal only for the same tag value of
//  the same type. It was not, so every such row was drawn again on every write
//  above it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the page reads: a count its header shows, and the words of its rows.
@Observable
private final class Board {
    var count = 0
    var word = "row"
}

private struct Page: View {
    let board: Board

    var body: some View {
        let count = board.count
        return VStack(alignment: .leading, spacing: 0) {
            Text("count \(count)")
            ForEach(0..<4, id: \.self) { index in
                Text("\(board.word)\(index)").tag(index)
            }
        }
    }
}

@MainActor
@Suite("A tagged row is re-checked by its value")
struct TaggedRowRecheckTests {
    @MainActor
    private final class Driver {
        let app: TestApp
        private var now: Int64 = 0

        init(_ board: Board) {
            app = TestApp(width: 30, height: 8) { Page(board: board) }
            frames()
        }

        func frames() {
            for _ in 0..<2 {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }

        var counts: RevalidationState.Counts { app.renderCache.revalidation.counts }
        var screen: String { app.screen.styledLines.map(\.stripped).joined(separator: "\n") }
    }

    private func tagged(_ tag: AnyHashable, includeOptional: Bool = true, _ text: String = "a") -> _TaggedView<Text> {
        _TaggedView(tagValue: tag, includeOptional: includeOptional, content: Text(text))
    }

    @Test("Equal for the same tag of the same type over equal content, and only then")
    func equality() throws {
        // The row comparison a re-check makes, as it makes it: through the
        // revalidation state, which has none for a row that cannot be re-checked.
        let state = RevalidationState()
        #expect(state.eligibility(ofRowsOf: _TaggedView<Text>.self) == .eligible)
        let equal = try #require(state.equality(ofRowsOf: _TaggedView<Text>.self))
        #expect(equal(tagged(1), tagged(1)))
        #expect(!equal(tagged(1), tagged(2)))
        #expect(!equal(tagged(1), tagged(1, "b")))
        #expect(!equal(tagged(1), tagged(1, includeOptional: false)))
        // `AnyHashable`'s own `==` calls these equal; a selection of `Int`
        // matches only the first.
        #expect(!equal(tagged(1), tagged(1.0)))
        #expect(!equal(tagged(1), tagged(Int8(1))))
    }

    @Test("Under a write that changes none of them, the tagged rows are served, not drawn again")
    func unchangedRowsAreServed() {
        let board = Board()
        let driver = Driver(board)
        let before = driver.counts
        board.count = 1
        driver.frames()
        #expect(driver.screen.contains("count 1"), "\(driver.screen)")
        #expect(driver.counts.rechecked >= before.rechecked + 4, "the rows were drawn again: \(driver.counts)")
    }

    @Test("A tagged row whose content changed is drawn again")
    func changedContentIsDrawn() {
        let board = Board()
        let driver = Driver(board)
        board.word = "new"
        driver.frames()
        #expect(driver.screen.contains("new3"), "\(driver.screen)")
        #expect(!driver.screen.contains("row3"), "\(driver.screen)")
    }
}
