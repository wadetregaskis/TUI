//  🖥️ TUI — A Terminal UI framework for Swift
//  GestureTestSupport.swift
//
//  Pointer gestures played into an `InputChainHarness` the way the run loop
//  delivers them: a frame before the first event and after every one.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUIGestures
@testable import TUITestSupport

/// What the gestures under test reported, in order.
final class GestureRecord: @unchecked Sendable {
    var entries: [String] = []

    func callAsFunction(_ entry: String) {
        entries.append(entry)
    }
}

/// One millisecond, in the nanoseconds the frame clock counts.
let gestureMillisecond: Int64 = 1_000_000

/// A 10×3 box at the top-left of a 40×12 page, holding `gesture`.
@MainActor
func gestureTestBox(_ gesture: some Gesture) -> some View {
    Text("").frame(width: 10, height: 3).gesture(gesture).frame(width: 40, height: 12, alignment: .topLeading)
}

extension InputChainHarness {
    /// Plays left-button events into the view `build` makes, with a frame
    /// after each.
    func pointer(
        _ steps: [(MousePhase, Int, Int)], modifiers: (shift: Bool, ctrl: Bool, meta: Bool) = (false, false, false),
        _ build: () -> some View
    ) {
        for (phase, x, y) in steps {
            mouse(
                MouseEvent(
                    button: .left, phase: phase, x: x, y: y,
                    shift: modifiers.shift, ctrl: modifiers.ctrl, meta: modifiers.meta))
            frame(build())
        }
    }

    /// A click — press and release — at one cell, with a frame after each.
    func click(_ x: Int, _ y: Int, _ build: () -> some View) {
        pointer([(.pressed, x, y), (.released, x, y)], build)
    }
}

#endif
