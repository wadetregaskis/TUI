//  🖥️ TUI — A Terminal UI framework for Swift
//  CompositeMembersUnderModifiersTests.swift
//
//  A view of the app's own whose `body` is several views is those views to
//  its container under modifiers too, each modified, and erased into an
//  `AnyView` — as SwiftUI's is (measured on macOS 15.8,
//  `Tools/SwiftUIProbes/Sections and subview counting/composite-bodies.out`:
//  `Rows().padding(.leading, 5)` lays `a` at 5 and `b` at 30). It was one
//  child under any modifier and in any `AnyView`, its body stacked in a
//  column: a menu handed a view of its items erased drew them as one item,
//  as wide as the window.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// Two views, as a body.
private struct Pair: View {
    let tag: String
    var body: some View {
        Text("\(tag)a")
        Text("\(tag)b")
    }
}

/// A test-local environment value.
private struct PairLabelKey: EnvironmentKey {
    static let defaultValue = "unset"
}

extension EnvironmentValues {
    fileprivate var pairLabel: String {
        get { self[PairLabelKey.self] }
        set { self[PairLabelKey.self] = newValue }
    }
}

/// A body of two views, the first reading the environment.
private struct LabelledPair: View {
    @Environment(\.pairLabel) private var label
    var body: some View {
        Text(label)
        Text("x")
    }
}

/// A body of two views, the first saying whether it is enabled.
private struct EnabledPair: View {
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Text(isEnabled ? "on" : "off")
        Text("x")
    }
}

/// What a layout was handed.
@MainActor
private final class SubviewTally {
    var count = -1
}

private struct TallyingLayout: Layout {
    let tally: SubviewTally

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        // A layout is always called on the main thread.
        MainActor.assumeIsolated { tally.count = subviews.count }
        return ViewSize(width: 1, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(in: bounds, anchor: .topLeading, proposal: proposal) }
    }
}

@MainActor
@Suite("A view whose body is several views is several children under modifiers and erased")
struct CompositeMembersUnderModifiersTests {
    private func firstLine(_ view: some View) -> String? {
        renderToBuffer(view, context: makeRenderContext(width: 30, height: 6))
            .lines.map(\.stripped).first?.replacingOccurrences(of: " +$", with: "", options: .regularExpression)
    }

    private func layoutCount(@ViewBuilder _ content: () -> some View) -> Int {
        let tally = SubviewTally()
        _ = firstLine(TallyingLayout(tally: tally)(content))
        return tally.count
    }

    @Test("Under a modifier, each of its views is modified")
    func modified() {
        #expect(firstLine(HStack(spacing: 1) { Pair(tag: "r").padding(.leading, 1); Text("c") }) == " ra  rb c")
        #expect(layoutCount { Pair(tag: "r").padding(1) } == 2)
        #expect(layoutCount { Pair(tag: "r").padding(1).frame(width: 4); Text("c") } == 3)
    }

    @Test("Under an environment wrapper, its body reads the wrapper's value")
    func underEnvironmentWrappers() {
        #expect(firstLine(HStack(spacing: 1) { LabelledPair().environment(\.pairLabel, "set") }) == "set x")
        #expect(firstLine(HStack(spacing: 1) { EnabledPair().disabled(true) }) == "off x")
        #expect(layoutCount { LabelledPair().environment(\.pairLabel, "set").foregroundStyle(.red) } == 2)
    }

    @Test("Erased into an AnyView, bare or modified, it is its views")
    func erased() {
        #expect(firstLine(HStack(spacing: 1) { AnyView(Pair(tag: "r")); Text("c") }) == "ra rb c")
        #expect(layoutCount { AnyView(Pair(tag: "r")) } == 2)
        let modified = AnyView(LabelledPair().environment(\.pairLabel, "set").padding(.leading, 1))
        #expect(firstLine(HStack(spacing: 1) { modified }) == " set  x")
        #expect(layoutCount { AnyView(AnyView(Pair(tag: "r").padding(1))) } == 2)
    }

    /// SwiftUI lays out an effect's several views apart and fires the effect
    /// once (measured, `composite-bodies.out`: `Rows().onAppear` fired 1).
    @Test("Under an effect, each of its views is laid out and the effect fires once")
    func underAnEffect() {
        var appeared = 0
        #expect(layoutCount { Pair(tag: "r").onAppear { appeared += 1 } } == 2)
        #expect(appeared == 1)
        appeared = 0
        #expect(firstLine(HStack(spacing: 1) { AnyView(Pair(tag: "r").onAppear { appeared += 1 }) }) == "ra rb")
        #expect(appeared == 1)
    }

    /// A loop counts its rows from their type (`staticMemberCount`), and lays
    /// out each row's members as the walk resolves them: the two must agree,
    /// or a row of a modified pair beside a view was counted two and drawn
    /// three.
    @Test("A loop whose row holds one counts each row's views as the walk draws them")
    func countedAsDrawn() {
        #expect(staticMemberCount(type(of: Pair(tag: "r").padding(1))) == 2)
        #expect(staticMemberCount(type(of: Pair(tag: "r").environment(\.pairLabel, "set"))) == 2)
        #expect(staticMemberCount(type(of: Pair(tag: "r").onAppear {})) == 2)
        let rows = ForEach(0..<2, id: \.self) { index in
            Pair(tag: "f\(index)").padding(.leading, 1)
            Text("t")
        }
        #expect(rows.rowShape(sectionWholeness: .apart) == .fixed(3))
        #expect(layoutCount { rows } == 6)
    }
}
