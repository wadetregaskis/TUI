//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSeparatorTests.swift
//
//  A list's separators as a rule line between rows (decisions A47, option 2):
//  `listRowSeparator`, `listRowSeparatorTint`, `listSectionSeparator`,
//  `listSectionSeparatorTint` and the two separator guides. None by default
//  (A-D6L-2); drawn where asked; never below the last row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUIListsTestSupport
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("List separators")
struct ListSeparatorTests {

    private func buffer(_ view: some View, height: Int = 14) -> FrameBuffer {
        renderToBuffer(view.listStyle(.plain), context: makeRenderContext(width: 24, height: height))
    }

    /// The list's lines, stripped, with the blank fill below the rows dropped.
    private func lines(_ view: some View) -> [String] {
        let drawn = buffer(view).lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        return Array(drawn.prefix { !$0.isEmpty })
    }

    private static let rule = "rule"

    /// `lines`, each rule line spelled `rule`.
    private func shape(_ view: some View) -> [String] {
        lines(view).map { $0.allSatisfy { $0 == "─" } ? Self.rule : $0 }
    }

    private static let names = ["a", "b", "c"]

    @Test("A list draws no separators by default")
    func noneByDefault() {
        #expect(shape(List { ForEach(Self.names, id: \.self) { Text($0) } }) == ["a", "b", "c"])
    }

    @Test("A row asking for its separator draws a rule under it, and the last row none")
    func rowsDrawRulesBetween() {
        let list = List {
            ForEach(Self.names, id: \.self) { Text($0).listRowSeparator(.visible) }
        }
        #expect(shape(list) == ["a", Self.rule, "b", Self.rule, "c"])
    }

    @Test("Written on the list, it is every row's; a row's own still wins")
    func listWideDefaultAndRowOverride() {
        let list = List {
            ForEach(Self.names, id: \.self) { name in
                Text(name).listRowSeparator(name == "b" ? .hidden : .automatic)
            }
        }
        .listRowSeparator(.visible)
        #expect(shape(list) == ["a", Self.rule, "b", "c"])
    }

    @Test("A row's top edge is the style's to decline")
    func topEdgeDeclined() {
        let list = List {
            ForEach(Self.names, id: \.self) { Text($0).listRowSeparator(.visible, edges: .top) }
        }
        #expect(shape(list) == ["a", "b", "c"])
    }

    @Test("A hand-written row's separator is its own")
    func staticRows() {
        let list = List {
            Text("a").listRowSeparator(.visible)
            Text("b")
            Text("c")
        }
        #expect(shape(list) == ["a", Self.rule, "b", "c"])
    }

    @Test("A tint colours the rule")
    func tint() {
        func ruleLine(_ list: some View) -> String {
            buffer(list).lines.first { $0.stripped.contains("─") } ?? ""
        }
        let plain = ruleLine(
            List { ForEach(Self.names, id: \.self) { Text($0) } }.listRowSeparator(.visible))
        let tinted = ruleLine(
            List { ForEach(Self.names, id: \.self) { Text($0).listRowSeparatorTint(.red) } }
                .listRowSeparator(.visible))
        #expect(!plain.isEmpty && !tinted.isEmpty)
        #expect(plain != tinted, "the tint changed nothing: \(tinted.debugDescription)")
        let red = ANSIRenderer.colorize("x", foreground: asDrawn(.red).opaqueSpelling).components(separatedBy: "x")[0]
        #expect(tinted.contains(red + "─"), "\(tinted.debugDescription) has no \(red.debugDescription)")
    }

    /// A separator is between rows, not part of one: the selected row's fill
    /// stops at its content, and the rule under it is drawn on the list's
    /// ground, as the rule under any other row is.
    @Test("A selected row's fill does not run on over the rule under it")
    func ruleIsNotSelected() {
        let list = List(selection: .constant(Optional("a"))) {
            ForEach(Self.names, id: \.self) { Text($0) }
        }
        .listRowSeparator(.visible)
        let rules = buffer(list).lines.filter { $0.stripped.contains("─") }
        #expect(rules.count == 2, "\(buffer(list).lines.map(\.stripped))")
        #expect(rules.first == rules.last, "the selected row's rule is painted apart: \(rules.map(\.debugDescription))")
    }

    @Test("A section's separators are the lines under its header and under its last row")
    func sections() {
        let list = List {
            Section("A") { ForEach(["a1", "a2"], id: \.self) { Text($0) } }
            Section("B") { ForEach(["b1"], id: \.self) { Text($0) } }
        }
        #expect(shape(list.listSectionSeparator(.visible)) == ["A", Self.rule, "a1", "a2", Self.rule, "B", Self.rule, "b1"])
        let bottomOnly = List {
            Section("A") { ForEach(["a1", "a2"], id: \.self) { Text($0) } }
                .listSectionSeparator(.visible, edges: .bottom)
            Section("B") { ForEach(["b1"], id: \.self) { Text($0) } }
        }
        #expect(shape(bottomOnly) == ["A", "a1", "a2", Self.rule, "B", "b1"])
    }

    @Test("The separator guide moves the rule's leading end")
    func leadingGuide() {
        func column(_ line: String?) -> Int? {
            guard let line, let index = line.firstIndex(of: "─") else { return nil }
            return line.distance(from: line.startIndex, to: index)
        }
        let plain = buffer(
            List { ForEach(Self.names, id: \.self) { Text($0) } }.listRowSeparator(.visible)
        ).lines.map(\.stripped).first { $0.contains("─") }
        let guided = buffer(
            List {
                ForEach(Self.names, id: \.self) { name in
                    HStack(spacing: 1) {
                        Text("•")
                        Text(name).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                }
            }
            .listRowSeparator(.visible)
        ).lines.map(\.stripped).first { $0.contains("─") }
        let from = column(plain)
        let to = column(guided)
        #expect(from != nil && to != nil)
        let gap: Int = (to ?? 0) - (from ?? 0)
        #expect(gap == 2, "plain \(String(describing: plain)), guided \(String(describing: guided))")
    }

    @Test("A separator is a line of the row's height: the window holds fewer rows")
    func separatorsCostHeight() {
        let rows = (0..<10).map { "r\($0)" }
        let drawn = buffer(
            List { ForEach(rows, id: \.self) { Text($0) } }.listRowSeparator(.visible), height: 6
        ).lines.map(\.stripped)
        let shown = drawn.filter { $0.contains("r") && !$0.contains("more") }
        #expect(shown.count <= 3, "\(drawn)")
    }

    @Test("The guide is found through the separator modifiers written around the view that sets it")
    func leadingGuideThroughTheModifiers() {
        func column(_ list: some View) -> Int? {
            guard let line = buffer(list).lines.map(\.stripped).first(where: { $0.contains("─") }),
                let index = line.firstIndex(of: "─")
            else { return nil }
            return line.distance(from: line.startIndex, to: index)
        }
        let plain = column(List { ForEach(Self.names, id: \.self) { Text($0) } }.listRowSeparator(.visible))
        // Apple's documented row: the guide on a view inside the stack, the
        // separator modifier on the stack.
        let visible = column(
            List {
                ForEach(Self.names, id: \.self) { name in
                    HStack(spacing: 1) {
                        Text("•")
                        Text(name).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                    .listRowSeparator(.visible)
                }
            })
        let tinted = column(
            List {
                ForEach(Self.names, id: \.self) { name in
                    HStack(spacing: 1) {
                        Text("•")
                        Text(name).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                    .listRowSeparatorTint(.red)
                }
            }
            .listRowSeparator(.visible))
        #expect(plain != nil)
        #expect(visible.map { $0 - (plain ?? 0) } == 2, "under .listRowSeparator: \(String(describing: visible))")
        #expect(tinted.map { $0 - (plain ?? 0) } == 2, "under .listRowSeparatorTint: \(String(describing: tinted))")
    }

    /// Frames of the real loop over one render cache, so a row its memo kept is
    /// served on the next.
    @MainActor
    private final class Loop {
        let tui = TUIContext()

        func frame(_ view: some View) -> [String] {
            var environment = EnvironmentValues()
            environment.applyRuntimeServices(from: tui)
            environment.installVolatileReadTracker(VolatileReadTracker())
            let context = RenderContext(availableWidth: 24, availableHeight: 14, environment: environment, tuiContext: tui)
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            let buffer = renderToBuffer(view.listStyle(.plain), context: context)
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
            let drawn = buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
            return Array(drawn.prefix { !$0.isEmpty }).map { $0.allSatisfy { $0 == "─" } ? ListSeparatorTests.rule : $0 }
        }

        /// How many memoized subtrees the next frame of `view` served.
        func served(_ view: some View) -> Int {
            let before = tui.renderCache.rowWork.served
            _ = frame(view)
            return tui.renderCache.rowWork.served - before
        }
    }

    @Test("A row's separator modifier that changes nothing leaves the row to the memo")
    func inertModifierKeepsTheMemo() {
        let loop = Loop()
        let list = List { ForEach(Self.names, id: \.self) { Text($0).listRowSeparator(.hidden) } }
        _ = loop.frame(list)
        // A side effect declared for it kept the rows — and every memo around the
        // list — from being kept at all, so nothing was ever served.
        #expect(loop.served(list) > 0, "a .hidden that hides nothing stopped the memo")
    }

    @Test("A kept row still answers to its separator modifier when the list's default changes under it")
    func keptRowFollowsTheDefault() {
        let loop = Loop()
        func list(_ visibility: Visibility) -> some View {
            List { ForEach(Self.names, id: \.self) { Text($0).listRowSeparator(.hidden) } }
                .listRowSeparator(visibility)
        }
        _ = loop.frame(list(.automatic))
        _ = loop.frame(list(.automatic))
        // Now the list draws one under every row — but each row's own `.hidden`
        // still wins, whether or not the frame before kept the row.
        #expect(loop.frame(list(.visible)) == ["a", "b", "c"])
        #expect(loop.frame(list(.visible)) == ["a", "b", "c"])
    }

    @Test("A row's separator that does change something is drawn frame after frame")
    func activeModifierEveryFrame() {
        let loop = Loop()
        let list = List { ForEach(Self.names, id: \.self) { Text($0).listRowSeparator(.visible) } }
        for _ in 0..<3 {
            #expect(loop.frame(list) == ["a", Self.rule, "b", Self.rule, "c"])
        }
    }

    @Test("A dragged row floats without its separator's line")
    func dragFloatsWithoutTheRule() {
        let fixture = ListReorderFixture(feedback: .cursor)
        fixture.env.listSeparatorDefaults.rows.bottom = .visible
        fixture.selection = ["a", "b"]
        let buffer = fixture.render()
        let session = fixture.tui.dragAndDropSession
        fixture.dispatcher.dispatch(
            MouseEvent(button: .left, phase: .pressed, x: 2, y: fixture.rowY(buffer, "b")))
        fixture.render()
        fixture.dispatcher.dispatch(
            MouseEvent(button: .left, phase: .dragged, x: 2, y: fixture.rowY(buffer, "d")))
        fixture.render()
        let floating = (session.active?.preview.lines ?? []).map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        #expect(floating == ["a", "b"], "\(floating)")
        // Grabbed by its second row, which hangs one line — a's own — below the top.
        #expect(session.active?.grabY == 1)
    }

    /// The owner, 2026-10-28: in the border's own ink, a separator under every
    /// row read as heavier than the rows.
    @Test("A separator nothing tints is drawn fainter than the border; a tint is drawn as it is")
    func defaultInkIsFainter() {
        let palette = makeRenderContext(width: 10, height: 1).environment.palette
        let faint = ListRowSeparatorLine.defaultInk(palette: palette).resolve(with: palette).opaqueSpelling
        let border = palette.border.resolve(with: palette).opaqueSpelling
        #expect(faint != border)
        let untinted = ListRowSeparatorLine().drawn(width: 4, palette: palette)
        #expect(untinted.contains(faint.foregroundCodes().joined(separator: ";")), "\(untinted.debugDescription)")
        let tinted = ListRowSeparatorLine(tint: .rgb(200, 10, 10)).drawn(width: 4, palette: palette)
        #expect(tinted.contains("200;10;10"), "\(tinted.debugDescription)")
    }

    @Test("A list's untinted row separator and unfocused selection dot blend over the enclosing surface")
    func separatorAndUnfocusedSelectionDotFollowEnclosingSurface() {
        let surface = Color.rgb(180, 190, 210)
        var context = makeRenderContext(width: 24, height: 6)
        context.environment.surfaceBackground = surface
        let palette = context.environment.palette

        let indicator = RowSelectionIndicator.forRow(
            isFocused: false, isSelected: true, context: context, palette: palette)
        let expectedDot = palette.accent.opacity(ViewConstants.selectionIndicator, over: surface)
        #expect(indicator.color == expectedDot, "unfocused selection dot blended over root page: \(indicator.color)")

        let drawn = renderToBuffer(
            List {
                Text("Alpha").listRowSeparator(.visible)
                Text("Beta")
            }
            .scrollContentBackground(.hidden),
            context: context)
        let expectedRule = palette.border.opacity(ListRowSeparatorLine.defaultInkStrength, over: surface)
            .resolve(with: palette).opaqueSpelling.foregroundCodes().joined(separator: ";")
        let allLines = drawn.lines.joined(separator: "\n")
        #expect(allLines.contains(expectedRule), "untinted separator blended over root page:\n\(allLines.debugDescription)")
    }
}
