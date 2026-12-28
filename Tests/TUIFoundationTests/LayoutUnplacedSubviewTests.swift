//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutUnplacedSubviewTests.swift
//
//  A custom layout's subview that `placeSubviews` leaves without a place is
//  drawn where SwiftUI was measured to draw it: at the centre of the bounds,
//  offered the layout's own proposal.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - Fixtures

/// Reports a fixed size whatever it is offered, and places only the subviews
/// whose positions are in `placed`, each at the bounds' origin.
private struct PlacesSome: Layout {
    var width: Int
    var height: Int
    var placed: Set<Int> = [0]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (index, subview) in subviews.enumerated() where placed.contains(index) {
            subview.place(at: bounds.origin, proposal: .unspecified)
        }
    }
}

// MARK: - Tests

// What SwiftUI does, measured:
// `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutplace.out`.
@MainActor
@Suite("A Layout's subview that placeSubviews leaves unplaced")
struct LayoutUnplacedSubviewTests {
    private func lines(_ view: some View, width: Int = 20, height: Int = 4) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height)).lines.map(\.stripped)
    }

    @Test("It is drawn at the centre of the bounds, and it appears")
    func drawnAtTheCentre() {
        var appeared = 0
        let drawn = lines(
            PlacesSome(width: 20, height: 3) {
                Text("kept")
                Text("dropped").onAppear { appeared += 1 }
            })
        #expect(drawn.count == 3)
        #expect(drawn[0].hasPrefix("kept"))
        // 7 cells in 20: floor(13 / 2) blank cells before it, on the middle row.
        #expect(drawn[1].hasPrefix("      dropped"))
        #expect(!drawn[1].hasPrefix("       "))
        #expect(appeared == 1)
    }

    @Test("It is offered the layout's own proposal, not the bounds, and hangs over them when it is the larger")
    func offeredTheLayoutsProposal() {
        // 17 cells of text: on one line in the 20 the layout is offered, on
        // two in the 12 it reports. Centred, the one line starts
        // floor((12 - 17) / 2) = -3 cells before the bounds, on the middle row.
        let drawn = lines(
            PlacesSome(width: 12, height: 3, placed: []) {
                Text("abcdefgh ijklmnop")
            })
        #expect(drawn.count == 3)
        #expect(drawn[0].trimmingCharacters(in: .whitespaces).isEmpty)
        #expect(drawn[1].hasPrefix("defgh ijklmn"))
        #expect(drawn[2].trimmingCharacters(in: .whitespaces).isEmpty)
    }

    @Test("With none placed, each is centred and a later one is drawn over an earlier")
    func nonePlaced() {
        let drawn = lines(
            PlacesSome(width: 10, height: 1, placed: []) {
                Text("aaaa")
                Text("bb")
            })
        #expect(drawn.first?.hasPrefix("   abba") == true)
    }

    // SwiftUI draws subviews in subview order whatever was placed (the same
    // probe), so there the placed second subview would cover the first. TUI's
    // draw order is placement order, and that is not changed here.
    @Test("It is drawn after the subviews that were placed")
    func drawnAfterThePlaced() {
        let drawn = lines(
            PlacesSome(width: 6, height: 1, placed: [1]) {
                Text("xx")
                Text("oooooo")
            })
        #expect(drawn.first?.hasPrefix("ooxxoo") == true)
    }

    @Test("A layout that places every subview draws as it did")
    func everySubviewPlaced() {
        let drawn = lines(
            PlacesSome(width: 10, height: 2, placed: [0, 1]) {
                Text("ab")
                Text("c")
            })
        #expect(drawn.first?.hasPrefix("cb ") == true)
    }

    @Test("In bounds with no cells it is not drawn", arguments: [(0, 2), (6, 0), (0, 0)])
    func boundsWithNoCells(width: Int, height: Int) {
        let buffer = renderToBuffer(
            PlacesSome(width: width, height: height, placed: []) { Text("gone") },
            context: makeRenderContext(width: 20, height: 4))
        #expect(buffer.width == width)
        #expect(buffer.height == height)
        #expect(!buffer.lines.contains { $0.stripped.contains("g") })
    }

    @Test("ZStackLayout's spacer, which it does not place, still draws nothing")
    func spacerStaysUndrawn() {
        let drawn = lines(
            ZStackLayout(alignment: .topLeading) {
                Text("ab")
                Spacer()
            }, width: 6, height: 2)
        #expect(drawn.first?.hasPrefix("ab") == true)
    }
}
