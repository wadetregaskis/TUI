//  🖥️ TUI — A Terminal UI framework for Swift
//  PublicWrapperWitnessTests.swift
//
//  `ModifiedView`, `EquatableView` and `_MemoizedView` are public, and the
//  protocol that forwards a wrapper's witnesses to its content is not, so each
//  of the three states them itself. Without that, `View`'s defaults answer
//  `false` for it and nothing says so.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

@MainActor
@Suite("Public wrappers answer for their content")
struct PublicWrapperWitnessTests {
    /// Answers `true` to each question the wrappers forward.
    private struct SaysYes: View, Equatable {
        var body: Never { fatalError("never drawn") }

        static var _providesZIndex: Bool { true }
        static var _providesAlignmentGuide: Bool { true }
        static var _providesContainerValues: Bool { true }
        static var _providesLayoutValues: Bool { true }
        static var _paintsToItsEdges: Bool { true }
        static var _statesSpacingPreference: Bool { true }
    }

    /// A modifier that moves nothing.
    private struct Unmoving: BufferModifier {
        static var _keepsContentGeometry: Bool { true }

        func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer { buffer }
    }

    private func answers<V: View>(_: V.Type) -> [Bool] {
        [
            V._providesZIndex, V._providesAlignmentGuide, V._providesContainerValues,
            V._providesLayoutValues, V._paintsToItsEdges, V._statesSpacingPreference,
        ]
    }

    @Test("Each says yes where its content does")
    func yes() {
        let all = [Bool](repeating: true, count: 6)
        #expect(answers(EquatableView<SaysYes>.self) == all)
        #expect(answers(_MemoizedView<SaysYes, Int>.self) == all)
        #expect(answers(ModifiedView<SaysYes, Unmoving>.self) == all)
    }

    @Test("Each says no where its content does")
    func no() {
        let none = [Bool](repeating: false, count: 6)
        #expect(answers(EquatableView<EmptyView>.self) == none)
        #expect(answers(_MemoizedView<EmptyView, Int>.self) == none)
        #expect(answers(ModifiedView<EmptyView, Unmoving>.self) == none)
    }
}
