//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewClippedBoxTests.swift
//
//  A split view's divider beside a box cut off on the divider's side — wider
//  or taller than its pane, or cut by a frame or a scroll view — is a rule of
//  its own: the box's edge there is not drawn, so the divider has none to be.
//  A box cut off on another side still gives the divider its edge.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUITesting
@testable import TUITestSupport

/// A pane that fills its place with its name at the top leading corner.
@MainActor
private func plain(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

/// A box 32 columns wide and 5 rows tall, at its own size whatever its place.
@MainActor
private func wide() -> some View {
    Text("abc").frame(width: 30, height: 3, alignment: .topLeading).border(style: .rounded).fixedSize()
}

/// A box 14 columns wide and 14 rows tall, at its own size whatever its place.
@MainActor
private func tall() -> some View {
    Text("abc").frame(width: 12, height: 12, alignment: .topLeading).border(style: .rounded).fixedSize()
}

@MainActor
@Suite("Split view beside a box cut off on the divider's side", .rendersEnglishUI)
struct SplitViewClippedBoxTests {
    /// The split drawn twice, the first frame learning what the panes draw,
    /// as rows of characters.
    private func drawn(width: Int, height: Int, _ split: @escaping () -> some View) -> [[Character]] {
        let harness = InputChainHarness(width: width, height: height)
        harness.frame(split())
        return harness.frame(split()).lines.map { Array($0.stripped) }
    }

    /// Column `column` of `drawn`, top to bottom.
    private func column(_ column: Int, of drawn: [[Character]]) -> String {
        String(drawn.map { column < $0.count ? $0[column] : " " })
    }

    private func picture(_ drawn: [[Character]]) -> String { "\n" + drawn.map { String($0) }.joined(separator: "\n") }

    @Test("A box wider than the pane before an HSplitView's divider leaves the divider a rule of its own")
    func wideBoxBeforeHorizontalDivider() {
        let drawn = drawn(width: 20, height: 5) { HSplitView { wide(); plain("b") } }
        // The box cut off at the pane's right edge, column 8; the rule, with
        // its grip, in column 9 of its own.
        #expect(column(9, of: drawn) == "│◦◦◦│", "\(picture(drawn))")
        #expect(String(drawn[0]) == "╭────────│b         ", "\(picture(drawn))")
        #expect(String(drawn[4]) == "╰────────│          ", "\(picture(drawn))")
    }

    @Test("A frame narrower than the box in the pane before an HSplitView's divider, clipped or not, leaves a rule")
    func frameCutsBoxBeforeHorizontalDivider() {
        let framed = drawn(width: 20, height: 5) {
            HSplitView { wide().frame(width: 6, alignment: .leading); plain("b") }
        }
        let clipped = drawn(width: 20, height: 5) {
            HSplitView { wide().frame(width: 6, alignment: .leading).clipped(); plain("b") }
        }
        for drawn in [framed, clipped] {
            // The pane is the frame's 6 columns; the rule follows it.
            #expect(column(6, of: drawn) == "│◦◦◦│", "\(picture(drawn))")
            #expect(String(drawn[0].prefix(8)) == "╭─────│b", "\(picture(drawn))")
        }
    }

    @Test("A frame that cuts off the left of the box in the pane after an HSplitView's divider leaves a rule")
    func frameCutsBoxAfterHorizontalDivider() {
        let drawn = drawn(width: 20, height: 5) {
            HSplitView { plain("a"); wide().frame(width: 10, alignment: .trailing) }
        }
        // The frame shows the box's right end: its top and bottom lines reach
        // the pane's left edge, column 10, with no left edge of the box there.
        #expect(column(9, of: drawn) == "│◦◦◦│", "\(picture(drawn))")
        #expect(String(drawn[0]) == "a        │─────────╮", "\(picture(drawn))")
        #expect(String(drawn[1]) == "         ◦         │", "\(picture(drawn))")
    }

    @Test("A negative padding that cuts off the left of the box after an HSplitView's divider leaves a rule")
    func negativePaddingCutsBoxAfterHorizontalDivider() {
        let drawn = drawn(width: 20, height: 5) { HSplitView { plain("a"); wide().padding(.leading, -4) } }
        #expect(column(9, of: drawn) == "│◦◦◦│", "\(picture(drawn))")
        #expect(String(drawn[0]) == "a        │──────────", "\(picture(drawn))")
    }

    @Test("A box taller than the pane above a VSplitView's divider leaves the divider a rule of its own")
    func tallBoxAboveVerticalDivider() {
        let drawn = drawn(width: 20, height: 10) {
            VSplitView {
                tall().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                plain("b")
            }
        }
        #expect(String(drawn[3]) == "│            │      ", "\(picture(drawn))")
        #expect(String(drawn[4]) == "─────────◦◦◦────────", "\(picture(drawn))")
        #expect(drawn[5].first == "b", "\(picture(drawn))")
    }

    @Test("A frame that cuts off the top of the box below a VSplitView's divider leaves a rule")
    func frameCutsBoxBelowVerticalDivider() {
        let drawn = drawn(width: 20, height: 10) {
            VSplitView { plain("a"); tall().frame(height: 5, alignment: .bottom) }
        }
        #expect(String(drawn[4]) == "─────────◦◦◦────────", "\(picture(drawn))")
        #expect(String(drawn[5]) == "│            │      ", "\(picture(drawn))")
        #expect(String(drawn[9]) == "╰────────────╯      ", "\(picture(drawn))")
    }

    @Test("A box a scroll view cuts off beside a divider leaves the divider a rule of its own")
    func scrollViewCutsBox() {
        let across = drawn(width: 20, height: 5) { HSplitView { ScrollView(.horizontal) { wide() }; plain("b") } }
        #expect(column(9, of: across) == "│◦◦◦│", "\(picture(across))")
        #expect(across[0][10] == "b", "\(picture(across))")
        let down = drawn(width: 20, height: 10) { VSplitView { ScrollView { tall() }; plain("b") } }
        #expect(String(down[4]) == "─────────◦◦◦────────", "\(picture(down))")
        #expect(down[5].first == "b", "\(picture(down))")
    }

    @Test("A box cut off on another side still gives the divider its edge along the divider's side")
    func boxCutOffElsewhereKeepsItsEdge() {
        // Taller than its pane: the bottom is cut off, the right edge is
        // drawn down the whole pane, and is the divider, with its grip.
        let cutBelow = drawn(width: 20, height: 5) {
            HSplitView {
                Text("abc").frame(height: 12, alignment: .topLeading).frame(maxWidth: .infinity, alignment: .leading)
                    .border(style: .rounded).fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: .infinity, alignment: .top)
                plain("b")
            }
        }
        #expect(column(9, of: cutBelow) == "╮║║║│", "\(picture(cutBelow))")
        #expect(cutBelow[0][10] == "b", "\(picture(cutBelow))")
        // Wider than its pane: the right end is cut off at the split's own
        // edge, and the top edge is the divider, with its grip.
        let cutRight = drawn(width: 20, height: 10) {
            VSplitView {
                plain("a")
                wide().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        #expect(String(cutRight[5]) == "╭─────═══════───────", "\(picture(cutRight))")
        #expect(!cutRight.contains { String($0) == "─────────◦◦◦────────" }, "no rule of its own")
    }
}
