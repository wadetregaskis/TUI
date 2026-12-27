//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetDetentGlideTests.swift
//
//  A modal sheet whose detent changes under an animation glides to its new
//  height a row at a time, against the bottom edge it rests on; a change
//  nothing animates, reduce motion and the sheet's appearance jump.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

/// A page presenting a dialog sheet at `detent`, one of two.
private struct Presenting: View {
    let detent: PresentationDetent

    var body: some View {
        Text("page").sheet(isPresented: .constant(true)) {
            Dialog(title: "Edit") { Text("body") }
                .presentationDetents([.height(4), .height(12)], selection: .constant(detent))
        }
    }
}

/// The screen drawn frame by frame as the run loop draws it: the change's
/// transaction in force for the one pass that shows it, none after.
@MainActor
private final class Frames {
    var context = RenderContext(availableWidth: 40, availableHeight: 20, tuiContext: TUIContext())
        .isolatingRenderCache()
    var storage: StateStorage { context.environment.stateStorage! }

    init(reduceMotion: Bool = false) {
        context.environment.canAnimate = true
        context.environment.accessibilityReduceMotion = reduceMotion
    }

    /// The row the sheet's top edge is drawn on at `millis`, under
    /// `animation` when the frame carries a change.
    func top(_ view: Presenting, atMillis millis: Int, animating animation: Animation? = nil) -> Int? {
        context.environment.frameNowNanos = Int64(millis) * 1_000_000
        context.environment.transaction = Transaction(animation: animation)
        storage.beginRenderPass()
        defer { storage.endRenderPass() }
        let lines = renderToBuffer(view, context: context)
            .compositingOverlays(maxWidth: 40, maxHeight: 20, palette: context.environment.palette)
            .lines.map(\.stripped)
        return lines.firstIndex { $0.contains("╭") }
    }
}

@MainActor
@Suite("A sheet glides to its new detent in whole rows", .rendersEnglishUI)
struct SheetDetentGlideTests {
    /// Its tops at 0 ms, then from 1000 ms to 2000 ms by 125 ms, the change
    /// at 1000 ms under `animation`.
    private func tops(_ frames: Frames, from: PresentationDetent, to: PresentationDetent, animation: Animation?)
        -> (before: Int?, after: [Int?])
    {
        let before = frames.top(Presenting(detent: from), atMillis: 0)
        let after = stride(from: 1000, through: 2000, by: 125).map { millis in
            frames.top(Presenting(detent: to), atMillis: millis, animating: millis == 1000 ? animation : nil)
        }
        return (before, after)
    }

    @Test("A sheet raised to a taller detent under an animation rises a row at a time")
    func rises() throws {
        let (before, after) = tops(Frames(), from: .height(4), to: .height(12), animation: .linear(duration: 1))
        let start = try #require(before)
        let tops = after.compactMap(\.self)
        #expect(tops.count == after.count, "the sheet is drawn on every frame: \(after)")
        #expect(tops.first == start, "the frame of the change draws it where it was: \(tops)")
        #expect(Set(tops).count > 4, "it passes through the rows between: \(tops)")
        #expect(tops.last == start - 8, "it ends eight rows taller: \(tops)")
        #expect(zip(tops, tops.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 <= 1 }, "a row at a time: \(tops)")
    }

    @Test("And lowered, it sinks a row at a time")
    func sinks() throws {
        let (before, after) = tops(Frames(), from: .height(12), to: .height(4), animation: .linear(duration: 1))
        let start = try #require(before)
        let tops = after.compactMap(\.self)
        #expect(tops.count == after.count, "\(after)")
        #expect(tops.last == start + 8, "\(tops)")
        #expect(zip(tops, tops.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 <= 1 }, "\(tops)")
        #expect(Set(tops).count > 4, "it passes through the rows between: \(tops)")
    }

    @Test("A change nothing animates, and one under reduce motion, jump", arguments: [false, true])
    func jumps(reduceMotion: Bool) throws {
        let (before, after) = tops(
            Frames(reduceMotion: reduceMotion), from: .height(4), to: .height(12),
            animation: reduceMotion ? .linear(duration: 1) : nil)
        let start = try #require(before)
        #expect(after.allSatisfy { $0 == start - 8 }, "\(after)")
    }

    @Test("PresentationDetent.precedes orders finite fractions before NaN deterministically")
    func precedesOrdersFiniteBeforeNaN() {
        let finite = PresentationDetent.fraction(0.0)
        let nan = PresentationDetent.fraction(.nan)
        #expect(finite.precedes(nan))
        #expect(!nan.precedes(finite))
        #expect(!nan.precedes(nan))
    }
}
