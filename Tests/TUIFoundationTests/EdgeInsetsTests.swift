//  🖥️ TUI — A Terminal UI framework for Swift
//  EdgeInsetsTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - EdgeInsets Tests

@MainActor
@Suite("EdgeInsets Tests")
struct EdgeInsetsTests {

    @Test("EdgeInsets uniform value")
    func edgeInsetsUniform() {
        let insets = EdgeInsets(all: 3)
        #expect(insets.top == 3)
        #expect(insets.leading == 3)
        #expect(insets.bottom == 3)
        #expect(insets.trailing == 3)
    }

    @Test("EdgeInsets horizontal and vertical")
    func edgeInsetsHorizontalVertical() {
        let insets = EdgeInsets(horizontal: 2, vertical: 1)
        #expect(insets.top == 1)
        #expect(insets.leading == 2)
        #expect(insets.bottom == 1)
        #expect(insets.trailing == 2)
    }

    @Test("EdgeInsets is Equatable")
    func edgeInsetsEquatable() {
        let insetsA = EdgeInsets(all: 2)
        let insetsB = EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        #expect(insetsA == insetsB)
    }
}

// MARK: - Edge.Set Tests

@MainActor
@Suite("Edge.Set Tests")
struct EdgeSetTests {

    @Test(
        "Named Edge.Set presets contain their expected edges",
        arguments: [
            (Edge.Set.all, true, true, true, true),
            (.horizontal, false, true, false, true),
            (.vertical, true, false, true, false),
        ]
    )
    func edgeSetPresets(set: Edge.Set, top: Bool, leading: Bool, bottom: Bool, trailing: Bool) {
        #expect(set.contains(.top) == top)
        #expect(set.contains(.leading) == leading)
        #expect(set.contains(.bottom) == bottom)
        #expect(set.contains(.trailing) == trailing)
    }

    @Test("Edge enumerates its four cases")
    func edgeCases() {
        #expect(Edge.allCases == [.top, .leading, .bottom, .trailing])
    }

    @Test("A single edge makes a set of exactly itself")
    func edgeSetFromOneEdge() {
        // Every case, not one sample: the two families are spelled alike (a
        // `Set.top` static beside an `Edge.top` case), so a mapping that
        // returned the wrong sibling is the mistake to expect, and it hides
        // completely if only one case is checked.
        for edge in Edge.allCases {
            let set = Edge.Set(edge)
            #expect(set.contains(Edge.Set(edge)), "\(edge)")
            for other in Edge.allCases where other != edge {
                #expect(!set.contains(Edge.Set(other)), "\(edge) leaked into \(other)")
            }
        }
        // …and each lands on the static of the same name.
        #expect(Edge.Set(.top) == .top)
        #expect(Edge.Set(.leading) == .leading)
        #expect(Edge.Set(.bottom) == .bottom)
        #expect(Edge.Set(.trailing) == .trailing)
    }

    @Test("The vertical edge set takes one edge the same way")
    func verticalEdgeSetFromOneEdge() {
        #expect(VerticalEdge.Set(.top) == .top)
        #expect(VerticalEdge.Set(.bottom) == .bottom)
        #expect(!VerticalEdge.Set(.top).contains(.bottom))
    }
}
