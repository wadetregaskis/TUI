//  🖥️ TUI — A Terminal UI framework for Swift
//  StatedMinimumLengthGateTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIView

/// The type gate in front of `statedMinimumLength(of:horizontally:)`'s walk
/// answers as the walk does: it lets through every view the walk finds a frame
/// in, and only those it can tell from the type alone have none.
@MainActor
@Suite("A stated minimum length's type gate")
struct StatedMinimumLengthGateTests {
    /// The walk's own answer, ungated, beside the gated one.
    private func answers<V: View>(_ view: V) -> (walk: Int, gated: Int, gate: Bool) {
        let walk = throughWrappers(view, as: (any StatesMinimumLength).self)?.statedMinimumLength(horizontally: true) ?? 0
        return (walk, statedMinimumLength(of: ChildView(view), horizontally: true), viewTypeStatesMinimumLength(V.self))
    }

    @Test("A frame is found through wrappers, and the gate lets it through")
    func framesThroughWrappers() {
        let cases: [(name: String, answers: (walk: Int, gated: Int, gate: Bool), expected: Int)] = [
            ("frame", answers(Text("a").frame(width: 5)), 5),
            ("minWidth", answers(Text("a").frame(minWidth: 3)), 3),
            ("padded", answers(Text("a").frame(width: 4).padding(1)), 4),
            ("styled", answers(Text("a").frame(minWidth: 6).foregroundStyle(.red).bold()), 6),
        ]
        for (name, answer, expected) in cases {
            #expect(answer.gate, "\(name): the gate shut out a frame the walk finds")
            #expect(answer.walk == expected, "\(name): the walk found \(answer.walk)")
            #expect(answer.gated == answer.walk, "\(name): gated \(answer.gated), walked \(answer.walk)")
        }
    }

    @Test("A frame inside an optional, as an `if` writes it, is found as the walk finds it")
    func frameInsideAnOptional() {
        func some<V: View>(_ view: V) -> V? { view }
        func none<V: View>(_: V) -> V? { nil }
        let shown = answers(some(Text("a").frame(width: 7)).padding(1))
        #expect(shown.gate)
        #expect(shown.walk == 7)
        #expect(shown.gated == 7)
        let hidden = answers(none(Text("a").frame(width: 7)).padding(1))
        #expect(hidden.walk == 0)
        #expect(hidden.gated == 0)
    }

    @Test("A view with no frame inside its wrappers is answered by its type, with no walk")
    func noFrameNoWalk() {
        #expect(!viewTypeStatesMinimumLength(Text.self))
        #expect(!answers(Text("a").padding(1).foregroundStyle(.red)).gate)
        #expect(!answers(Spacer()).gate)
        #expect(!answers(HStack { Text("a").frame(width: 3) }).gate, "a stack states no minimum of its own")
        #expect(answers(Text("a").padding(1)).gated == 0)
    }
}
