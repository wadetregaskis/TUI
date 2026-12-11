//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFlexibleChildWindowTests.swift
//
//  Non-Spacer flexible children inside a windowed `LazyVStack` or `LazyHStack`
//  must receive the remaining axis extent rather than the full container
//  extent, or `renderWindow` sees `currentExtent + buffer.extent > available`
//  and silently drops them (or clips trailing content after measuring full
//  available width).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Lazy stack renderWindow offers remaining extent to flexible children")
struct LazyStackFlexibleChildWindowTests {
    private func renderTruecolor(_ view: some View, width: Int, height: Int) -> FrameBuffer {
        let context = RenderContext(availableWidth: width, availableHeight: height, tuiContext: TUIContext())
        return ColorDepth.withCurrent(.truecolor) {
            renderToBuffer(view, context: context)
        }
    }

    @Test("LazyVStack renders flexible Color.red fill into remaining rows")
    func lazyVStackRendersFlexibleColorFill() {
        let stack = LazyVStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "A")
            Color.red
        }
        let buffer = renderTruecolor(stack, width: 20, height: 6)
        #expect(buffer.lines.count == 6, "height \(buffer.lines.count)")
        guard buffer.lines.count == 6 else { return }
        for row in 2..<6 {
            #expect(buffer.lines[row].contains("\u{1b}["), "row \(row) missing red background: \(buffer.lines)")
        }
    }

    @Test("LazyVStack renders maxHeight infinity child into remaining rows")
    func lazyVStackRendersMaxHeightInfinityChild() {
        let stack = LazyVStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "A")
            Text(verbatim: "B").frame(maxHeight: .infinity)
        }
        let buffer = renderTruecolor(stack, width: 20, height: 6)
        #expect(buffer.lines.contains { $0.stripped.contains("B") }, "child B was dropped:\n\(buffer.lines)")
    }

    @Test("LazyHStack renders flexible Color.red fill into remaining columns")
    func lazyHStackRendersFlexibleColorFill() {
        let stack = LazyHStack(spacing: 1) {
            Text(verbatim: "A")
            Color.red
        }
        let buffer = renderTruecolor(stack, width: 12, height: 3)
        #expect(buffer.width == 12, "width \(buffer.width)")
        #expect(buffer.lines[0].contains("\u{1b}["), "Color.red was dropped: \(buffer.lines)")
    }

    @Test("LazyHStack renders maxWidth infinity trailing child inside remaining width")
    func lazyHStackRendersMaxWidthInfinityTrailingChild() {
        let stack = LazyHStack(spacing: 1) {
            Text(verbatim: "A")
            Text(verbatim: "B").frame(maxWidth: .infinity, alignment: .trailing)
        }
        let buffer = renderTruecolor(stack, width: 12, height: 3)
        #expect(
            buffer.lines.contains { $0.stripped.hasSuffix("B") },
            "trailing child B was dropped or clipped:\n\(buffer.lines)")
    }
}
