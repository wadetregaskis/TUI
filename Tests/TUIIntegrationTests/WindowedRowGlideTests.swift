//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedRowGlideTests.swift
//
//  The rows of a container that windows them glide to their new places when an
//  animated change moves them, as an eager stack's children do
//  (`StackGlideTests`) and as SwiftUI's do in every container (owner ruling
//  WINDOWED-GLIDE b, 2026-12-06; `Tools/SwiftUIProbes/Insertion and removal
//  (FB16)/`). A scroll moves no row (deviations R1), nor does the top-row hold
//  that keeps the rows on screen where they were when rows come above them. A
//  row the window did not draw last frame that the change brings on screen
//  glides in from past the viewport's edge (LAZY-1206 C), as SwiftUI's do.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIForms
@testable import TUIFoundation
@testable import TUITestSupport

/// The containers under test, one for each of a lazy stack's window paths:
/// the append-while-fits walk (`lazyStack`), the uniform window (`uniform`,
/// rows of one line in a scroll view), the exact viewport window (`exact`, a
/// first row of two lines refuting the uniform guess) and the anchored window
/// (`anchored`, the same past 256 rows).
enum GlideShape: String, CaseIterable, Sendable {
    case lazyStack, uniform, exact, anchored

    var scrolls: Bool { self != .lazyStack }

    /// The ids of the rows below the first `count` the shape adds: none, or
    /// enough to take the anchored path.
    var tail: [Int] { self == .anchored ? Array(100..<400) : [] }
}

/// A row's text: its id, fenced so that no id is found inside another.
private func name(_ id: Int) -> String { "<\(id)>" }

/// Where a reader's proxy is kept, for a test to scroll with between frames.
@MainActor
private final class ProxyBox {
    var proxy: ScrollViewProxy?
}

/// `ids` as the rows of `shape`, in a scroll view eight lines tall where the
/// shape scrolls.
private struct GlidingRows: View {
    let ids: [Int]
    let shape: GlideShape
    var box = ProxyBox()

    var body: some View {
        switch shape {
        case .lazyStack:
            LazyVStack(alignment: .leading, spacing: 0) { rows }
        case .uniform, .exact, .anchored:
            ScrollViewReader { proxy in
                let _ = box.proxy = proxy  // swiftlint:disable:this redundant_discardable_let
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { rows } }
                    .frame(height: 8)
            }
        }
    }

    private var rows: some View {
        ForEach(ids + shape.tail, id: \.self) { id in
            // The first row of two lines refutes the uniform guess.
            Text(id == ids.first && shape != .uniform && shape != .lazyStack ? "\(name(id))\n-" : name(id))
        }
    }
}

/// The containers TUI draws as lazy stacks past 256 rows in scroll content
/// (F4), each holding one loop.
enum WindowedContainer: String, CaseIterable, Sendable {
    case groupedForm, groupBox, disclosureGroup
}

/// `ids` in `container`, in a scroll view eight lines tall under a title, with
/// rows `400..<(400 + more)` after them: drawn whole at a few rows, windowed
/// past 256.
private struct ContainedRows: View {
    let ids: [Int]
    let container: WindowedContainer
    let more: Int

    var body: some View {
        switch container {
        case .groupedForm:
            Form { Section("S") { rows } }
                .formStyle(.grouped)
                .frame(height: 8)
        case .groupBox:
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("title")
                    GroupBox { rows }
                }
            }
            .frame(height: 8)
        case .disclosureGroup:
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("title")
                    DisclosureGroup("D", isExpanded: .constant(true)) { rows }
                }
            }
            .frame(height: 8)
        }
    }

    private var rows: some View {
        ForEach(ids + Array(400..<(400 + more)), id: \.self) { Text(name($0)) }
    }
}

/// Columns of a lazy row: `ids`, each two cells wide.
private struct GlidingColumns: View {
    let ids: [Int]

    var body: some View {
        LazyHStack(spacing: 0) { ForEach(ids, id: \.self) { Text("\($0)\($0)") } }
    }
}

/// A view drawn frame by frame as the run loop draws it: the change's
/// transaction in force for the one pass that shows the change.
@MainActor
private final class Frames {
    var context = makeRenderContext(width: 12, height: 12)
    var storage: StateStorage { context.environment.stateStorage! }

    init(reduceMotion: Bool = false) {
        context.environment.canAnimate = true
        context.environment.accessibilityReduceMotion = reduceMotion
    }

    /// `view` at `millis`, under a one-second linear change when `changed`.
    func buffer<V: View>(_ view: V, atMillis millis: Int, changed: Bool = false) -> FrameBuffer {
        context.environment.frameNowNanos = Int64(millis) * 1_000_000
        context.environment.transaction = Transaction(animation: changed ? .linear(duration: 1) : nil)
        storage.beginRenderPass()
        defer { storage.endRenderPass() }
        return renderToBuffer(view, context: context)
    }

    /// The lines drawn, layers included, styling stripped.
    func draw<V: View>(_ view: V, atMillis millis: Int, changed: Bool = false) -> [String] {
        buffer(view, atMillis: millis, changed: changed).withLayersDrawn().lines.map(\.stripped)
    }
}

/// The line row `id` is drawn on, or `nil`.
private func line(of id: Int, in lines: [String]) -> Int? {
    lines.firstIndex { $0.contains(name(id)) }
}

@MainActor
@Suite("A windowed container's rows glide when a change moves them")
struct WindowedRowGlideTests {
    /// The probe's insertion, in each window path: the row below two inserted
    /// rows moves from its old line to its new one with the change's
    /// animation, as an eager stack's child does.
    @Test("A row below an insertion glides down with the change", arguments: GlideShape.allCases)
    func insertionGlides(shape: GlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let after = GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: 5, in: start) == was, "the layout is new, but row 5 starts where it was: \(start)")
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: 5, in: half) == was + 1, "half-way down: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 5, in: end) == was + 2, "arrived: \(end)")
        #expect(line(of: 6, in: end) == was + 3, "and the row below it: \(end)")
    }

    /// And the mirror image: the rows below a removal glide up into its room.
    @Test("A row below a removal glides up with the change", arguments: GlideShape.allCases)
    func removalGlides(shape: GlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let after = GlidingRows(ids: [1, 2, 5, 6], shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: 5, in: start) == was, "row 5 starts where it was: \(start)")
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: 5, in: half) == was - 1, "half-way up: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 5, in: end) == was - 2, "arrived: \(end)")
        #expect(!end.contains { $0.contains(name(3)) || $0.contains(name(4)) }, "the rows removed are gone: \(end)")
    }

    @Test("Without an animation a row moves at once", arguments: GlideShape.allCases)
    func unanimatedChangeMovesAtOnce(shape: GlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let start = frames.draw(GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape), atMillis: 1000)
        #expect(line(of: 5, in: start) == was + 2, "\(start)")
    }

    /// A glide is motion, which Reduce Motion holds still (owner decision
    /// A-D3M-1), as it holds an eager stack's; the rows the change put in
    /// still fade in.
    @Test("Under Reduce Motion a row moves at once", arguments: GlideShape.allCases)
    func reduceMotionMovesAtOnce(shape: GlideShape) throws {
        let frames = Frames(reduceMotion: true)
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let after = GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape)
        let start = frames.buffer(after, atMillis: 1000, changed: true)
        #expect(line(of: 5, in: start.withLayersDrawn().lines.map(\.stripped)) == was + 2)
        #expect(!start.opacityRegions.isEmpty, "the rows put in fade in")
    }

    /// A row the window did not draw has no place to glide from: one below
    /// the window that an insertion above it brings in is placed directly.
    @Test("A row an insertion below the window brings nothing on screen moves", arguments: [GlideShape.uniform, .exact, .anchored])
    func insertionBelowTheWindowMovesNothing(shape: GlideShape) {
        let frames = Frames()
        let ids = Array(1...20)
        // The rows, not the scroll bar, whose thumb the rows below shorten.
        func rows(_ lines: [String]) -> [String] { lines.map { String($0.prefix(8)) } }
        let before = rows(frames.draw(GlidingRows(ids: ids, shape: shape), atMillis: 0))
        let after = GlidingRows(ids: ids.prefix(15) + [50, 51] + ids.dropFirst(15), shape: shape)
        for millis in [1000, 1300, 1600, 2000] {
            let lines = rows(frames.draw(after, atMillis: millis, changed: millis == 1000))
            #expect(lines == before, "\(millis) ms: \(lines)")
        }
    }

    /// The top-row hold keeps the rows on screen where they were when rows
    /// come above them (`ScrollWindowHold.topRow`): the window moves with
    /// them, and nothing on screen moves.
    @Test("Rows inserted above the window move nothing on screen", arguments: [GlideShape.uniform, .exact, .anchored])
    func insertionAboveTheWindowMovesNothing(shape: GlideShape) throws {
        let frames = Frames()
        let ids = Array(1...30)
        let box = ProxyBox()
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 0)
        box.proxy?.scrollTo(10, anchor: .top)
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 100)
        let before = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 200)
        #expect(line(of: 10, in: before) == 0, "scrolled to row 10: \(before)")
        // Two rows after the first, which keeps the first row's two lines in
        // the shapes that have one.
        let after = GlidingRows(ids: [1, 50, 51] + ids.dropFirst(), shape: shape, box: box)
        for millis in [1000, 1300, 1600, 2000] {
            let lines = frames.draw(after, atMillis: millis, changed: millis == 1000)
            #expect(line(of: 10, in: lines) == 0, "\(millis) ms: \(lines)")
            #expect(line(of: 11, in: lines) == 1, "\(millis) ms: \(lines)")
        }
    }

    /// A scroll moves the window, not the rows: a glide under way goes on
    /// where it was going, the rows on screen shifted by the scroll alike.
    @Test("A scroll during a glide moves the gliding row with the rest", arguments: [GlideShape.uniform, .exact, .anchored])
    func scrollDuringAGlide(shape: GlideShape) throws {
        let frames = Frames()
        let box = ProxyBox()
        let ids = [1, 2, 5] + Array(6...30)
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 0)
        let after = GlidingRows(ids: [1, 2, 3, 4] + ids.dropFirst(2), shape: shape, box: box)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        let gap = try #require(line(of: 5, in: start)) - (try #require(line(of: 2, in: start)))
        #expect(gap == 1, "row 5 starts just below row 2: \(start)")
        box.proxy?.scrollTo(2, anchor: .top)
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: 2, in: half) == 0, "scrolled to row 2: \(half)")
        #expect(line(of: 5, in: half) == 2, "half-way down, below row 2 as it was: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 5, in: end) == 3, "arrived: \(end)")
    }

    /// The row just past the viewport, which the window draws for the focus
    /// ring, glides in across its edge as a removal above closes up; the row
    /// past that, which the window did not draw, is placed directly.
    @Test("A row glides in across the viewport's edge", arguments: [GlideShape.uniform, .exact, .anchored])
    func glideAcrossTheWindowEdge(shape: GlideShape) throws {
        let frames = Frames()
        let ids = Array(1...30)
        let before = frames.draw(GlidingRows(ids: ids, shape: shape), atMillis: 0)
        let last = try #require(before.prefix(8).lastIndex { $0.contains("<") })
        let next = try #require(Int(before[last].filter(\.isNumber))) + 1
        #expect(line(of: next, in: before) == nil, "row \(next) is below the viewport: \(before)")
        let after = GlidingRows(ids: ids.filter { $0 != 3 && $0 != 4 }, shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: next - 1, in: start) == last, "the last row starts where it was: \(start)")
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: next, in: half) == last, "half-way in: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: next, in: end) == last - 1, "arrived: \(end)")
    }

    /// A row the window did not draw last frame, which the change brings on
    /// screen from past the viewport's edge, glides in from there as the rows
    /// beside it move, as SwiftUI's do: four rows removed above, the row two
    /// past the last one shown (not drawn, not even for the focus ring) starts
    /// four lines lower, past the edge, and is half-way, on the last line, at
    /// half time.
    @Test("A row the window did not draw glides in from past its edge", arguments: [GlideShape.uniform, .exact, .anchored])
    func undrawnRowGlidesIn(shape: GlideShape) throws {
        let frames = Frames()
        let ids = Array(1...30)
        let before = frames.draw(GlidingRows(ids: ids, shape: shape), atMillis: 0)
        let last = try #require(before.lastIndex { $0.contains("<") })
        let shown = try #require(Int(before[last].filter(\.isNumber)))
        let entering = shown + 2
        #expect(line(of: entering, in: before) == nil, "row \(entering) is below the viewport: \(before)")
        let after = GlidingRows(ids: ids.filter { !(3...6).contains($0) }, shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: entering, in: start) == nil, "it starts past the edge: \(start)")
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: entering, in: half) == last, "half-way in: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: entering, in: end) == last - 2, "arrived: \(end)")
    }

    /// A container drawn as a lazy stack past 256 rows glides its rows as the
    /// same container drawn whole does: frame for frame, the row below an
    /// insertion is on the same line in both (WINDOWED-FIX found the first two
    /// to five frames differed). A short `GroupBox`'s or `DisclosureGroup`'s
    /// rows are a `ForEach` drawn on its own, which glides them as an eager
    /// column does.
    @Test(
        "A long windowed container's rows glide as the same container's drawn whole",
        arguments: WindowedContainer.allCases)
    func longContainerGlidesAsShortOne(container: WindowedContainer) {
        func lines(more: Int) -> [[String]] {
            let frames = Frames()
            _ = frames.draw(ContainedRows(ids: [1, 2, 5, 6], container: container, more: more), atMillis: 0)
            let after = ContainedRows(ids: [1, 2, 3, 4, 5, 6], container: container, more: more)
            return [1000, 1250, 1500, 1750, 2000].map { millis in
                frames.draw(after, atMillis: millis, changed: millis == 1000)
            }
        }
        let short = lines(more: 2)
        let long = lines(more: 400)
        for (frame, (whole, windowed)) in zip(short, long).enumerated() {
            #expect(line(of: 5, in: windowed) == line(of: 5, in: whole), "frame \(frame): \(whole) / \(windowed)")
        }
        #expect(line(of: 5, in: short[0]) != line(of: 5, in: short[4]), "the row moved: \(short)")
    }

    /// A lazy row's columns glide along it.
    @Test("A column after an insertion in a lazy row glides across")
    func lazyRowGlides() {
        let frames = Frames()
        _ = frames.draw(GlidingColumns(ids: [1, 4]), atMillis: 0)
        let start = frames.draw(GlidingColumns(ids: [1, 2, 3, 4]), atMillis: 1000, changed: true)
        #expect(start[0].hasPrefix("1144"), "\(start)")
        #expect(frames.draw(GlidingColumns(ids: [1, 2, 3, 4]), atMillis: 1500)[0].hasPrefix("112244"))
        #expect(frames.draw(GlidingColumns(ids: [1, 2, 3, 4]), atMillis: 2000)[0].hasPrefix("11223344"))
    }
}
