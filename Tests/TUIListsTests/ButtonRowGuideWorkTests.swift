//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonRowGuideWorkTests.swift
//
//  What a container pays, a frame, to ask rows that hold a button for guides
//  they cannot hold: nothing. A button reports its text baselines and no
//  other guide, so a row whose only view that may hold a guide is a button is
//  answered from its type when a `List` asks for `.listRowSeparatorLeading`
//  and `.listRowSeparatorTrailing`, and the row memo keeps its saving: a row
//  it serves is not built. Nor is one a `Layout` reads the dimensions of,
//  which only a guide wrapper at the row's top could add to. Counted in rows
//  built by the `ForEach` content closure, deterministically.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("Rows holding a button are not built to be asked for guides they cannot hold", .rendersEnglishUI)
struct ButtonRowGuideWorkTests {

    /// Counts across frames. A class, not `@State`, so counting does not
    /// invalidate the rows being counted.
    final class Counter {
        var builds = 0
    }

    /// An item, `Equatable` so the row memo serves its row.
    struct Item: Identifiable, Equatable {
        let id: Int
    }

    /// The row, counted as it is built: a name, and a button beside it.
    static func row(_ item: Item, counter: Counter) -> some View {
        counter.builds += 1
        return HStack {
            Text("item \(item.id)")
            Button("Open") {}
        }
    }

    /// Frames through one state store and one render cache, each bracketed in
    /// the pass lifecycle the run loop brackets it in, so the row memo serves
    /// a steady frame as it would in the app.
    @MainActor
    final class Frames {
        let tui = TUIContext()
        var env = EnvironmentValues()
        let counter: Counter

        init(counter: Counter) {
            self.counter = counter
            env.focusManager = FocusManager()
            env.applyRuntimeServices(from: tui)
        }

        /// Renders one frame and returns how many rows it built and how many
        /// item rows it drew.
        func frame(_ view: some View) -> (builds: Int, drawn: Int) {
            let before = counter.builds
            tui.stateStorage.beginRenderPass()
            env.focusManager?.beginRenderPass()
            let context = RenderContext(
                availableWidth: 60, availableHeight: 24, environment: env, tuiContext: tui)
            context.renderCache?.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            env.focusManager?.endRenderPass()
            tui.stateStorage.endRenderPass()
            context.renderCache?.removeInactive()
            let drawn = buffer.lines.filter { $0.stripped.contains("item ") }.count
            return (counter.builds - before, drawn)
        }

        /// The third frame: the first two fill the caches and settle focus.
        func steadyFrame(_ view: some View) -> (builds: Int, drawn: Int) {
            _ = frame(view)
            _ = frame(view)
            return frame(view)
        }
    }

    /// Each visible row was built three times a frame after the memo had
    /// served it: once to read its separator guides off it, and once for each
    /// of the two guides, asked of the memo.
    @Test(
        "A steady frame builds no row holding a button, in a list of the loop alone or of rows beside it",
        arguments: [false, true])
    func steadyFrameBuildsNoRow(mixed: Bool) {
        let counter = Counter()
        let items = (0..<100).map(Item.init)
        let frames = Frames(counter: counter)
        let cost =
            mixed
            ? frames.steadyFrame(
                List {
                    Text("All items")
                    ForEach(items) { Self.row($0, counter: counter) }
                })
            : frames.steadyFrame(
                List {
                    ForEach(items) { Self.row($0, counter: counter) }
                })
        #expect(cost.drawn > 0, "the list drew its rows")
        #expect(cost.builds == 0, "built \(cost.builds) rows for \(cost.drawn) drawn")
    }

    /// A column that reads each subview's dimensions, as a layout lining its
    /// subviews up by a guide does.
    struct DimensionsColumn: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
            let width = proposal.width ?? 40
            let heights = subviews.map { $0.dimensions(in: ProposedViewSize(width: width, height: nil)).height }
            return ViewSize(width: width, height: heights.reduce(0, +))
        }

        func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var y = bounds.y
            for subview in subviews {
                let height = subview.dimensions(in: ProposedViewSize(width: bounds.width, height: nil)).height
                subview.place(
                    at: CellPoint(x: bounds.x, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
                y += height
            }
        }
    }

    /// The memo's look-through for a layout's `dimensions(in:)` was gated on
    /// the row's witness alone, so every row holding a button was built on
    /// each of the layout's passes, to find no guide wrapper at its top.
    @Test("A layout reading its subviews' dimensions builds no memoised row holding a button")
    func layoutDimensionsBuildNoRow() {
        let counter = Counter()
        let items = (0..<10).map(Item.init)
        let frames = Frames(counter: counter)
        let cost = frames.steadyFrame(
            DimensionsColumn {
                ForEach(items) { Self.row($0, counter: counter) }
            })
        #expect(cost.drawn == items.count, "the layout drew its rows")
        // One row is built a frame whatever its guides: the focused button's,
        // which focus draws afresh (with every button disabled, none is).
        #expect(cost.builds <= 1, "built \(cost.builds) rows for \(cost.drawn) drawn")
    }
}
