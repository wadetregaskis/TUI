//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowBackgroundSelectionTests.swift
//
//  A `List` row's `.listRowBackground(_:)` colour fills the whole row, its
//  selection mark's column included, under the selection and the focus and
//  over the stripe, as a `Table` row's does (Q18 (a), owner, 2026-12-13).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("List row backgrounds under the selection")
struct ListRowBackgroundSelectionTests {

    private static let tint = Color.rgb(200, 30, 30)
    private static let tintCells = SGRState.Colour.rgb(200, 30, 30)
    private static let focusID = "tinted-list"

    /// Five rows, each one in `tinted` asking for the tint, row `selection`
    /// selected.
    private func list(tinting tinted: Set<Int>, selection: Int?) -> some View {
        List(selection: .constant(selection)) {
            ForEach(0..<5, id: \.self) { index in
                Text(verbatim: "row\(index)").listRowBackground(tinted.contains(index) ? Self.tint : nil)
            }
        }
        .focusID(Self.focusID)
    }

    private func render(_ view: some View) -> FrameBuffer {
        ColorDepth.withCurrent(.truecolor) {
            renderToBuffer(view, context: makeRenderContext(width: 24, height: 9))
        }
    }

    /// `view` rendered with `focused` holding the focus, the list by default,
    /// as `ListRowStyleTests` renders one: two passes, since a view cannot
    /// hold the focus before it has registered.
    private func renderFocused(_ view: some View, focused: String = focusID) -> FrameBuffer {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        _ = ColorDepth.withCurrent(.truecolor) { pass(view, tuiContext: tuiContext, focusManager: focusManager) }
        focusManager.focus(id: focused)
        return ColorDepth.withCurrent(.truecolor) { pass(view, tuiContext: tuiContext, focusManager: focusManager) }
    }

    /// `list` rendered below a button that holds the focus, so the list's
    /// selection is the one a list shows while it does not have the keys.
    private func renderUnfocused(_ list: some View) -> FrameBuffer {
        renderFocused(
            VStack(spacing: 0) {
                Button("Other") {}.focusID("other")
                list
            },
            focused: "other")
    }

    /// One frame of `view`, with `focusManager` in its environment.
    private func pass(_ view: some View, tuiContext: TUIContext, focusManager: FocusManager) -> FrameBuffer {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tuiContext)
        let context = RenderContext(
            availableWidth: 24, availableHeight: 9, environment: environment, tuiContext: tuiContext)
        tuiContext.preferences.beginRenderPass()
        tuiContext.stateStorage.beginRenderPass()
        tuiContext.renderCache.beginRenderPass()
        focusManager.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        focusManager.endRenderPass()
        tuiContext.stateStorage.endRenderPass()
        tuiContext.renderCache.removeInactive()
        return buffer
    }

    /// The line holding `needle`.
    private func line(_ needle: String, in buffer: FrameBuffer) throws -> String {
        try #require(buffer.lines.first { $0.stripped.contains(needle) }, "\(buffer.lines)")
    }

    /// The background of every column of `line` inside the list's border.
    private func grounds(_ line: String) -> [SGRState.Colour?] {
        let cells = paintedCells(line)
        guard let first = cells.firstIndex(where: { $0.glyph == "│" }),
            let last = cells.lastIndex(where: { $0.glyph == "│" }), first < last
        else { return cells.map(\.state.backgroundColour) }
        return cells[(first + 1)..<last].map(\.state.backgroundColour)
    }

    @Test("An unselected tinted row is the tint from its selection mark's column to its far edge")
    func unselectedTintedRowIsFilled() throws {
        let row = try line("row1", in: render(list(tinting: [1], selection: 3)))
        let shown = grounds(row)
        try #require(shown.count >= 20, "\(row.debugDescription)")
        // The first column is the selection mark's, which the fill used to
        // leave bare, drawn inside the row's content.
        #expect(shown.first == Self.tintCells, "\(row.debugDescription)")
        #expect(shown.allSatisfy { $0 == Self.tintCells }, "\(row.debugDescription)")
    }

    @Test("A selected tinted row shows its selection, not the tint, focused or not", arguments: [true, false])
    func selectionWinsOverTheTint(focused: Bool) throws {
        func draw(_ tinted: Set<Int>) -> FrameBuffer {
            let view = list(tinting: tinted, selection: 2)
            return focused ? renderFocused(view) : renderUnfocused(view)
        }
        let tinted = try line("row2", in: draw([2]))
        let plain = try line("row2", in: draw([]))
        #expect(!grounds(tinted).contains(Self.tintCells), "\(tinted.debugDescription)")
        #expect(grounds(plain).contains { $0 != nil }, "the selection is drawn: \(plain.debugDescription)")
        #expect(tinted == plain)
    }

    @Test("The focused cursor row shows the focus, not the tint, selected or not", arguments: [true, false])
    func focusWinsOverTheTint(selected: Bool) throws {
        // The cursor starts on the selected row, else on the first.
        let selection: Int? = selected ? 0 : nil
        let tinted = try line("row0", in: renderFocused(list(tinting: [0], selection: selection)))
        let plain = try line("row0", in: renderFocused(list(tinting: [], selection: selection)))
        #expect(!grounds(tinted).contains(Self.tintCells), "\(tinted.debugDescription)")
        #expect(grounds(plain).contains { $0 != nil }, "the focus is drawn: \(plain.debugDescription)")
        #expect(tinted == plain)
    }

    @Test("A tinted row the focused list's cursor is not on shows the tint")
    func tintAwayFromTheFocus() throws {
        let row = try line("row1", in: renderFocused(list(tinting: [1], selection: 3)))
        #expect(grounds(row).first == Self.tintCells, "\(row.debugDescription)")
    }

    @Test("A selected tinted row shows the tint where the unfocused selection is hidden")
    func hiddenUnfocusedSelectionShowsTheTint() throws {
        let view = list(tinting: [2], selection: 2).unfocusedSelectionVisibility(.hidden)
        let row = try line("row2", in: renderUnfocused(view))
        #expect(grounds(row).first == Self.tintCells, "\(row.debugDescription)")
    }

    @Test("A tinted row is the tint over the stripe")
    func tintOverTheStripe() throws {
        // Row 1 is the first striped row.
        let view = list(tinting: [1], selection: 3).alternatingRowBackgrounds(.enabled)
        let row = try line("row1", in: render(view))
        #expect(grounds(row).allSatisfy { $0 == Self.tintCells }, "\(row.debugDescription)")
    }

    @Test("A tinted row served from the row memo in later frames is still the tint")
    func tintSurvivesTheRowMemo() throws {
        // Rows of `Int`s are kept by value, so from the second frame on a row is
        // served, not drawn: its colour has to reach the list all the same.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        let view = list(tinting: [1], selection: 3)
        var drawn = FrameBuffer()
        for _ in 0..<4 {
            drawn = ColorDepth.withCurrent(.truecolor) { pass(view, tuiContext: tuiContext, focusManager: focusManager) }
        }
        let row = try line("row1", in: drawn)
        #expect(grounds(row).allSatisfy { $0 == Self.tintCells }, "\(row.debugDescription)")
        #expect(!grounds(try line("row2", in: drawn)).contains(Self.tintCells))
    }

    @Test("A translucent tint fills the whole row in one colour, the selection mark's column too")
    func translucentTintFillsTheRow() throws {
        let view = List(selection: .constant(Int?.some(3))) {
            ForEach(0..<5, id: \.self) { index in
                Text(verbatim: "row\(index)").listRowBackground(index == 1 ? Self.tint.opacity(0.5) : nil)
            }
        }
        let row = try line("row1", in: render(view))
        let shown = grounds(row)
        let first = try #require(shown.first, "\(row.debugDescription)")
        #expect(first != nil, "the row is filled: \(row.debugDescription)")
        #expect(shown.allSatisfy { $0 == first }, "\(row.debugDescription)")
    }

    @Test("Rows without a tint draw as they did")
    func untintedRowsAreUnchanged() {
        let tinted = render(list(tinting: [1], selection: 3))
        let plain = render(list(tinting: [], selection: 3))
        #expect(tinted.lines.count == plain.lines.count)
        for (drawn, was) in zip(tinted.lines, plain.lines) where !drawn.stripped.contains("row1") {
            #expect(drawn == was)
        }
    }
}
