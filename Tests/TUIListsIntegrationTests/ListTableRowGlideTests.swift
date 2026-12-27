//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTableRowGlideTests.swift
//
//  A `List`'s and a `Table`'s rows glide to their new places when an animated
//  change moves them, as a lazy stack's do (`WindowedRowGlideTests`) and as
//  SwiftUI's do (owner ruling WINDOWED-GLIDE b, 2026-12-06). Both compose
//  their rows as lines, so a gliding row's lines are drawn off its own, over
//  the rows there. A scroll moves no row (deviations R1), nor does the
//  top-row hold that keeps the rows on screen where they were when rows come
//  above them. A row the window did not draw last frame that the change brings
//  on screen glides in from past the viewport's edge (LAZY-1206 C).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUILists
import TUITables
@testable import TUITestSupport

/// The containers under test. `stringList` is a list with no selection over
/// `String` ids, whose rows are keyed by those ids rather than their places.
enum LineGlideShape: String, CaseIterable, Sendable {
    case list, stringList, table
}

/// A row's text: its id, fenced so that no id is found inside another.
private func name(_ id: Int) -> String { "<\(id)>" }

/// A table's row.
private struct Row: Identifiable {
    let id: Int
    var name: String { "<\(id)>" }
}

/// Where a reader's proxy is kept, for a test to scroll with between frames.
@MainActor
private final class ProxyBox {
    var proxy: ScrollViewProxy?

    /// Scrolls to the row of `id`, named as `shape` names its rows: a
    /// `String` for the list keyed by them, which an `Int` does not find,
    /// as it does not in SwiftUI.
    func scroll(to id: Int, in shape: LineGlideShape) {
        if shape == .stringList {
            proxy?.scrollTo("\(id)", anchor: .top)
        } else {
            proxy?.scrollTo(id, anchor: .top)
        }
    }
}

/// `ids` as the rows of `shape`, ten lines tall, in a reader whose proxy
/// `box` keeps.
private struct GlidingRows: View {
    let ids: [Int]
    let shape: LineGlideShape
    var box = ProxyBox()

    var body: some View {
        ScrollViewReader { proxy in
            let _ = box.proxy = proxy  // swiftlint:disable:this redundant_discardable_let
            switch shape {
            case .list:
                List(ids, id: \.self) { Text(name($0)) }
            case .stringList:
                List(ids.map { "\($0)" }, id: \.self) { Text(name(Int($0) ?? 0)) }
            case .table:
                Table(ids.map(Row.init)) { TableColumn("N", value: \Row.name) }
            }
        }
        .frame(height: 10)
    }
}

/// A view drawn frame by frame as the run loop draws it: the change's
/// transaction in force for the one pass that shows the change.
@MainActor
private final class Frames {
    var context = makeRenderContext(width: 16, height: 12)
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
@Suite("A list's and a table's rows glide when a change moves them")
struct ListTableRowGlideTests {
    @Test("A row below an insertion glides down with the change", arguments: LineGlideShape.allCases)
    func insertionGlides(shape: LineGlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let after = GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: 5, in: start) == was, "row 5 starts where it was: \(start)")
        let half = frames.draw(after, atMillis: 1500)
        #expect(line(of: 5, in: half) == was + 1, "half-way down: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 5, in: end) == was + 2, "arrived: \(end)")
        #expect(line(of: 6, in: end) == was + 3, "and the row below it: \(end)")
    }

    @Test("A row below a removal glides up with the change", arguments: LineGlideShape.allCases)
    func removalGlides(shape: LineGlideShape) throws {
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
    }

    @Test("A row moved again part-way goes on from where it is", arguments: LineGlideShape.allCases)
    func movedAgainPartWay(shape: LineGlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let first = GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape)
        _ = frames.draw(first, atMillis: 1000, changed: true)
        let half = frames.draw(first, atMillis: 1500)
        #expect(line(of: 5, in: half) == was + 1, "half-way down: \(half)")
        let second = GlidingRows(ids: [1, 2, 3, 4, 7, 8, 5, 6], shape: shape)
        let again = frames.draw(second, atMillis: 1500, changed: true)
        #expect(line(of: 5, in: again) == was + 1, "on from there: \(again)")
        let end = frames.draw(second, atMillis: 2500)
        #expect(line(of: 5, in: end) == was + 4, "arrived: \(end)")
    }

    /// A row the window did not draw last frame, which the change brings on
    /// screen from past the viewport's edge, glides in from there as the rows
    /// beside it move, as SwiftUI's do: four rows removed above, the row two
    /// past the last one shown (not drawn, not even for the focus ring) starts
    /// four lines lower, past the edge, and is half-way, on the last line, at
    /// half time.
    @Test("A row the window did not draw glides in from past its edge", arguments: LineGlideShape.allCases)
    func undrawnRowGlidesIn(shape: LineGlideShape) throws {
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

    @Test("Without an animation a row moves at once", arguments: LineGlideShape.allCases)
    func unanimatedChangeMovesAtOnce(shape: LineGlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let was = try #require(line(of: 5, in: before), "\(before)")
        let start = frames.draw(GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape), atMillis: 1000)
        #expect(line(of: 5, in: start) == was + 2, "\(start)")
    }

    /// A glide is motion, which Reduce Motion holds still (owner decision
    /// A-D3M-1); the rows the change put in still fade in.
    @Test("Under Reduce Motion a row moves at once", arguments: LineGlideShape.allCases)
    func reduceMotionMovesAtOnce(shape: LineGlideShape) throws {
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
    /// The rows on screen stay where they are (the scroll bar's thumb does
    /// not: there are more rows).
    @Test("An insertion below the window moves nothing on screen", arguments: LineGlideShape.allCases)
    func insertionBelowTheWindowMovesNothing(shape: LineGlideShape) {
        let frames = Frames()
        let ids = Array(1...20)
        let before = frames.draw(GlidingRows(ids: ids, shape: shape), atMillis: 0)
        let after = GlidingRows(ids: ids.prefix(15) + [50, 51] + ids.dropFirst(15), shape: shape)
        for millis in [1000, 1300, 1600, 2000] {
            let lines = frames.draw(after, atMillis: millis, changed: millis == 1000)
            for id in ids {
                #expect(line(of: id, in: lines) == line(of: id, in: before), "\(millis) ms, row \(id): \(lines)")
            }
        }
    }

    /// The top-row hold keeps the rows on screen where they were when rows
    /// come above them: the window moves with them, and nothing on screen
    /// moves.
    @Test("Rows inserted above the window move nothing on screen", arguments: LineGlideShape.allCases)
    func insertionAboveTheWindowMovesNothing(shape: LineGlideShape) throws {
        let frames = Frames()
        let ids = Array(1...30)
        let box = ProxyBox()
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 0)
        box.scroll(to: 10, in: shape)
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 100)
        let before = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 200)
        let top = try #require(line(of: 10, in: before), "scrolled to row 10: \(before)")
        let after = GlidingRows(ids: [1, 50, 51] + ids.dropFirst(), shape: shape, box: box)
        for millis in [1000, 1300, 1600, 2000] {
            let lines = frames.draw(after, atMillis: millis, changed: millis == 1000)
            #expect(line(of: 10, in: lines) == top, "\(millis) ms: \(lines)")
            #expect(line(of: 11, in: lines) == top + 1, "\(millis) ms: \(lines)")
        }
    }

    /// A scroll moves the window, not the rows: a glide under way goes on
    /// where it was going, the rows on screen shifted by the scroll alike.
    @Test("A scroll during a glide moves the gliding row with the rest", arguments: LineGlideShape.allCases)
    func scrollDuringAGlide(shape: LineGlideShape) throws {
        let frames = Frames()
        let box = ProxyBox()
        let ids = [1, 2, 5] + Array(6...30)
        _ = frames.draw(GlidingRows(ids: ids, shape: shape, box: box), atMillis: 0)
        let after = GlidingRows(ids: [1, 2, 3, 4] + ids.dropFirst(2), shape: shape, box: box)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        let two = try #require(line(of: 2, in: start))
        #expect(line(of: 5, in: start) == two + 1, "row 5 starts just below row 2: \(start)")
        box.scroll(to: 2, in: shape)
        let half = frames.draw(after, atMillis: 1500)
        let scrolled = try #require(line(of: 2, in: half), "\(half)")
        #expect(scrolled == two - 1, "scrolled a row: \(half)")
        #expect(line(of: 5, in: half) == scrolled + 2, "half-way down, below row 2 as it was: \(half)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 5, in: end) == scrolled + 3, "arrived: \(end)")
    }

    /// A scroll under an animation moves the window, not the rows: on every
    /// frame of it, whether it moves a row or a page, the rows on screen are
    /// the rows in order, one after another (deviations R1; the frames an
    /// animated scroll asks on, which skip the per-row lookup). Every frame is
    /// drawn under the animation, as an app stating one over its rows does.
    @Test("An animated scroll moves every row with the window", arguments: LineGlideShape.allCases)
    func animatedScrollGlidesNothing(shape: LineGlideShape) throws {
        let frames = Frames()
        let box = ProxyBox()
        let view = GlidingRows(ids: Array(1...40), shape: shape, box: box)
        _ = frames.draw(view, atMillis: 0)
        for (step, target) in [2, 3, 4, 12, 11, 30, 1].enumerated() {
            box.scroll(to: target, in: shape)
            for millis in [0, 50, 150, 300, 600] {
                let at = 1000 * (step + 1) + millis
                let lines = frames.draw(view, atMillis: at, changed: true)
                let rows = lines.indices.compactMap { y in (1...40).first { lines[y].contains(name($0)) }.map { (y, $0) } }
                let first = try #require(rows.first, "\(at) ms: \(lines)")
                for (y, id) in rows {
                    #expect(id - first.1 == y - first.0, "\(at) ms, row \(id) out of step: \(lines)")
                }
            }
        }
    }

    /// A row moved from the bottom to the top starts where it was, and so do
    /// the rows it passed: the order changed, which no scroll does.
    @Test("A row moved to the top glides there", arguments: LineGlideShape.allCases)
    func reorderGlides(shape: LineGlideShape) throws {
        let frames = Frames()
        let before = frames.draw(GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape), atMillis: 0)
        let six = try #require(line(of: 6, in: before))
        let one = try #require(line(of: 1, in: before))
        let after = GlidingRows(ids: [6, 1, 2, 3, 4, 5], shape: shape)
        let start = frames.draw(after, atMillis: 1000, changed: true)
        #expect(line(of: 6, in: start) == six, "row 6 starts where it was: \(start)")
        #expect(line(of: 1, in: start) == one, "row 1 too: \(start)")
        let end = frames.draw(after, atMillis: 2000)
        #expect(line(of: 6, in: end) == one, "arrived at the top: \(end)")
        #expect(line(of: 1, in: end) == one + 1, "\(end)")
    }

    /// A gliding row's lines leave its own blank: no row is drawn twice.
    @Test("A gliding row is drawn once", arguments: LineGlideShape.allCases)
    func glidingRowDrawnOnce(shape: LineGlideShape) throws {
        let frames = Frames()
        _ = frames.draw(GlidingRows(ids: [1, 2, 5, 6], shape: shape), atMillis: 0)
        let after = GlidingRows(ids: [1, 2, 3, 4, 5, 6], shape: shape)
        _ = frames.draw(after, atMillis: 1000, changed: true)
        let half = frames.draw(after, atMillis: 1500)
        for id in [1, 2, 5, 6] {
            #expect(half.filter { $0.contains(name(id)) }.count == 1, "row \(id) once: \(half)")
        }
    }
}
