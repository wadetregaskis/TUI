//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBufferCombineScalingTests.swift
//
//  A stack appends its children into one accumulating buffer. When the combine
//  rebuilt that accumulator — `var combined = lines; combined.append(...)`, plus
//  `a + b` for the three carried side-channels — every child copied everything
//  placed before it, making a container O(n²) in its child count and retaining
//  every accumulated row each time. These guard the shape of the growth, not an
//  absolute speed, so they stay meaningful on any machine.
//
//  The same shape came back a second time, as measuring rather than copying: the
//  debug `lineWidths` invariant re-walked the whole accumulator on every append.
//  The guards below were blind to it because their children carry no per-line
//  widths, so the last of them stacks children that do.
//
//  They are measured in CPU time on the calling thread, not wall time. A ratio
//  of a big accumulation to a small one is exactly the shape a loaded machine
//  distorts: the big arm runs 8x longer and so is exposed to 8x the preemption,
//  and the ratio climbs with the load rather than with the growth. Under the
//  parallel harness at `-j 12` these read 36.3x and 57.6x against a bound of
//  20; the same tests alone, on an idle box, read 8.7x — and wall and CPU then
//  agree to four significant figures (8.697 vs 8.696), which is what says the
//  two measure the same thing when there is nothing to steal the CPU away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUITestSupport

@Suite("Frame buffer combine scaling")
struct FrameBufferCombineScalingTests {
    /// Counts how many distinct backing buffers `array` allocates across
    /// `count` `appendVertically` steps. Linear in-place growth allocates only
    /// O(log N) times; quadratic per-child copying allocates ~N times.
    private static func countFreshBuffers<Element>(
        _ count: Int,
        append: (inout FrameBuffer, Int) -> Void,
        array: (FrameBuffer) -> [Element]?
    ) -> (freshBuffers: Int, capacityChanges: Int) {
        var result = FrameBuffer()
        var freshBuffers = 0
        var capacityChanges = 0
        var lastIdentity = UInt.max
        var lastCapacity = -1

        for index in 0..<count {
            append(&result, index)
            // Read BETWEEN appends and never held across one: a binding that
            // outlived its statement would share the buffer itself, and so cause
            // the very copy being counted here.
            let current = array(result)
            let identity =
                current?.withUnsafeBufferPointer { buffer in
                    unsafe buffer.baseAddress.map { unsafe UInt(bitPattern: UnsafeRawPointer($0)) } ?? 0
                } ?? 0
            let capacity = current?.capacity ?? -1
            if identity != lastIdentity { freshBuffers += 1 }
            if capacity != lastCapacity { capacityChanges += 1 }
            lastIdentity = identity
            lastCapacity = capacity
        }
        return (freshBuffers, capacityChanges)
    }

    @Test("Stacking N children stays sub-quadratic in N")
    func verticalAppendIsNotQuadratic() {
        let count = 4000
        let child = FrameBuffer(lines: ["a row of text wide enough to be worth copying"])
        let (freshBuffers, capacityChanges) = Self.countFreshBuffers(
            count,
            append: { result, _ in result.appendVertically(child, spacing: 0) },
            array: \.lines)
        #expect(
            freshBuffers < count / 10,
            """
            appendVertically allocated a new lines buffer \(freshBuffers) times for \(count) children \
            (capacity changed \(capacityChanges) times) — the accumulator is being copied per child again.
            """)
    }

    /// The carried overlays / hit regions / animated cells were concatenated with
    /// `a + b`, which allocates and copies both sides every child — quadratic in
    /// the accumulated count even when the rows themselves are cheap.
    @Test("Carried hit regions stay sub-quadratic in the child count")
    func carriedRegionsAreNotQuadratic() {
        let count = 4000
        var child = FrameBuffer(lines: ["row"])
        child.hitTestRegions = [
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: 3, height: 1,
                handlerID: HitTestRegion.HandlerID(1))
        ]
        let (freshBuffers, capacityChanges) = Self.countFreshBuffers(
            count,
            append: { result, _ in result.appendVertically(child, spacing: 0) },
            array: \.hitTestRegions)
        #expect(
            freshBuffers < count / 10,
            """
            carried hit regions allocated a new buffer \(freshBuffers) times for \(count) children \
            (capacity changed \(capacityChanges) times) — the side-channels are being concatenated rather than appended.
            """)
    }

    @Test("Combining still produces the same buffer it always did")
    func combineRemainsCorrect() {
        var result = FrameBuffer()
        result.appendVertically(FrameBuffer(lines: ["ab"]), spacing: 0)
        result.appendVertically(FrameBuffer(lines: ["cde"]), spacing: 2)
        result.appendVertically(FrameBuffer(lines: ["f"]), spacing: 1)

        #expect(result.lines == ["ab", "", "", "cde", "", "f"] as [String])
        #expect(result.width == 3)
        // Ragged content: the uniform-width hint must stay conservative.
        #expect(result.linesAreUniformWidth == false)

        // An empty child contributes neither a row nor a spacing slot.
        var withEmpty = FrameBuffer(lines: ["x"])
        withEmpty.appendVertically(FrameBuffer(), spacing: 5)
        #expect(withEmpty.lines == ["x"])
    }

    @Test("Per-line widths survive the in-place growth")
    func lineWidthsAreCarried() {
        let left = FrameBuffer(lines: ["ab"], width: 2, uniformWidth: true, lineWidths: [2])
        let right = FrameBuffer(lines: ["cd"], width: 2, uniformWidth: true, lineWidths: [2])
        var joined = left
        joined.appendVertically(right, spacing: 1)
        #expect(joined.lineWidths == [2, 0, 2])

        // One unknown side makes the result unknown, never stale. A ragged
        // buffer measured on the way in carries no widths and is not uniform,
        // so it knows nothing to spell out.
        var unknown = left
        unknown.appendVertically(FrameBuffer(lines: ["efg", "h"]), spacing: 0)
        #expect(unknown.lineWidths == nil)

        // A uniform side with no array still KNOWS every width — one number —
        // and spells it out for the merge rather than making the result
        // unknown: a stack of uniform rows at two widths is every page.
        var spelled = left
        spelled.appendVertically(FrameBuffer(lines: ["efg"]), spacing: 0)
        #expect(spelled.lineWidths == [2, 3])
    }

    /// The guards above stack children built by `FrameBuffer(lines:)`, which
    /// carries no per-line widths — so `lineWidths` stays `nil` the whole way and
    /// the debug invariant check returns at its first `guard`. That is exactly
    /// why they never saw the second quadratic: children that DO know their
    /// widths take the other path, and the check used to re-measure the entire
    /// accumulator on every append — `N(N+1)/2` row measures to verify N rows,
    /// the same O(n²) in the child count moved from copying into measuring.
    /// Debug-only, like the check, which is where the suite and every developer
    /// build live.
    /// Two widths, so a stack of these is RAGGED and the merged array is really
    /// carried: a uniform result drops it to `nil` and merges nothing. Widths are
    /// measured, never hand-counted — a wrong `width:` here is a lie the debug
    /// invariant check would (rightly) trap on rather than a failed test.
    private static func widthCarryingChildren() -> (narrow: FrameBuffer, wide: FrameBuffer) {
        let narrowText = "a row of text wide enough to be worth measuring"
        let wideText = "a row of text wide enough to be worth measuring twice over"
        return (
            FrameBuffer(lines: [narrowText], width: narrowText.strippedLength, uniformWidth: true),
            FrameBuffer(lines: [wideText], width: wideText.strippedLength, uniformWidth: true)
        )
    }

    @Test("Stacking children that know their widths stays sub-quadratic too")
    func verticalAppendWithKnownWidthsIsNotQuadratic() {
        let (narrow, wide) = Self.widthCarryingChildren()
        func accumulate(_ count: Int) {
            var result = FrameBuffer()
            for index in 0..<count {
                result.appendVertically(index.isMultiple(of: 2) ? narrow : wide, spacing: 0)
            }
            precondition(result.lineWidths?.count == count)
        }
        let ratio = bestCPURatio(small: { accumulate(500) }, large: { accumulate(4000) })
        #expect(
            ratio < 20,
            """
            appendVertically grew \(ratio.formatted(.number.precision(.fractionLength(1))))× for 8× the children \
            (linear ≈ 8×, quadratic ≈ 64×) — the debug line-width invariant is re-measuring \
            the whole accumulator per child again.
            """)
    }

    /// The guards above bound the SHAPE of the growth in CPU time. This one
    /// counts instead, which is both stronger and cheaper: a count is
    /// deterministic and immune to load, and it says which of the two shapes the
    /// code HAS rather than how fast today's machine ran it. Same reasoning as
    /// `3fadcb1d`, which moved a growth guard off the wall clock, taken to its
    /// conclusion.
    ///
    /// What it caught: the merge handed `lineWidths` a NEW buffer on every
    /// append. It bound `mine` from the field and copied it (`var merged = mine`)
    /// while the field still referenced that buffer, so the accumulator was never
    /// uniquely referenced and the whole of it was copied per child — a residual
    /// O(n²) in the child count which, unlike the invariant re-measure above, is
    /// NOT `#if DEBUG` and so shipped in release builds.
    ///
    /// The oracle is the STORAGE IDENTITY, not `capacity`. Capacity was tried
    /// first and is not a guard at all: it counted fewer than 400 changes across
    /// the 4,000 copies above and so passed the defect it was meant to catch.
    /// `Array` allocates the malloc size class rather than the exact figure
    /// asked for, so a copy into a fresh buffer usually lands at the capacity the
    /// old one had. A new buffer, though, cannot share an address with the old
    /// one — the old is still live, which is the whole reason it was copied — so
    /// the address changing is exactly "was given a new buffer". It is reported
    /// alongside for diagnosis; only the identity count is asserted on.
    @Test("The carried widths grow in place rather than being copied per child")
    func carriedWidthsAreNotCopiedPerChild() {
        let (narrow, wide) = Self.widthCarryingChildren()
        let count = 4000
        let (freshBuffers, capacityChanges) = Self.countFreshBuffers(
            count,
            append: { result, index in
                result.appendVertically(index.isMultiple(of: 2) ? narrow : wide, spacing: 0)
            },
            array: \.lineWidths)

        var check = FrameBuffer()
        for index in 0..<count {
            check.appendVertically(index.isMultiple(of: 2) ? narrow : wide, spacing: 0)
        }
        // Byte-identical widths: growing in place is an implementation detail and
        // must change nothing about the answer.
        #expect(check.lineWidths == check.lines.map(\.strippedLength))

        // ~12 reallocations for 4,000 appends if geometric, 4,000 if per-append.
        // The bound sits far from both rather than pinning a growth factor.
        #expect(
            freshBuffers < count / 10,
            """
            the carried lineWidths array was given a new buffer \(freshBuffers) times for \
            \(count) appends (capacity changed \(capacityChanges) times) — the merge is \
            copying the whole accumulator per child again.
            """)
    }

    // MARK: - Side by side

    /// One styled cell, as a row of `Text`s or a run of coloured cells hands
    /// the stack.
    private static let styledCell = FrameBuffer(lines: ["\u{1B}[31mx\u{1B}[0m"])

    /// `appendHorizontally` built each row afresh per child — the accumulated
    /// row copied into a new string, then the child's line after it — so a row
    /// of k children copied O(k²) bytes, the horizontal twin of the vertical
    /// accumulator fixed above (hunt 11-20, CORE1-8). This counts how often the
    /// accumulated row's string is given a new buffer, as
    /// `carriedWidthsAreNotCopiedPerChild` counts the vertical one's: grown in
    /// place it reallocates as its capacity doubles; built afresh, on every
    /// child (799 of 800 before the fix, 9 after).
    ///
    /// Not a CPU-time ratio like the guards above: at 100 against 800 one-cell
    /// children the copies are a few kilobytes, the per-append bookkeeping
    /// outweighs them, and the copying append read 8.2× — linear — so a ratio
    /// would pass the defect it is meant to catch.
    @Test("The accumulated row grows in place rather than being copied per child")
    func horizontalRowIsNotCopiedPerChild() {
        let count = 800
        var result = FrameBuffer()
        var freshBuffers = 0
        var lastIdentity = UInt.max
        for _ in 0..<count {
            result.appendHorizontally(Self.styledCell, spacing: 0)
            // Read between appends and never held across one (see above). A row
            // of under 16 bytes is stored inline, with no buffer to name.
            guard result.lines[0].utf8.count > 15 else { continue }
            let identity =
                result.lines[0].utf8.withContiguousStorageIfAvailable { bytes in
                    unsafe bytes.baseAddress.map { unsafe UInt(bitPattern: UnsafeRawPointer($0)) } ?? 0
                } ?? 0
            if identity != lastIdentity { freshBuffers += 1 }
            lastIdentity = identity
        }
        #expect(result.lines == [String(repeating: "\u{1B}[31mx\u{1B}[0m", count: count)] as [String])
        #expect(
            freshBuffers < count / 10,
            "the accumulated row was given a new buffer \(freshBuffers) times for \(count) appends")
    }
}
