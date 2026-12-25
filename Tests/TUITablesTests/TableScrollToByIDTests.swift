//  🖥️ TUI — A Terminal UI framework for Swift
//  TableScrollToByIDTests.swift
//
//  `ScrollViewProxy.scrollTo` reaching a long `Table`: the row is found by
//  comparing ids, where the request's id is of the rows' id type, rather than
//  by spelling every row's identity key until it turns up.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUITables
@testable import TUITestSupport
@testable import TUIView

private final class ProxyBox: @unchecked Sendable {
    var proxy: ScrollViewProxy?
}

/// An id that is not a string, an integer or a UUID, as an app's often is:
/// keyed by its description and hash. Equal by its number alone; the note
/// rides along in the description, as a label might.
private struct RecordID: Hashable, Sendable, CustomStringConvertible {
    var number: Int
    var note = ""

    var description: String { "record \(number) \(note)" }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.number == rhs.number }
    func hash(into hasher: inout Hasher) { hasher.combine(number) }
}

private struct Record: Identifiable, Sendable {
    let id: RecordID
}

@MainActor
@Suite("scrollTo finds a Table's row by its id")
struct TableScrollToByIDTests {
    private static let viewport = 6

    private func renderFrame(_ view: some View, tuiContext: TUIContext, focusManager: FocusManager) -> [String] {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tuiContext)
        let context = RenderContext(
            availableWidth: 30, availableHeight: Self.viewport + 2, environment: environment, tuiContext: tuiContext,
            identity: ViewIdentity(rootType: Self.self))
        tuiContext.preferences.beginRenderPass()
        tuiContext.stateStorage.beginRenderPass()
        tuiContext.renderCache.beginRenderPass()
        focusManager.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        focusManager.endRenderPass()
        tuiContext.stateStorage.endRenderPass()
        tuiContext.renderCache.removeInactive()
        return buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
    }

    private func table(_ rows: [Record], box: ProxyBox) -> some View {
        ScrollViewReader { proxy in
            // A side effect in a @ViewBuilder closure, which takes declarations,
            // not statements: see ScrollViewReaderTests.
            // swiftlint:disable:next redundant_discardable_let
            let _ = box.proxy = proxy
            Table(rows) {
                TableColumn("N") { (row: Record) in Text(verbatim: "item \(row.id.number)") }
            }
            .frame(height: Self.viewport + 2)
        }
    }

    /// The numbers of the rows a frame shows, top to bottom.
    private func shown(_ lines: [String]) -> [Int] {
        lines.compactMap { line in
            line.range(of: #"item \d+"#, options: .regularExpression).flatMap { Int(line[$0].dropFirst(5)) }
        }
    }

    @Test("A long table lands each request's row on top, and again where the rows have moved it")
    func landsAndFollowsTheRows() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        let box = ProxyBox()
        let count = 200_000
        let rows = (0..<count).map { Record(id: RecordID(number: $0)) }
        _ = renderFrame(table(rows, box: box), tuiContext: tuiContext, focusManager: focusManager)
        for target in [150_000, 3, count - 10, 77_777] {
            box.proxy?.scrollTo(RecordID(number: target), anchor: .top)
            let frame = shown(renderFrame(table(rows, box: box), tuiContext: tuiContext, focusManager: focusManager))
            #expect(frame.first == target, "\(target): \(frame)")
        }
        // The rows reversed: the same id is now near the other end.
        let reversed = Array(rows.reversed())
        _ = renderFrame(table(reversed, box: box), tuiContext: tuiContext, focusManager: focusManager)
        box.proxy?.scrollTo(RecordID(number: 150_000), anchor: .top)
        let moved = shown(renderFrame(table(reversed, box: box), tuiContext: tuiContext, focusManager: focusManager))
        #expect(moved.first == 150_000 && moved.dropFirst().first == 149_999, "\(moved)")
        // An id no row has moves nothing.
        box.proxy?.scrollTo(RecordID(number: count + 5), anchor: .top)
        let unknown = shown(renderFrame(table(reversed, box: box), tuiContext: tuiContext, focusManager: focusManager))
        #expect(unknown == moved, "\(unknown)")
    }

    @Test("A row is found by an id equal to its own, as SwiftUI finds it, however differently the two describe themselves")
    func comparesIDsNotTheirKeys() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        let box = ProxyBox()
        let rows = (0..<500).map { Record(id: RecordID(number: $0, note: "stored")) }
        _ = renderFrame(table(rows, box: box), tuiContext: tuiContext, focusManager: focusManager)
        // Equal to the row's id, described otherwise.
        let asked = RecordID(number: 321, note: "asked")
        #expect(String(describing: asked) != String(describing: rows[321].id))
        box.proxy?.scrollTo(asked, anchor: .top)
        let frame = shown(renderFrame(table(rows, box: box), tuiContext: tuiContext, focusManager: focusManager))
        #expect(frame.first == 321, "\(frame)")
    }

    @Test("A million-row table with Comparable struct IDs resolves scrollTo and unsorted fallback")
    func millionRowComparableAndUnsortedFallback() {
        struct RowID: Hashable, Sendable, Comparable {
            let raw: Int
            static func < (lhs: Self, rhs: Self) -> Bool { lhs.raw < rhs.raw }
        }
        struct BigRow: Identifiable, Sendable {
            let id: RowID
        }

        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        let box = ProxyBox()
        let count = 1_000_000
        let rows = (0..<count).map { BigRow(id: RowID(raw: $0)) }
        let makeTable: ([BigRow]) -> AnyView = { data in
            AnyView(
                ScrollViewReader { proxy in
                    // swiftlint:disable:next redundant_discardable_let
                    let _ = box.proxy = proxy
                    Table(data) {
                        TableColumn("N") { (row: BigRow) in Text(verbatim: "item \(row.id.raw)") }
                    }
                    .frame(height: Self.viewport + 2)
                }
            )
        }

        _ = renderFrame(makeTable(rows), tuiContext: tuiContext, focusManager: focusManager)
        for target in [999_000, 0, 500_123, count - 10] {
            box.proxy?.scrollTo(RowID(raw: target), anchor: .top)
            let frame = shown(renderFrame(makeTable(rows), tuiContext: tuiContext, focusManager: focusManager))
            #expect(frame.first == target, "\(target): \(frame)")
        }

        // Unsorted Comparable rows: binary search misses, linear fallback still finds the exact row.
        var unsorted = (0..<200).map { BigRow(id: RowID(raw: $0)) }
        unsorted.swapAt(5, 180)
        _ = renderFrame(makeTable(unsorted), tuiContext: tuiContext, focusManager: focusManager)
        box.proxy?.scrollTo(RowID(raw: 180), anchor: .top)
        let unsortedFrame = shown(renderFrame(makeTable(unsorted), tuiContext: tuiContext, focusManager: focusManager))
        #expect(unsortedFrame.first == 180, "\(unsortedFrame)")
    }
}
