//  🖥️ TUI — A Terminal UI framework for Swift
//  UserResizableKeptContentTests.swift
//
//  `.userResizable` was measured by drawing what it is on, which ran every body
//  in it, kept or not: a game's board, whose edge the player can drag, was
//  painted whole at each tick of its clock.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A resizable view's content is kept from frame to frame")
struct UserResizableKeptContentTests {
    @Test("A change that concerns none of its content runs none of its bodies, whatever measures it", arguments: [false, true])
    func untouchedContentIsKept(isResizable: Bool) {
        let drawn = Drawn()
        let app = TestApp(width: 40, height: 12) { Game(drawn: drawn, isResizable: isResizable) }
        // Whatever a band costs, keep it: these cost next to nothing.
        app.renderCache.plainMemo.heavySubtree = .zero
        app.press(.character("t"))
        drawn.bands = []
        app.press(.character("t"))
        #expect(app.screen.contains("Ticks: 2"), "\(app.screen.text)")
        #expect(drawn.bands.isEmpty, "a tick: \(drawn.bands)")
        app.press(.character("m"))
        #expect(app.screen.contains("Band 2: 1"), "\(app.screen.text)")
        #expect(Set(drawn.bands) == [2], "a move: \(drawn.bands)")
    }

    // MARK: Fixtures

    private final class Drawn {
        var bands: [Int] = []
    }

    /// A board of bands, beside what else the game shows, in a layout that
    /// measures both.
    private struct Game: View {
        let drawn: Drawn
        let isResizable: Bool
        @State private var ticks = 0
        @State private var moves = 0

        var body: some View {
            Beside {
                if isResizable {
                    board.userResizable(width: 10...30, height: 4...10)
                } else {
                    board
                }
                Text("Ticks: \(ticks)")
            }
            .focusable()
            .onKeyPress(characters: ["t", "m"]) { press in
                if press.characters == "t" { ticks += 1 } else { moves += 1 }
                return .handled
            }
        }

        private var board: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<4) { index in
                    Band(index: index, moves: index == 2 ? moves : 0, drawn: drawn).equatable()
                }
            }
            .border()
        }
    }

    private struct Band: View, Equatable {
        let index: Int
        let moves: Int
        let drawn: Drawn

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.index == rhs.index && lhs.moves == rhs.moves }

        var body: some View {
            let _: Void = drawn.bands.append(index)
            Text("Band \(index): \(moves)")
        }
    }

    /// Its views side by side, each measured first.
    private struct Beside: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
            let sizes = subviews.map { $0.sizeThatFits(proposal) }
            return ViewSize(width: sizes.reduce(0) { $0 + $1.width }, height: sizes.reduce(0) { max($0, $1.height) })
        }

        func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var x = bounds.minX
            for subview in subviews {
                let size = subview.sizeThatFits(proposal)
                subview.place(at: CellPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: size.width, height: size.height))
                x += size.width
            }
        }
    }
}
