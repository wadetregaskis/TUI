//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogImplicitScrollTests.swift
//
//  Oversized dialogs (modal / alert content taller than the visible area) are
//  implicitly embedded in a height-capped ScrollView so their footer/buttons
//  stay reachable by scrolling, instead of being clipped off the bottom of the
//  screen. A dialog that fits is rendered as-is — no ScrollView, nothing to
//  detect. See `View.renderPresentedDialog`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("dialog implicit scroll")
struct DialogImplicitScrollTests {
    private func context(width: Int, height: Int, tui: TUIContext) -> RenderContext {
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        // Predates the visibility/style split (#555): these assertions are written
        // against the "N more above / below" lines, which are now a style. The
        // shipped default is a scrollbar; cases about THAT ask for it by name.
        environment.scrollIndicatorStyle = .text
        // Beside the content: the dialog's scroller is no focus stop, so under the default
        // (.overContent) its "N more" lines are drawn only for the pointer.
        environment.scrollIndicatorPlacement = .besideContent
        environment.applyRuntimeServices(from: tui)
        return RenderContext(
            availableWidth: width, availableHeight: height,
            environment: environment, tuiContext: tui)
    }

    private func rows(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<count, id: \.self) { Text("row \($0)") }
        }
    }

    @Test("A dialog that fits is rendered as-is (no cap, no scroll chrome)")
    func fittingDialogNotWrapped() {
        let tui = TUIContext()
        let ctx = context(width: 40, height: 20, tui: tui)
        tui.stateStorage.beginRenderPass()
        let buffer = rows(3).renderPresentedDialog(context: ctx, capHeight: 12)
        tui.stateStorage.endRenderPass()

        #expect(buffer.height == 3, "a fitting dialog keeps its natural height, got \(buffer.height)")
        let text = buffer.lines.map { $0.stripped }.joined(separator: "\n")
        #expect(!text.contains("more"), "no 'N more' scroll indicator when it fits: \(text)")
    }

    @Test("An over-tall dialog is capped to the visible area and starts at the top")
    func overflowingDialogCappedAtTop() {
        let tui = TUIContext()
        let ctx = context(width: 40, height: 20, tui: tui)
        tui.stateStorage.beginRenderPass()
        // 30 rows of content, only 10 lines of room.
        let buffer = rows(30).renderPresentedDialog(context: ctx, capHeight: 10)
        tui.stateStorage.endRenderPass()

        #expect(
            buffer.height == 10,
            "an over-tall dialog is capped to the visible area, got \(buffer.height)")
        let lines = buffer.lines.map { $0.stripped }
        // Capped from the TOP, not sliced from the bottom: the first content
        // row is visible (the bug was the footer being cut off the bottom while
        // the top showed — here we prove it starts at row 0 and is scrollable).
        #expect(
            lines.first?.contains("row 0") == true,
            "the capped dialog starts at its first row: \(lines.first ?? "")")
        #expect(
            !lines.contains(where: { $0.contains("row 29") }),
            "the last row is initially off-screen (scrollable into view)")
    }

    @Test("A dialog taller than the old measure ceiling still counts every line")
    func dialogPastTheOldMeasureCeiling() {
        // The sibling of `ScrollContentExtentTests`: the dialog decides its own
        // size against a budget of its own (`scrollableBodySize`) that is still
        // capped, so the question is whether the cap reaches the user. It does
        // not — the dialog's outer size is bounded by the screen either way, and
        // the content itself is measured by the implicit ScrollView, which no
        // longer has a ceiling. Pinned here because the two paths look alike
        // enough that a future "consistency" edit could break this one quietly.
        let tui = TUIContext()
        let ctx = context(width: 40, height: 20, tui: tui)
        tui.stateStorage.beginRenderPass()
        let buffer = rows(6_000).renderPresentedDialog(context: ctx, capHeight: 10)
        tui.stateStorage.endRenderPass()

        let indicator = buffer.lines.map { $0.stripped }.first { $0.contains("more lines below") }
        #expect(
            Int(String((indicator ?? "").filter(\.isNumber))) == 6_000 - 10,
            "the whole dialog body is scrollable, not the first 4,096 lines: \(indicator ?? "none")")
    }
}
