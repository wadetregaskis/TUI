//  🖥️ TUI — A Terminal UI framework for Swift
//  GestureLayoutPaddingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIGestures
@testable import TUITestSupport
@testable import TUIView

/// The attachment behind `gesture(_:)` and `onTapGesture`, declared so its
/// commonest shape — a tap on a `Text` — has no padding, and so is hashed by
/// the per-pass memos as one dense run of words rather than run by run.
@MainActor
@Suite("A tap's attachment leaves no bytes undefined in its common shape")
struct GestureLayoutPaddingTests {
    /// What `Text(…).onTapGesture { … }` is.
    private typealias TextTap = GestureAttachment<Text, _EndedGesture<TapGesture>>

    /// 93 since a text's lines carry a pattern and a colour (W11b, 2026-10-18):
    /// a `Text` is 64 bytes, eight more, and still a whole number of words. 101
    /// since a `Text` keeps the key it was read from (one word more, lane
    /// PARITYMISC, the same day).
    @Test("A Text's tap: no padding, 88 → 85 → 93 → 101 bytes, read in steps")
    func textTap() {
        #expect(interiorPadding(of: TextTap.self).isEmpty, "\(interiorPadding(of: TextTap.self))")
        // Words are 4 bytes on wasm32: 77 there (WasmKit, 2026-11-10).
        #if _pointerBitWidth(_64)
            #expect(MemoryLayout<TextTap>.size == 101)
        #else
            #expect(MemoryLayout<TextTap>.size == 77)
        #endif
        // Steps, not one dense run, since a String is hashed by its code units
        // and not its buffer's address (2026-11-28): the Text's string is a
        // step of its own, as `TextLayoutPaddingTests.readWhole` pins for a
        // bare Text. No padding still means every other byte is read whole.
        let plans = ValueHashPlans()
        #expect(plans.plan(for: TextTap.self).shape == .steps)
    }
}
