//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollView+OverlaidIndicators.swift
//
//  A scroll view's indicators drawn over its content while the pointer is
//  over it, under `.scrollIndicatorPlacement(.overContent)`: the vertical bar
//  on the content's last column, the horizontal bar on its last row, the "N
//  more" lines on its first and last — each drawn exactly as it is beside the
//  content, in the cells it covers. The content was laid out at the whole
//  viewport, so nothing moves as they come and go. While the view holds the
//  focus they are beside the content instead, and none of this runs.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension _ScrollViewCore {
    /// `context` as this view reads it for its indicators: under
    /// `.overContent`, beside the content while the view holds the focus
    /// (``RenderContext/placingScrollIndicators(explicitFocusID:focusIDIndex:canHoldFocus:)``).
    /// Asked where ``hidingAutomaticIndicators(_:)`` is, at the top of the
    /// measure and of the render; ``contentContext(_:)`` puts it back.
    func placingIndicators(_ context: RenderContext) -> RenderContext {
        context.placingScrollIndicators(
            explicitFocusID: explicitFocusID, focusIDIndex: StateIndex.focusID, canHoldFocus: isFocusStop)
    }

    /// Draws the indicators over `visibleBuffer`, the viewport's content, if
    /// the pointer is over the view and the content overflows that way — and
    /// then watches the pointer, in front of every region the drawing filed.
    func applyOverlaidScrollChrome(
        to visibleBuffer: inout FrameBuffer, handler: ScrollViewHandler, contentWidth: Int,
        wantsHorizontal: Bool, isFocused: Bool, focusID: String, context: RenderContext
    ) {
        defer {
            observePointerForIndicators(
                on: &visibleBuffer, handler: handler, wantsHorizontal: wantsHorizontal, context: context)
        }
        let environment = context.environment
        let hovered = handler.isPointerOver
        let vertical = environment.overlaidVerticalScrollIndicators(
            overflowing: handler.contentHeight > handler.viewportHeight, hovered: hovered)
        let horizontal =
            wantsHorizontal
            && environment.overlaidHorizontalScrollbar(
                overflowing: handler.horizontal.extent > handler.horizontal.viewportHeight, hovered: hovered)
        guard vertical.bar || vertical.text || horizontal else { return }
        if vertical.text, visibleBuffer.height >= ResolvedScrollIndicators.minimumTextHeight {
            visibleBuffer = applyScrollIndicators(
                to: visibleBuffer, handler: handler, width: contentWidth, palette: environment.palette,
                surface: environment.enclosingSurface,
                cycle: handler.hasContentAbove || handler.hasContentBelow
                    ? ScrollIndicatorLine.cycle(isFocused: isFocused, context: context) : nil,
                flash: nil, locale: environment.locale, always: false, reserving: false, blanksAtZero: true)
            attachIndicatorMouseHandlers(to: &visibleBuffer, contentWidth: contentWidth, handler: handler, context: context)
        }
        var width = contentWidth
        if vertical.bar {
            // The content's last columns give way to the bar, which is drawn
            // after them as it is beside the content.
            width = max(1, contentWidth - environment.scrollbarWidth)
            visibleBuffer = visibleBuffer.clamped(toWidth: width, height: visibleBuffer.height)
            visibleBuffer = appendVerticalScrollbar(
                to: visibleBuffer, contentWidth: width, handler: handler, isFocused: isFocused, context: context)
            attachScrollbarMouseHandler(
                to: &visibleBuffer, contentWidth: width, handler: handler, focusID: focusID, context: context)
        }
        if horizontal, visibleBuffer.height > 1 {
            visibleBuffer = visibleBuffer.clamped(toWidth: visibleBuffer.width, height: visibleBuffer.height - 1)
            visibleBuffer = appendHorizontalScrollbar(
                to: visibleBuffer, contentWidth: width, hasVerticalBar: vertical.bar, handler: handler,
                isFocused: isFocused, context: context)
            attachHorizontalScrollbarMouseHandler(
                to: &visibleBuffer, contentWidth: width, handler: handler, focusID: focusID, context: context)
        }
    }

    /// Watches the pointer for indicators drawn over the content — only while
    /// this view has one to show: its content overflows a way its visibility
    /// shows one for (`observePointerForOverlaidIndicators(of:showsIndicators:context:)`).
    func observePointerForIndicators(
        on buffer: inout FrameBuffer, handler: ScrollViewHandler, wantsHorizontal: Bool, context: RenderContext
    ) {
        let horizontal = handler.horizontal
        buffer.observePointerForOverlaidIndicators(
            of: handler,
            showsIndicators: context.environment.showsScrollIndicatorsForPointer(
                verticalOverflow: handler.contentHeight > handler.viewportHeight,
                horizontalOverflow: wantsHorizontal ? horizontal.extent > horizontal.viewportHeight : nil),
            context: context)
    }
}
