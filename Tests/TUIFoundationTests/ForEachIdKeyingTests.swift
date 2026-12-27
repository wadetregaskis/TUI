//  🖥️ TUI — A Terminal UI framework for Swift
//  ForEachIdKeyingTests.swift
//
//  `ForEach` keys each row by its id, and SwiftUI tells ids apart by their
//  `Hashable` value. TUI keyed rows by the id's DESCRIPTION, so two distinct
//  ids that print alike — two `Date`s within one second — shared one
//  identity: the second row read the first row's `@State`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("ForEach keys rows by the id's value")
struct ForEachIdKeyingTests {
    /// Shows the label its `@State` was first given, so a row that shares
    /// another's identity shows the other's label.
    private struct Row: View {
        @State private var shown: String
        init(label: String) { _shown = State(initialValue: label) }
        var body: some View { Text(shown) }
    }

    @Test("Two Dates in one second keep their own state")
    func datesWithOneDescriptionAreDistinctRows() {
        let early = Date(timeIntervalSinceReferenceDate: 0)
        let late = Date(timeIntervalSinceReferenceDate: 0.5)
        #expect(String(describing: early) == String(describing: late), "the premise: they print alike")

        let view = VStack {
            ForEach([early, late], id: \.self) { date in
                Row(label: "at \(date.timeIntervalSinceReferenceDate)")
            }
        }
        let lines = renderToBuffer(view, context: makeRenderContext(width: 20, height: 4))
            .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(lines == ["at 0.0", "at 0.5"] as [String], "\(lines)")
    }

    @Test("identityKey tells apart ids that print alike")
    func keysOfAlikeIdsDiffer() {
        let early = Date(timeIntervalSinceReferenceDate: 0)
        let late = Date(timeIntervalSinceReferenceDate: 0.5)
        #expect(identityKey(early) != identityKey(late))
        #expect(identityKey(early) == identityKey(Date(timeIntervalSinceReferenceDate: 0)))
    }

    /// Scroll targeting (`scrollTo`, `ScrollPosition`, `ScrollAnchor`) keys a
    /// target from an `AnyHashable`'s base, a ForEach row from the id as its
    /// own type: the two have to agree, or a scroll request misses its row.
    @Test("An erased id keys like the id itself")
    func erasedIdsKeyAlike() {
        let date = Date(timeIntervalSinceReferenceDate: 0.5)
        #expect(identityKey(AnyHashable(date).base) == identityKey(date))
        #expect(identityKey(AnyHashable(date)) == identityKey(date))
        #expect(identityKey(AnyHashable(5).base) == identityKey(5))
        #expect(identityKey(AnyHashable("row").base) == identityKey("row"))
        enum Kind: Hashable { case alpha }
        #expect(identityKey(AnyHashable(Kind.alpha).base) == identityKey(Kind.alpha))
    }

    @Test("A row keeps its @State when its Hashable id is equal but describes itself differently")
    func equalIdWithChangedDescriptionKeepsRowState() {
        struct Item: Hashable {
            let id: Int
            var title: String
            static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
            func hash(into hasher: inout Hasher) { hasher.combine(id) }
        }
        let context = makeRenderContext(width: 20, height: 4)
        let firstView = VStack {
            ForEach([Item(id: 1, title: "before")], id: \.self) { item in
                Row(label: item.title)
            }
        }
        let firstLines = renderToBuffer(firstView, context: context)
            .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(firstLines == ["before"])

        let secondView = VStack {
            ForEach([Item(id: 1, title: "after")], id: \.self) { item in
                Row(label: item.title)
            }
        }
        let secondLines = renderToBuffer(secondView, context: context)
            .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(secondLines == ["before"], "row @State should persist across equal-id update, got \(secondLines)")
    }

    @Test("AnyHashable(5) and AnyHashable(\"5\") keep distinct row state in ForEach")
    func anyHashableIntAndStringStayDistinct() {
        let items: [AnyHashable] = [AnyHashable(5), AnyHashable("5")]
        let view = VStack {
            ForEach(items, id: \.self) { item in
                Row(label: item.base is Int ? "int" : "str")
            }
        }
        let lines = renderToBuffer(view, context: makeRenderContext(width: 20, height: 4))
            .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(lines == ["int", "str"], "AnyHashable(5) and AnyHashable(\"5\") must not share @State, got \(lines)")
    }

    /// A row of several views is built by another path than a row of one, and
    /// kept the plain key: the two rows' first views shared their state.
    @Test("AnyHashable(5) and AnyHashable(\"5\") keep distinct state in rows of two views")
    func anyHashableIntAndStringStayDistinctInTwoViewRows() {
        let items: [AnyHashable] = [AnyHashable(5), AnyHashable("5")]
        let view = VStack {
            ForEach(items, id: \.self) { item in
                Row(label: item.base is Int ? "int" : "str")
                Text("-")
            }
        }
        let lines = renderToBuffer(view, context: makeRenderContext(width: 20, height: 6))
            .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(lines == ["int", "-", "str", "-"], "\(lines)")
    }

    /// The loop marked its rows' keys by the id's type, where the rest keyed
    /// them plainly: the collection's key and the row's own disagreed.
    @Test("A loop's rows are keyed as a request for them is", arguments: [true, false])
    func rowsAreKeyedAsRequestsAre(erased: Bool) {
        let ids: [AnyHashable] = [AnyHashable(5), AnyHashable("5"), AnyHashable("name")]
        let loop = ForEach(ids, id: \.self) { _ in Text("row") }
        let rows = resolveChildViews(from: loop, context: makeRenderContext(width: 20, height: 6))
        #expect(rows.count == 3)
        for (row, id) in zip(rows, ids) {
            // As `ScrollViewReader`, and as `ScrollPosition` and `ScrollAnchor`.
            let request = erased ? identityKey(id.base) : identityKey(id)
            #expect(row.matchesSeekKey(request), "\(id)")
        }
        #expect(!rows[0].matchesSeekKey(identityKey("5")) && !rows[1].matchesSeekKey(identityKey(5)))
    }
}
