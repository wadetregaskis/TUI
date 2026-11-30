//  🖥️ TUI — A Terminal UI framework for Swift
//  ComposedRowRecheckTests.swift
//
//  A row of `Equatable` views composed through the framework's wrappers — an
//  `if` in an `HStack`, a `.padding()`, a `.border()` — is re-checked after a
//  write above it part by part (COMPOSED-ROWS, `_RecheckedByParts`). The
//  wrappers are not `Equatable`, and the stack and the tuple are `Equatable`
//  only where every part is, so every such row was drawn again on every write
//  above it: all 1,576 rows of `app-shapes/chat-eager`, every frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the page reads: a count its header shows, and what its rows draw.
@Observable
private final class Board {
    var count = 0
    var word = "row"
    var inset = 1
    var mineFrom = 2
}

/// A chat bubble's row: a bordered, padded label on one side or the other.
@ViewBuilder
private func bubble(_ text: String, mine: Bool, inset: Int = 1) -> some View {
    HStack(spacing: 0) {
        if mine { Spacer() }
        Text(text).padding(.horizontal, inset).border()
        if !mine { Spacer() }
    }
}

private struct Page: View {
    let board: Board

    var body: some View {
        let count = board.count
        return VStack(alignment: .leading, spacing: 0) {
            Text("count \(count)")
            ForEach(0..<4, id: \.self) { index in
                bubble("\(board.word)\(index)", mine: index >= board.mineFrom, inset: board.inset)
            }
        }
    }
}

/// A modifier that holds a closure: no `==` can see it, so a row holding it is
/// never re-checked.
private struct ActionModifier: BufferModifier {
    let action: () -> Void
    func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer { buffer }
}

@MainActor
@Suite("A row composed through the framework's wrappers is re-checked by its parts")
struct ComposedRowRecheckTests {
    @MainActor
    private final class Driver {
        let app: TestApp
        private var now: Int64 = 0

        init(_ board: Board) {
            app = TestApp(width: 30, height: 16) { Page(board: board) }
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

    @Test("Equal for equal parts, and unequal for a changed element, modifier value or arm")
    func equality() throws {
        // The row comparison a re-check makes, as it makes it: through the
        // revalidation state, which has none for a row that cannot be
        // re-checked. Kept alive past the comparisons, as a cache keeps it.
        let state = RevalidationState()
        let row = bubble("a", mine: true)
        #expect(state.eligibility(ofRowsOf: type(of: row)) == .eligible)
        let equal = try #require(state.equality(ofRowsOf: type(of: row)))
        withExtendedLifetime(state) {
            #expect(equal(bubble("a", mine: true), bubble("a", mine: true)))
            #expect(!equal(bubble("a", mine: true), bubble("b", mine: true)), "an element's content")
            #expect(!equal(bubble("a", mine: true), bubble("a", mine: true, inset: 2)), "a modifier's value")
            #expect(!equal(bubble("a", mine: true), bubble("a", mine: false)), "the arm an `if` took")
        }
    }

    @Test("A row holding a modifier with a closure, or an erased view, is not re-checked")
    func closuresAndErasuresAreRefused() {
        let state = RevalidationState()
        let acting = HStack { ModifiedView(content: Text("a"), modifier: ActionModifier {}); Text("b") }
        #expect(state.eligibility(ofRowsOf: type(of: acting)) != .eligible)
        #expect(state.equality(ofRowsOf: type(of: acting)) == nil)
        let erased = HStack { AnyView(Text("a")).padding(); Text("b") }
        #expect(state.eligibility(ofRowsOf: type(of: erased)) != .eligible)
        // A border round a view that cannot be re-checked: its rings are
        // erased, but their type says what they hold.
        let bordered = ModifiedView(content: Text("a"), modifier: ActionModifier {}).border()
        #expect(state.eligibility(ofRowsOf: type(of: bordered)) != .eligible)
    }

    @Test("Under a write that changes none of them, the composed rows are served, not drawn again")
    func unchangedRowsAreServed() {
        let board = Board()
        let driver = Driver(board)
        let before = driver.counts
        board.count = 1
        driver.frames()
        #expect(driver.screen.contains("count 1"), "\(driver.screen)")
        #expect(driver.counts.rechecked >= before.rechecked + 4, "the rows were drawn again: \(driver.counts)")
        #expect(driver.counts.unequalValues == before.unequalValues, "\(driver.counts)")
    }

    @Test("A composed row whose element, modifier value or arm changed is drawn again")
    func changedRowsAreDrawn() {
        let board = Board()
        let driver = Driver(board)
        let rowOf = { (word: String) in driver.screen.split(separator: "\n").first { $0.contains(word) } ?? "" }
        let width = { (word: String) in rowOf(word).trimmingCharacters(in: .whitespaces).count }
        let padded = width("row0")

        board.word = "new"
        driver.frames()
        #expect(driver.screen.contains("new3") && !driver.screen.contains("row3"), "\(driver.screen)")

        board.inset = 3
        driver.frames()
        #expect(width("new0") == padded + 4, "the wider inset was not drawn: \(driver.screen)")

        let leftBefore = rowOf("new0").prefix { $0 == " " }.count
        board.mineFrom = 0
        driver.frames()
        #expect(rowOf("new0").prefix { $0 == " " }.count > leftBefore, "the row did not move: \(driver.screen)")
    }
}
