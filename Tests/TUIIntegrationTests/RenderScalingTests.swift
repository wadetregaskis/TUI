//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderScalingTests.swift
//
//  How a render's cost grows with what it draws: the questions a count of
//  bodies or cells cannot answer. What a control costs against a bare `Text`
//  is not asked here: a ceiling loose enough not to flake catches only a
//  collapse, which `Stress --check-counts` catches with exact counts and no
//  clock.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing
import TUICore

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Render cost scales with the content")
struct RenderScalingTests {

    private func testContext(width: Int = 80, height: Int = 24) -> RenderContext {
        RenderContext(availableWidth: width, availableHeight: height, tuiContext: TUIContext()).isolatingRenderCache()
    }

    /// CPU seconds this thread spends running `block` `iterations` times.
    ///
    /// The fastest of several batches, scaled back to the full iteration count,
    /// read on the per-thread CPU clock — see `bestCPUSeconds`. The minimum
    /// drops the batches that were interrupted; the CPU clock means an
    /// interrupted batch was never counted as slower to begin with. This used
    /// to be a wall clock, and the `ForEach` test failed 2 of 6 full-suite
    /// runs at `-j 6` because of it.
    private func measure(iterations: Int, block: () -> Void) -> TimeInterval {
        let batches = 5
        let perBatch = max(1, iterations / batches)
        let best = bestCPUSeconds(batches: batches) {
            for _ in 0..<perBatch {
                block()
            }
        }
        return best * Double(iterations) / Double(perBatch)
    }

    private func rows(_ count: Int) -> some View {
        VStack {
            ForEach(Array(0..<count), id: \.self) { i in
                Text("Row \(i)")
            }
        }
    }

    @Test("Twice the ForEach rows cost about twice, not four times")
    func forEachRowsScaleLinearly() {
        let context = testContext()
        let fifty = rows(50)
        let hundred = rows(100)
        let time50 = measure(iterations: 200) { _ = renderToBuffer(fifty, context: context) }
        let time100 = measure(iterations: 200) { _ = renderToBuffer(hundred, context: context) }
        // Linear is 2x, quadratic 4x.
        let scaleFactor = time100 / time50
        #expect(scaleFactor < 3.0, "ForEach scaling is worse than linear: \(scaleFactor)x for 2x items")
    }

    @Test("Twice the characters cost about twice, not four times")
    func charactersScaleLinearly() {
        let context = testContext()
        let half = Text(String(repeating: "A", count: 500))
        let whole = Text(String(repeating: "B", count: 1000))
        let timeHalf = measure(iterations: 500) { _ = renderToBuffer(half, context: context) }
        let timeWhole = measure(iterations: 500) { _ = renderToBuffer(whole, context: context) }
        // 1000 characters against 500: linear is 2x whatever a render costs
        // before its first character, quadratic 4x. Not against 2 characters,
        // as this was: that ratio is mostly the fixed cost, which a compiler can
        // shrink: it read 1.9-2.1x when written, about 5.5x on Xcode 26's
        // 6.2.4 on 2026-12-14, and 9.03x on CI 132's macOS 27 lane on a trunk
        // snapshot (0.008 ms against 0.075), every one of them linear. This
        // ratio read 1.57-1.82x that day.
        // A per-character cost that stopped being linear — a width scan that
        // rewalks the string, the defect `TextFieldScalingTests` guards next
        // door — reads 4x and up, as the ForEach check above does.
        let ratio = timeWhole / timeHalf
        #expect(ratio < 3, "1000 characters cost \(ratio)x 500 characters")
    }

    @Test("A lazy stack of 100 rows, 10 of them in view, costs no more than three times the eager one")
    func lazyIsNotDramaticallySlowerThanEager() {
        // Large item count, small viewport.
        let items = Array(0..<100)
        let smallContext = testContext(height: 10)
        let regularStack = rows(100)
        let lazyStack = LazyVStack {
            ForEach(items, id: \.self) { i in
                Text("Row \(i)")
            }
        }
        let regularTime = measure(iterations: 300) { _ = renderToBuffer(regularStack, context: smallContext) }
        let lazyTime = measure(iterations: 300) { _ = renderToBuffer(lazyStack, context: smallContext) }
        // LazyVStack may have overhead for small datasets, but should not be
        // dramatically slower. Allow up to 3x for measurement variance.
        #expect(
            lazyTime <= regularTime * 3.0,
            "LazyVStack (\(lazyTime)s) should not be dramatically slower than VStack (\(regularTime)s)")
    }
}
