//  🖥️ TUI — A Terminal UI framework for Swift
//  ListScrollClipDisabledTests.swift
//
//  `scrollClipDisabled(_:)` on a `List` (decisions B-D2S-4): the rows next to
//  the window draw past the list's frame, as SwiftUI's list draws rows on
//  below its frame with the modifier set (measured on macOS 15), at the list's
//  place in the stacking order.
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
@Suite("scrollClipDisabled on a List")
struct ListScrollClipDisabledTests {
    @MainActor
    private final class Frames {
        let tui = TUIContext()
        let focusManager = FocusManager()
        var last = FrameBuffer()

        /// The frame, its layers composited as the screen root composites them.
        @discardableResult
        func render<V: View>(_ view: V) -> FrameBuffer {
            var environment = EnvironmentValues()
            environment.focusManager = focusManager
            environment.verticalScrollIndicatorVisibility = .hidden
            environment.applyRuntimeServices(from: tui)
            let context = RenderContext(availableWidth: 20, availableHeight: 12, environment: environment, tuiContext: tui)
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            focusManager.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            focusManager.endRenderPass()
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
            last = buffer.compositingOverlays(maxWidth: 20, maxHeight: 12, palette: environment.palette)
            return last
        }

        var lines: [String] { last.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) } }

        var list: ItemListHandler<Int>? { focusManager.currentFocused as? ItemListHandler<Int> }
    }

    /// A plain list four lines tall between two blank lines, so what it draws
    /// past its frame shows.
    private func page(clipDisabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("top")
            Spacer().frame(height: 1)
            List(selection: .constant(Int?.none)) {
                ForEach(0..<20, id: \.self) { Text("row \($0)") }
            }
            .listStyle(.plain)
            .frame(height: 4)
            .scrollClipDisabled(clipDisabled)
            Spacer().frame(height: 1)
            Text("bottom")
        }
    }

    @Test("Clipped, the default: no row is drawn past the frame")
    func clippedByDefault() {
        let frames = Frames()
        frames.render(page(clipDisabled: false))
        #expect(Array(frames.lines.prefix(8)) == ["top", "", "row 0", "row 1", "row 2", "row 3", "", "bottom"] as [String],
            "\(frames.lines)")
    }

    @Test("Unclipped: the next row draws below the frame, and the one before above it once scrolled")
    func rowsRunOn() {
        let frames = Frames()
        let view = page(clipDisabled: true)
        frames.render(view)
        #expect(Array(frames.lines.prefix(8)) == ["top", "", "row 0", "row 1", "row 2", "row 3", "row 4", "bottom"] as [String],
            "\(frames.lines)")
        frames.list?.scrollToOffset(3)
        frames.render(view)
        #expect(Array(frames.lines.prefix(8)) == ["top", "row 2", "row 3", "row 4", "row 5", "row 6", "row 7", "bottom"] as [String],
            "\(frames.lines)")
    }

    /// Two sections in a plain list four lines tall, unclipped, under a line
    /// of room: "a 0" to "a 2", then "b 0" to "b 19".
    private var sectionedPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("top")
            Spacer().frame(height: 1)
            List(selection: .constant(Int?.none)) {
                Section("Alpha") {
                    ForEach(0..<3, id: \.self) { Text("a \($0)") }
                }
                Section("Bravo") {
                    ForEach(100..<120, id: \.self) { Text("b \($0 - 100)") }
                }
            }
            .listStyle(.plain)
            .frame(height: 4)
            .scrollClipDisabled()
            Spacer().frame(height: 1)
            Text("bottom")
        }
    }

    @Test("Unclipped under a pinned header: the row above the frame is the one scrolled off, not the one before the header")
    func rowAboveAPinnedHeader() throws {
        let frames = Frames()
        let view = sectionedPage
        frames.render(view)
        // Rows: Alpha's header, its three, Bravo's header at 4, "b 0" at 5.
        frames.list?.scrollToOffset(15)
        frames.render(view)
        let lines = frames.lines
        try #require(lines.count > 6 && lines[2].contains("Bravo"), "Bravo's header is pinned over the rows: \(lines)")
        #expect(lines[1] == "b 9", "the row scrolled off just above, not Alpha's last: \(lines)")
        #expect(lines[6] == "b 14", "\(lines)")
    }
}
