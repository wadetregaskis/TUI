//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewBoxInsideViewsTests.swift
//
//  A split view's divider drawn into the edge of a box a pane draws inside
//  views of the app's own: a Panel two views down, a `.border()` under
//  modifiers, a GroupBox. Found from what the pane drew, so a padding between
//  the box and the divider, or a view drawn beside the box along the edge,
//  leaves the divider a rule of its own.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
import TUIForms
@testable import TUIFoundation
import TUILists
@testable import TUINavigation
import TUIPresentation
import TUITesting
@testable import TUITestSupport

/// A pane that fills its place with its name at the top leading corner.
@MainActor
private func plain(_ name: String) -> some View {
    Text(name).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

/// A panel filling its place, two views of the app's own down.
private struct OuterPane: View {
    var body: some View { InnerPane() }
}

private struct InnerPane: View {
    var body: some View {
        Panel("p") { Text("in").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
}

/// A border filling its place, under modifiers, in a view of the app's own.
private struct BorderedPane: View {
    var body: some View {
        Text("b").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .border(style: .rounded)
            .foregroundStyle(.red)
            .opacity(0.8)
            .background(Color.blue)
    }
}

/// A group box with no label, filling its place, in a view of the app's own.
private struct GroupedPane: View {
    var body: some View {
        GroupBox { Text("g").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
}

/// A bordered list, filling its place, in a view of the app's own.
private struct ListedPane: View {
    var body: some View {
        List {
            Text("one")
            Text("two")
        }
        .listStyle(.bordered)
    }
}

/// A card filling its place, in a view of the app's own.
private struct CardPane: View {
    var body: some View {
        Card { Text("c").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
}

/// An alert panel at the top of its place, narrower than it.
private struct AlertPane: View {
    var body: some View {
        AlertPanel(title: "Hi", message: "m") { Button("OK") {} }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// A panel titled `title`, filling its place.
@MainActor
private func titled(_ title: String) -> some View {
    Panel(title) { Text("in").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
}

/// A panel with a padding round it, in a view of the app's own.
private struct PaddedPane: View {
    var body: some View { InnerPane().padding(1) }
}

/// A panel with a line of text above it, in a view of the app's own.
private struct CaptionedPane: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("caption")
            InnerPane()
        }
    }
}

@MainActor
@Suite("Split view box edges inside views of the app's own", .rendersEnglishUI)
struct SplitViewBoxInsideViewsTests {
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

    @Test("A panel two views down is a vertical split's divider: its top edge, with the grip, and no rule above it")
    func panelBelowVerticalDivider() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); OuterPane() } }
        let top = try #require(drawn.firstIndex { $0.first == "╭" }, "\(drawn.map { String($0) })")
        // Ten rows shared evenly: the panel's top edge is row 5.
        #expect(top == 5, "\(drawn.map { String($0) })")
        #expect(drawn[top].contains("═"), "the grip in the panel's edge")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test("A panel two views down is a horizontal split's divider: its right edge, with the grip")
    func panelBeforeHorizontalDivider() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { OuterPane(); plain("b") } }
        // An even split of all 20 columns: the panel 10 wide, its right edge
        // the divider, the plain pane from column 10.
        #expect(drawn[0][9] == "╮" && drawn[6][9] == "╯", "\(drawn.map { String($0) })")
        #expect(drawn[3][9] == "║", "the grip in the panel's edge")
        #expect(drawn[0][10] == "b")
    }

    @Test("A .border() under modifiers in a view of the app's own is a horizontal split's divider")
    func borderUnderModifiers() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { plain("a"); BorderedPane() } }
        // The bordered pane after the divider: its left edge is column 10.
        #expect(drawn[0][10] == "╭" && drawn[6][10] == "╰", "\(drawn.map { String($0) })")
        #expect(drawn[3][10] == "║", "the grip in the border's edge")
        #expect(drawn[1][9] == " ", "no rule of its own beside the border")
    }

    @Test("A group box with no label in a view of the app's own is a vertical split's divider")
    func groupBoxBelowVerticalDivider() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); GroupedPane() } }
        let top = try #require(drawn.firstIndex { $0.first == "╭" || $0.first == "┌" }, "\(drawn.map { String($0) })")
        #expect(top == 5 && drawn[top].contains("═"), "\(drawn.map { String($0) })")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test("A bordered list in a view of the app's own is a horizontal split's divider: its right edge, with the grip")
    func borderedListBeforeHorizontalDivider() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { ListedPane(); plain("b") } }
        // An even split of all 20 columns: the list 10 wide, its right edge
        // the divider, the plain pane from column 10.
        #expect(drawn[0][9] == "╮" && drawn[6][9] == "╯", "\(drawn.map { String($0) })")
        #expect(drawn[3][9] == "║", "the grip in the list's edge")
        #expect(drawn[0][10] == "b")
    }

    @Test("A card in a view of the app's own is a vertical split's divider")
    func cardBelowVerticalDivider() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); CardPane() } }
        let top = try #require(drawn.firstIndex { $0.first == "╭" }, "\(drawn.map { String($0) })")
        #expect(top == 5 && drawn[top].contains("═"), "\(drawn.map { String($0) })")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test("An alert panel narrower than its pane is a vertical split's divider where it reaches it")
    func alertPanelBelowVerticalDivider() throws {
        let drawn = drawn(width: 30, height: 14) { VSplitView { plain("a"); AlertPane() } }
        let top = try #require(drawn.firstIndex { $0.contains("╭") }, "\(drawn.map { String($0) })")
        #expect(top == 7 && drawn[top].contains("═"), "\(drawn.map { String($0) })")
        #expect(!drawn.contains(where: isRule), "no rule of its own: \(drawn.map { String($0) })")
    }

    @Test(
        "A panel's title in the edge that is a vertical split's divider is kept, spaces and wide characters too",
        arguments: ["Title", "中文标题"])
    func titleInTheDividersEdgeIsKept(title: String) throws {
        let drawn = drawn(width: 30, height: 10) {
            VSplitView { plain("a"); titled(title) }
        }
        let top = try #require(drawn.firstIndex { $0.first == "╭" }, "\(drawn.map { String($0) })")
        // The panel draws its title into its top edge between a space each
        // side, as `╭─ Title ───╮`, and the divider leaves those cells as drawn.
        #expect(String(drawn[top]).contains(" \(title) "), "\(drawn.map { String($0) })")
        #expect(drawn[top].contains("═"), "the grip in the panel's edge")
    }

    @Test("A padding round the panel keeps a vertical split's rule, a row of its own above the padding")
    func paddingKeepsVerticalRule() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); PaddedPane() } }
        let rule = try #require(drawn.firstIndex(where: isRule), "\(drawn.map { String($0) })")
        #expect(drawn[rule + 1].allSatisfy { $0 == " " }, "the padding's row below the rule")
        #expect(drawn[rule + 2][1] == "╭" && !drawn[rule + 2].contains("═"), "\(drawn.map { String($0) })")
    }

    @Test("A padding round the panel keeps a horizontal split's rule, a column of its own beside the padding")
    func paddingKeepsHorizontalRule() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { PaddedPane(); plain("b") } }
        let b = try #require(drawn[0].firstIndex(of: "b"), "\(drawn.map { String($0) })")
        #expect(
            (0..<7).allSatisfy { "│◦".contains(drawn[$0][b - 1]) }, "a rule of its own: \(drawn.map { String($0) })")
        #expect(drawn[3][b - 2] == " ", "the padding's column beside the rule")
        #expect(drawn[1][b - 3] == "╮")
    }

    @Test("A line of text above the panel keeps a vertical split's rule")
    func captionKeepsVerticalRule() throws {
        let drawn = drawn(width: 20, height: 10) { VSplitView { plain("a"); CaptionedPane() } }
        let rule = try #require(drawn.firstIndex(where: isRule), "\(drawn.map { String($0) })")
        #expect(String(drawn[rule + 1]).hasPrefix("caption"), "\(drawn.map { String($0) })")
        #expect(drawn[rule + 2][0] == "╭" && !drawn[rule + 2].contains("═"))
    }

    @Test("A line of text above the panel, along the divider's edge, keeps a horizontal split's rule")
    func captionKeepsHorizontalRule() throws {
        let drawn = drawn(width: 20, height: 7) { HSplitView { plain("a"); CaptionedPane() } }
        let caption = try #require(String(drawn[0]).range(of: "caption"), "\(drawn.map { String($0) })")
        let column = String(drawn[0])[..<caption.lowerBound].count
        #expect(
            (0..<7).allSatisfy { "│◦".contains(drawn[$0][column - 1]) },
            "a rule of its own: \(drawn.map { String($0) })")
        #expect(drawn[1][column] == "╭")
    }
}
