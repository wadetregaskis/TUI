//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewBoxMarksThroughModifiersTests.swift
//
//  A split view's divider drawn into the edge of a box a pane draws under
//  modifiers that change how it is hit or shown: `.allowsHitTesting(false)`,
//  `.disabled(true)`, `.hidden()`. Drawing does not depend on hit testing, so
//  a box that takes no clicks is still the divider; a hidden one, which draws
//  nothing, is not. The marks that say so still take no click.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
import TUIForms
@testable import TUIFoundation
@testable import TUIGestures
@testable import TUINavigation
import TUITesting
@testable import TUITestSupport

/// A pane that fills its place with its name at the top leading corner.
@MainActor
private func plain(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

/// A panel filling its place.
@MainActor
private func panel() -> some View {
    Panel("p") { Text("in").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
}

/// A border filling its place.
@MainActor
private func bordered() -> some View {
    Text("b").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).border(style: .rounded)
}

@MainActor
@Suite("Split view box edges under hit-testing and visibility modifiers", .rendersEnglishUI)
struct SplitViewBoxMarksThroughModifiersTests {
    private func rows(_ buffer: FrameBuffer) -> [[Character]] { buffer.lines.map { Array($0.stripped) } }

    /// The split drawn twice: the first frame learns what the panes draw.
    private func drawn(width: Int, height: Int, _ split: @escaping () -> some View) -> [[Character]] {
        let harness = InputChainHarness(width: width, height: height)
        harness.frame(split())
        return rows(harness.frame(split()))
    }

    /// Whether `row` is a horizontal divider's rule of its own: rule glyphs
    /// all the way along.
    private func isRule(_ row: [Character]) -> Bool {
        !row.isEmpty && row.allSatisfy { "─◦═".contains($0) }
    }

    @Test("A panel that takes no clicks is a vertical split's divider: its top edge, with the grip")
    func panelWithoutHitTestingBelowVerticalDivider() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); panel().allowsHitTesting(false) } }
        let top = try #require(drawn.firstIndex { $0.first == "╭" }, "\(drawn.map { String($0) })")
        // Ten rows shared evenly: the panel's top edge is row 5.
        #expect(top == 5 && drawn[top].contains("═"), "\(drawn.map { String($0) })")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test("A border that takes no clicks is a horizontal split's divider: its left edge, with the grip")
    func borderWithoutHitTestingAfterHorizontalDivider() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { plain("a"); bordered().allowsHitTesting(false) } }
        #expect(drawn[0][10] == "╭" && drawn[6][10] == "╰", "\(drawn.map { String($0) })")
        #expect(drawn[3][10] == "║", "the grip in the border's edge")
        #expect(drawn[1][9] == " ", "no rule of its own beside the border")
    }

    @Test("A panel hit only inside a capsule is a vertical split's divider: its top edge, corners and all")
    func panelWithContentShapeBelowVerticalDivider() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); panel().contentShape(Capsule()) } }
        let top = try #require(drawn.firstIndex { $0.first == "╭" }, "\(drawn.map { String($0) })")
        #expect(top == 5 && drawn[top].contains("═"), "\(drawn.map { String($0) })")
        #expect(drawn[top].last == "╮", "the corner the capsule leaves out is still the box's")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test("A disabled panel is a horizontal split's divider: its right edge, with the grip")
    func disabledPanelBeforeHorizontalDivider() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { panel().disabled(true); plain("b") } }
        #expect(drawn[0][9] == "╮" && drawn[6][9] == "╯", "\(drawn.map { String($0) })")
        #expect(drawn[3][9] == "║", "the grip in the panel's edge")
        #expect(drawn[0][10] == "b")
    }

    @Test("A hidden panel draws no edge, so a vertical split's divider is a rule of its own")
    func hiddenPanelKeepsVerticalRule() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); panel().hidden() } }
        #expect(drawn.contains(where: isRule), "a rule of its own: \(drawn.map { String($0) })")
        #expect(!drawn.contains { $0.contains("╭") }, "\(drawn.map { String($0) })")
    }

    @Test("A box that takes no clicks keeps its divider's mark, and the mark takes no click")
    func markWithoutHitTestingTakesNoClick() {
        let harness = InputChainHarness(width: 20, height: 7)
        let buffer = harness.frame(panel().allowsHitTesting(false))
        let marked = buffer.hitTestRegions.contains { $0.handlerID == .boxColumnMark }
        let clickable = buffer.hitTestRegions.filter(\.takesClicks)
        #expect(marked)
        #expect(clickable.isEmpty)
        #expect(buffer.hitTargets.isEmpty)
    }
}
