//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneCollapseTests.swift
//
//  `splitViewPaneCollapsed(_:)`: a pane of an `HSplitView` or a `VSplitView`
//  collapsed by its divider, from the pointer and from the keyboard, and
//  brought back at the size it had.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUITesting
@testable import TUITestSupport
import TUIView

/// Whether each pane is collapsed, by reference so a frame's binding reaches it,
/// and every value written.
@MainActor
private final class Flags {
    var values: [String: Bool] = [:]
    var writes: [String] = []

    func binding(_ name: String) -> Binding<Bool> {
        Binding(
            get: { self.values[name] ?? false },
            set: {
                self.values[name] = $0
                self.writes.append("\(name)=\($0)")
            })
    }

    func isCollapsed(_ name: String) -> Bool { values[name] ?? false }
}

/// A pane that fills, its name at its top leading corner.
@MainActor
private func pane(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

/// A button that counts its presses, to see a pane's state kept.
private struct Counter: View {
    @State private var count = 0
    var body: some View { Button("count \(count)") { count += 1 } }
}

/// A list pane that starts 20 cells wide and is never under 10, and a detail
/// pane that is never under 8, both able to collapse: 60 cells, the divider at 20.
@MainActor
private func split(_ flags: Flags) -> some View {
    HSplitView {
        Text("list").frame(minWidth: 10, idealWidth: 20, maxWidth: .infinity, alignment: .topLeading)
            .splitViewPaneCollapsed(flags.binding("list"))
        Text("detail").frame(minWidth: 8, maxWidth: .infinity, alignment: .topLeading)
            .splitViewPaneCollapsed(flags.binding("detail"))
    }
}

@MainActor
@Suite("Split pane collapse", .rendersEnglishUI)
struct SplitPaneCollapseTests {
    private func lines(_ buffer: FrameBuffer) -> [String] { buffer.lines.map(\.stripped) }

    /// The column of the first `text` in `buffer`.
    private func column(of text: String, in buffer: FrameBuffer) -> Int? {
        for line in lines(buffer) {
            if let range = line.range(of: text) { return line.distance(from: line.startIndex, to: range.lowerBound) }
        }
        return nil
    }

    /// The row of the first `text` in `buffer`.
    private func row(of text: String, in buffer: FrameBuffer) -> Int? {
        lines(buffer).firstIndex { $0.contains(text) }
    }

    /// Presses at the first of `path`, drags through the rest, a frame of
    /// `build` after each, and lets go at the last.
    private func drag(
        _ harness: InputChainHarness, _ path: [(x: Int, y: Int)], release: Bool = true, _ build: () -> some View
    ) {
        for (index, point) in path.enumerated() {
            harness.mouse(
                MouseEvent(button: .left, phase: index == 0 ? .pressed : .dragged, x: point.x, y: point.y))
            harness.frame(build())
        }
        if release, let last = path.last {
            harness.mouse(MouseEvent(button: .left, phase: .released, x: last.x, y: last.y))
            harness.frame(build())
        }
    }

    // MARK: Pointer

    @Test("A drag past the minimum holds there, collapses the pane past half of it, and back opens it")
    func dragCollapsesAndOpens() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = { split(flags) }
        harness.frame(view())
        #expect(column(of: "detail", in: harness.frame(view())) == 21)
        drag(harness, [(20, 1), (7, 1)], release: false, view)
        #expect(column(of: "detail", in: harness.frame(view())) == 11, "held at the list's minimum")
        #expect(!flags.isCollapsed("list"))
        // Five cells are half of ten; four are less.
        drag(harness, [(5, 1)].map { ($0.0, $0.1) }, release: false) { view() }
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 5, y: 1))
        harness.frame(view())
        #expect(!flags.isCollapsed("list"), "half of the minimum is left")
        drag(harness, [(10, 1), (5, 1), (4, 1)], release: false, view)
        #expect(flags.isCollapsed("list"))
        var drawn = harness.frame(view())
        #expect(column(of: "detail", in: drawn) == 1 && column(of: "list", in: drawn) == nil)
        #expect(lines(drawn)[2].hasPrefix("▶"), "\(lines(drawn))")
        // Back in the same drag, and on.
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 5, y: 1))
        #expect(!flags.isCollapsed("list"))
        drawn = harness.frame(view())
        #expect(column(of: "detail", in: drawn) == 11 && column(of: "list", in: drawn) == 0)
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 30, y: 1))
        #expect(column(of: "detail", in: harness.frame(view())) == 31)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 30, y: 1))
        #expect(flags.writes == ["list=true", "list=false"])
    }

    @Test("A click on the collapsed edge's arrow opens the pane at the size it had before the drag")
    func arrowClickOpens() {
        for (name, edge, arrow) in [("list", 0, "▶"), ("detail", 59, "◀")] {
            let harness = InputChainHarness(width: 60, height: 5)
            let flags = Flags()
            let view = { split(flags) }
            harness.frame(view())
            harness.frame(view())
            // A cell at a time, as a hand moves.
            let path = Array(stride(from: 20, through: edge, by: edge < 20 ? -1 : 1)).map { (x: $0, y: 1) }
            drag(harness, path, view)
            #expect(flags.isCollapsed(name))
            let drawn = lines(harness.frame(view()))
            #expect(drawn[2].dropFirst(edge).hasPrefix(arrow), "\(drawn)")
            drag(harness, [(edge, 2)], view)
            #expect(!flags.isCollapsed(name))
            #expect(column(of: "detail", in: harness.frame(view())) == 21, "the size before the drag")
        }
    }

    @Test("A later drag on the collapsed edge opens the pane where it is dragged to")
    func dragOpens() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = { split(flags) }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(20, 1), (0, 1)], view)
        drag(harness, [(0, 1), (4, 1)], view)
        #expect(flags.isCollapsed("list"), "less than half its minimum")
        drag(harness, [(0, 1), (15, 1)], view)
        #expect(!flags.isCollapsed("list"))
        #expect(column(of: "detail", in: harness.frame(view())) == 16)
    }

    @Test("One drag from one end to the other opens one pane and collapses the other")
    func dragAcross() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = { split(flags) }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(20, 1), (0, 1), (59, 1)], view)
        #expect(flags.writes == ["list=true", "list=false", "detail=true"])
        let drawn = harness.frame(view())
        #expect(column(of: "list", in: drawn) == 0 && column(of: "detail", in: drawn) == nil)
    }

    @Test("Without the modifier, a pane stops at its minimum however far the divider is dragged")
    func offByDefault() {
        let harness = InputChainHarness(width: 60, height: 5)
        let view = { HSplitView { pane("list").frame(minWidth: 10); pane("detail") } }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(29, 1), (0, 1)], view)
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        harness.play([KeyEvent(key: .home), KeyEvent(key: .home), KeyEvent(key: .left)]) { view() }
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        #expect(!lines(harness.frame(view())).contains { $0.contains("▶") || $0.contains("◀") })
    }

    @Test("A binding that won't take the collapse holds the divider at the minimum")
    func refusedBinding() {
        let harness = InputChainHarness(width: 60, height: 5)
        let view = {
            HSplitView {
                pane("list").frame(minWidth: 10).splitViewPaneCollapsed(.constant(false))
                pane("detail")
            }
        }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(29, 1), (0, 1)], view)
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        harness.play([KeyEvent(key: .left)]) { view() }
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
    }

    @Test("Boxes either side: the collapsed pane's divider is the other box's edge, with the arrow in it")
    func boxedPanes() {
        let harness = InputChainHarness(width: 40, height: 6)
        let flags = Flags()
        let view = {
            HSplitView {
                pane("list").border().splitViewPaneCollapsed(flags.binding("list"))
                pane("detail").border()
            }
        }
        harness.frame(view())
        let start = lines(harness.frame(view()))
        let divider = start[0].firstIndex(of: "┬").map { start[0].distance(from: start[0].startIndex, to: $0) }
        #expect(divider == 20 || divider == 19, "\(start)")
        drag(harness, [(divider ?? 0, 1), (0, 1)], view)
        #expect(flags.isCollapsed("list"), "a box's last cell is its edge")
        let drawn = lines(harness.frame(view()))
        #expect(column(of: "detail", in: harness.frame(view())) == 1, "\(drawn)")
        #expect(drawn[3].hasPrefix("▶"), "\(drawn)")
        drag(harness, [(0, 3)], view)
        #expect(lines(harness.frame(view())) == start, "as it was, to the cell")
    }

    // MARK: Keyboard

    @Test("Home at the minimum collapses the pane, and Return on the edge brings back the size it had")
    func homeAndReturn() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = { split(flags) }
        harness.play([KeyEvent(key: .home)]) { view() }
        #expect(!flags.isCollapsed("list"), "the first press only takes it to the minimum")
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        harness.play([KeyEvent(key: .home)]) { view() }
        #expect(flags.isCollapsed("list"))
        #expect(column(of: "detail", in: harness.frame(view())) == 1)
        harness.play([KeyEvent(key: .home), KeyEvent(key: .left)]) { view() }
        #expect(flags.isCollapsed("list"), "there is no further to go")
        harness.play([KeyEvent(key: .enter)]) { view() }
        #expect(!flags.isCollapsed("list"))
        #expect(column(of: "detail", in: harness.frame(view())) == 21, "where it was before the first Home")
        harness.play([KeyEvent(key: .end), KeyEvent(key: .end)]) { view() }
        #expect(flags.isCollapsed("detail"))
        harness.play([KeyEvent(key: .space)]) { view() }
        #expect(column(of: "detail", in: harness.frame(view())) == 21)
    }

    @Test("Walked down a cell at a time and collapsed, a pane with no minimum comes back whole, not a sliver")
    func arrowsLeaveNoSliver() {
        let harness = InputChainHarness(width: 21, height: 3)
        let flags = Flags()
        let view = { HSplitView { pane("a").splitViewPaneCollapsed(flags.binding("a")); pane("b") } }
        harness.play(Array(repeating: KeyEvent(key: .left), count: 9)) { view() }
        #expect(column(of: "b", in: harness.frame(view())) == 2)
        #expect(!flags.isCollapsed("a"))
        harness.play([KeyEvent(key: .left)]) { view() }
        #expect(flags.isCollapsed("a"))
        harness.play([KeyEvent(key: .enter)]) { view() }
        #expect(column(of: "b", in: harness.frame(view())) == 11)
        // The opposite arrow opens it too, a cell at a time.
        harness.play([KeyEvent(key: .home), KeyEvent(key: .home), KeyEvent(key: .right)]) { view() }
        #expect(!flags.isCollapsed("a"))
        #expect(column(of: "b", in: harness.frame(view())) == 2)
    }

    @Test("A pane dragged down to its last cell and then collapsed comes back at a size that shows it")
    func lastCellIsNotKept() {
        let harness = InputChainHarness(width: 21, height: 3)
        let flags = Flags()
        let view = { HSplitView { pane("a").splitViewPaneCollapsed(flags.binding("a")); pane("b") } }
        harness.frame(view())
        harness.frame(view())
        drag(harness, [(10, 1), (1, 1)], view)
        #expect(!flags.isCollapsed("a"))
        drag(harness, [(1, 1), (0, 1)], view)
        #expect(flags.isCollapsed("a"))
        flags.values["a"] = false
        #expect(column(of: "b", in: harness.frame(view())) == 11, "an even share")
    }

    @Test("A held key's repeats take a pane to its minimum and leave it there")
    func repeatsDoNotCollapse() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = { split(flags) }
        let held = KeyEvent(key: .left, shift: true, phase: .repeat)
        harness.play([KeyEvent(key: .left, shift: true)] + Array(repeating: held, count: 6)) { view() }
        #expect(!flags.isCollapsed("list"))
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        harness.play([KeyEvent(key: .left)]) { view() }
        #expect(flags.isCollapsed("list"))
    }

    @Test("The arrow opposite opens a pane at its minimum, whatever half of that is")
    func oppositeArrowOpens() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        flags.values["list"] = true
        let view = { split(flags) }
        harness.play([KeyEvent(key: .right)]) { view() }
        #expect(!flags.isCollapsed("list"))
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
    }

    // MARK: The app's own writes

    @Test("The app collapses a pane and brings it back at its size, its state kept and its focus let go")
    func appCollapses() {
        let harness = InputChainHarness(width: 40, height: 4)
        let flags = Flags()
        let view = {
            HSplitView {
                Counter().frame(minWidth: 9, idealWidth: 15, maxWidth: .infinity, alignment: .topLeading)
                    .splitViewPaneCollapsed(flags.binding("list"))
                pane("detail")
            }
        }
        harness.play([KeyEvent(key: .enter), KeyEvent(key: .tab), KeyEvent(key: .right)]) { view() }
        #expect(column(of: "count 1", in: harness.frame(view())) != nil)
        #expect(column(of: "detail", in: harness.frame(view())) == 17)
        flags.values["list"] = true
        harness.frame(view())
        #expect(column(of: "count", in: harness.frame(view())) == nil)
        #expect(column(of: "detail", in: harness.frame(view())) == 1)
        // The divider is the only stop left: Tab comes back to it, and Return
        // presses no button in the collapsed pane.
        harness.play([KeyEvent(key: .tab), KeyEvent(key: .enter)]) { view() }
        #expect(!flags.isCollapsed("list"))
        let drawn = harness.frame(view())
        #expect(column(of: "count 1", in: drawn) != nil, "\(lines(drawn))")
        #expect(column(of: "detail", in: drawn) == 17)
    }

    @Test("Collapsed from the start, a pane opens to where it would have started")
    func startsCollapsed() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        flags.values["list"] = true
        let view = { split(flags) }
        #expect(column(of: "detail", in: harness.frame(view())) == 1)
        #expect(column(of: "detail", in: harness.frame(view())) == 1)
        flags.values["list"] = false
        #expect(column(of: "detail", in: harness.frame(view())) == 21)
    }

    @Test("With every pane collapsed, a split shows them all; with one pane, it shows it")
    func neverHidesEverything() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        flags.values = ["list": true, "detail": true]
        harness.frame(split(flags))
        let drawn = harness.frame(split(flags))
        #expect(column(of: "list", in: drawn) == 0 && column(of: "detail", in: drawn) == 21)
        let single = { HSplitView { pane("list").splitViewPaneCollapsed(flags.binding("list")) } }
        #expect(column(of: "list", in: harness.frame(single())) == 0)
    }

    // MARK: More panes

    @Test("A middle pane collapses between two dividers, either of which opens it")
    func middlePane() {
        let harness = InputChainHarness(width: 62, height: 5)
        let flags = Flags()
        let view = {
            HSplitView { pane("one"); pane("two").splitViewPaneCollapsed(flags.binding("two")); pane("three") }
        }
        harness.frame(view())
        #expect(column(of: "three", in: harness.frame(view())) == 42)
        drag(harness, [(41, 1), (21, 1)], view)
        #expect(flags.isCollapsed("two"))
        var drawn = harness.frame(view())
        #expect(lines(drawn)[2].dropFirst(20).hasPrefix("◀▶"), "\(lines(drawn))")
        // The pane that took the room gives it back.
        drag(harness, [(20, 2)], view)
        drawn = harness.frame(view())
        #expect(!flags.isCollapsed("two"))
        #expect(column(of: "two", in: drawn) == 21 && column(of: "three", in: drawn) == 42)
    }

    @Test("Another divider moved while a pane is collapsed stays where it was put as the pane opens")
    func otherDividerWhileCollapsed() {
        let harness = InputChainHarness(width: 62, height: 5)
        let flags = Flags()
        let view = {
            HSplitView { pane("one").splitViewPaneCollapsed(flags.binding("one")); pane("two"); pane("three") }
        }
        harness.frame(view())
        harness.frame(view())
        flags.values["one"] = true
        harness.frame(view())
        #expect(column(of: "three", in: harness.frame(view())) == 42)
        drag(harness, [(41, 1), (45, 1)], view)
        #expect(column(of: "three", in: harness.frame(view())) == 46)
        flags.values["one"] = false
        let drawn = harness.frame(view())
        #expect(column(of: "two", in: drawn) == 21 && column(of: "three", in: drawn) == 46)
    }

    @Test("Two panes collapsed one after the other each come back at their own size")
    func twoCollapsed() {
        let harness = InputChainHarness(width: 62, height: 5)
        let flags = Flags()
        let view = {
            HSplitView {
                pane("one").splitViewPaneCollapsed(flags.binding("one"))
                pane("two").splitViewPaneCollapsed(flags.binding("two"))
                pane("three")
            }
        }
        harness.frame(view())
        let start = lines(harness.frame(view()))
        for order in [["one", "two"], ["two", "one"]] {
            for name in order {
                flags.values[name] = true
                harness.frame(view())
            }
            #expect(column(of: "three", in: harness.frame(view())) == 2)
            for name in order {
                flags.values[name] = false
                harness.frame(view())
            }
            #expect(lines(harness.frame(view())) == start)
        }
    }

    // MARK: Sizes

    @Test("A terminal resized while a pane is collapsed scales the size it comes back at, exactly undone")
    func resizedWhileCollapsed() {
        let app = TestApp(width: 61, height: 5) { Resizing() }
        #expect(app.screen.location(of: "right")?.x == 31)
        app.press(.character("c"))
        #expect(app.screen.location(of: "right")?.x == 1)
        app.resize(width: 121, height: 5)
        #expect(app.screen.location(of: "right")?.x == 1)
        app.press(.character("c"))
        #expect(app.screen.location(of: "right")?.x == 61)
        app.press(.character("c"))
        app.resize(width: 61, height: 5)
        app.press(.character("c"))
        #expect(app.screen.location(of: "right")?.x == 31)
    }

    @Test("Windows of no columns to three draw, collapse and open without a crash", arguments: 0...3)
    func tinyWindows(width: Int) {
        for (first, second) in [(false, false), (true, false), (false, true), (true, true)] {
            let harness = InputChainHarness(width: width, height: 3)
            let flags = Flags()
            flags.values = ["list": first, "detail": second]
            let view = { split(flags) }
            harness.frame(view())
            #expect(harness.frame(view()).width <= max(1, width))
            for key in [Key.home, .home, .enter, .end, .end, .enter, .left, .right] {
                harness.play([KeyEvent(key: key)]) { view() }
            }
            for x in 0..<max(1, width) {
                drag(harness, [(x, 1), (0, 1), (3, 1), (x, 1)], view)
            }
            // Never both: a split shows something.
            let drawn = harness.frame(view())
            #expect(drawn.height == 3)
        }
    }

    // MARK: Vertical

    @Test("A vertical split's panes collapse up and down, by drag and by key, and come back")
    func vertical() {
        let harness = InputChainHarness(width: 12, height: 21)
        let flags = Flags()
        let view = {
            VSplitView {
                pane("top").frame(minHeight: 4).splitViewPaneCollapsed(flags.binding("top"))
                pane("bottom").frame(minHeight: 4).splitViewPaneCollapsed(flags.binding("bottom"))
            }
        }
        harness.frame(view())
        #expect(row(of: "bottom", in: harness.frame(view())) == 11)
        drag(harness, [(2, 10), (2, 2)], view)
        #expect(!flags.isCollapsed("top"))
        #expect(row(of: "bottom", in: harness.frame(view())) == 5)
        drag(harness, [(2, 4), (2, 0)], view)
        #expect(flags.isCollapsed("top"))
        var drawn = lines(harness.frame(view()))
        #expect(drawn[0].contains("▼") && drawn[1].hasPrefix("bottom"), "\(drawn)")
        harness.play([KeyEvent(key: .enter), KeyEvent(key: .end), KeyEvent(key: .down)]) { view() }
        #expect(flags.isCollapsed("bottom") && !flags.isCollapsed("top"))
        drawn = lines(harness.frame(view()))
        #expect(drawn[20].contains("▲"), "\(drawn)")
        harness.play([KeyEvent(key: .up)]) { view() }
        #expect(row(of: "bottom", in: harness.frame(view())) == 17, "its minimum")
    }

    @Test("Asked how tall it is with nothing to stop it, a split leaves a collapsed pane out")
    func naturalHeight() {
        let flags = Flags()
        let view = {
            VStack(spacing: 0) {
                VSplitView {
                    Text("a1\na2\na3").splitViewPaneCollapsed(flags.binding("a"))
                    Text("b1\nb2")
                    Text("c1")
                }
                .fixedSize(horizontal: false, vertical: true)
                Text("after")
            }
        }
        let harness = InputChainHarness(width: 10, height: 20)
        harness.frame(view())
        let open = lines(harness.frame(view()))
        let after = open.firstIndex { $0.contains("after") }
        flags.values["a"] = true
        harness.frame(view())
        let collapsed = lines(harness.frame(view()))
        #expect(collapsed.firstIndex { $0.contains("after") } == after.map { $0 - 3 }, "\(open) \(collapsed)")
        #expect(collapsed.contains { $0.contains("b2") } && collapsed.contains { $0.contains("c1") })
        flags.values["a"] = false
        harness.frame(view())
        #expect(lines(harness.frame(view())) == open)
    }

    @Test("The modifier is found under a frame or a padding outside it, and says the bounds of one inside")
    func foundThroughModifiers() {
        let harness = InputChainHarness(width: 60, height: 5)
        let flags = Flags()
        let view = {
            HSplitView {
                pane("list").splitViewPaneCollapsed(flags.binding("list")).padding(1).frame(minWidth: 10)
                pane("detail")
            }
        }
        harness.play([KeyEvent(key: .home)]) { view() }
        #expect(column(of: "detail", in: harness.frame(view())) == 11)
        harness.play([KeyEvent(key: .home)]) { view() }
        #expect(flags.isCollapsed("list"))
    }

    @Test("SplitPaneMove.standing returns nil for out-of-range divider indices without trapping")
    func standingOutOfRangeReturnsNil() {
        let empty = SplitPaneSizes.Moment(
            layout: 0, sizes: [], collapsed: [:], chosen: nil, bounds: [], panes: [], dividerCells: [])
        #expect(SplitPaneMove.standing(index: 0, base: empty) == nil)
        #expect(SplitPaneMove.standing(index: -1, base: empty) == nil)

        let shrunk = SplitPaneSizes.Moment(
            layout: 0, sizes: [20], collapsed: [:], chosen: nil, bounds: [], panes: [nil], dividerCells: [(0, 0)])
        #expect(SplitPaneMove.standing(index: 0, base: shrunk) == nil)
        #expect(SplitPaneMove.standing(index: -1, base: shrunk) == nil)
    }
}

/// Two even panes, the left collapsed and brought back by C.
private struct Resizing: View {
    @State private var isCollapsed = false

    var body: some View {
        HSplitView {
            pane("left").splitViewPaneCollapsed($isCollapsed)
            pane("right")
        }
        .onKeyPress("c") {
            isCollapsed.toggle()
            return .handled
        }
    }
}
