//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollTagSession.swift
//
//  `session/scroll-tag-*`: `ScrollViewProxy.scrollTo` in a `VStack` of 1,000
//  rows, a `LazyVStack` of 10,000 and a `List` of 10,000, each row a
//  `ForEach` row with a `.id(_:)` tag on a `Text` inside it: what a scroll to
//  a row by its element's id costs (`seek-hit`), to a row by the tag inside it
//  (`seek-tag`), which no row's id matches, so the rows before it are built
//  and measured to look inside them, and to a key nobody has (`seek-absent`),
//  which looks in every row; and back to the top between each (`seek-top`).
//  Each `write-*` names the next target (the scroll runs in that frame's
//  `onChange`), and the `seek-*` frame after it places it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import TUI
import TUICore

/// The container a ``ScrollTagSession`` scrolls.
enum ScrollTagShape: String, CaseIterable {
    case eager, lazy, list

    /// How many rows it holds.
    var rows: Int { self == .eager ? 1_000 : 10_000 }

    /// The line the registry describes it with.
    var summary: String {
        let container = ["eager": "VStack", "lazy": "LazyVStack", "list": "List"][rawValue] ?? rawValue
        return "scrollTo in a \(container) of \(rows) rows: by an element's id, by a tag inside a row, and an absent key"
    }
}

/// What the next scroll names.
enum ScrollTagTarget: Equatable {
    case element(Int)
    case tag(String)
}

/// The target the page scrolls to when it changes.
@Observable
@MainActor
final class ScrollTagModel {
    var target: ScrollTagTarget?
}

/// A row: "row", then its index, which carries the tag `"t<index>"`.
struct ScrollTagRow: View {
    let index: Int

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: "row")
            Text(verbatim: "\(index)").id("t\(index)")
        }
    }
}

/// The shape's rows under a reader that scrolls to `model.target` when it
/// changes.
struct ScrollTagPage: View {
    let shape: ScrollTagShape
    let model: ScrollTagModel

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(shape.rows) rows, scrollTo by id and by tag").bold()
                container
            }
            .onChange(of: model.target) { _, target in
                switch target {
                case .element(let id): proxy.scrollTo(id, anchor: .top)
                case .tag(let tag): proxy.scrollTo(tag, anchor: .top)
                case nil: break
                }
            }
        }
    }

    @ViewBuilder private var container: some View {
        let rows = ForEach(0..<shape.rows, id: \.self) { ScrollTagRow(index: $0) }
        switch shape {
        case .eager: ScrollView { VStack(alignment: .leading, spacing: 0) { rows } }
        case .lazy: ScrollView { LazyVStack(alignment: .leading, spacing: 0) { rows } }
        case .list: List { rows }
        }
    }
}

/// A write naming the next target (`write-<kind>`), then the frame that
/// places it (`seek-<kind>`), over and over: far by id, top, far by tag,
/// top, absent, top.
@MainActor
final class ScrollTagSession: StressSession {
    private let shape: ScrollTagShape
    private let model = ScrollTagModel()
    private var writes = 0

    init(_ shape: ScrollTagShape) {
        self.shape = shape
    }

    var page: ScrollTagPage { ScrollTagPage(shape: shape, model: model) }

    func makeApp(width: Int, height: Int) -> HeadlessApp? {
        HeadlessApp(SessionHost(page: page), width: width, height: height, host: .process)
    }

    func step(_ index: Int) -> SessionStep {
        let far = shape.rows * 9 / 10
        let kinds: [(name: String, target: ScrollTagTarget)] = [
            ("hit", .element(far)), ("top", .element(0)), ("tag", .tag("t\(far)")), ("top", .element(0)),
            ("absent", .tag("absent-\(writes)")), ("top", .element(0)),
        ]
        let kind = kinds[(index / 2) % kinds.count]
        guard index.isMultiple(of: 2) else { return SessionStep(action: "seek-\(kind.name)") }
        model.target = kind.target
        writes += 1
        return SessionStep(action: "write-\(kind.name)")
    }

    static func descriptor(_ shape: ScrollTagShape) -> SessionDescriptor {
        SessionDescriptor(
            id: "scroll-tag-\(shape.rawValue)",
            summary: shape.summary,
            exercises:
                "ScrollViewProxy.scrollTo by a ForEach element's id, which builds no row to find, and by a .id "
                + "tag inside a row, which builds and measures the rows before it, and an absent key, every row",
            make: { _, width, height, cold in DrivenSession(ScrollTagSession(shape), width: width, height: height, cold: cold) },
            size: (80, 24))
    }
}
