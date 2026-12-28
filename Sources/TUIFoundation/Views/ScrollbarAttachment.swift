//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollbarAttachment.swift
//
//  How a drawn scroll bar is made to answer the pointer: one way for every
//  bar, a scroll view's two, a list's, a table's two, a text editor's and a
//  drop-down menu's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// Where a scroll bar was drawn in its view's buffer, and what is hit-tested
/// before it: what ``ScrollbarRenderer/attach(_:to:scrolling:focusing:repeatToken:reportingChangesTo:context:)``
/// makes a hit region of.
package struct ScrollbarPlacement {
    /// Whether the regions already in the buffer are asked before the bar's,
    /// or after it.
    package enum HitOrder {
        /// Behind every region there is. For a view whose own region goes in
        /// behind the bar's afterwards, so the bar is asked before the view.
        case behind
        /// In front of every region there is.
        case inFront
    }

    /// The way the bar scrolls: a vertical bar is one that scrolls down.
    package let axis: Axis
    /// The column the bar starts at.
    package let x: Int
    /// The row the bar starts at.
    package let y: Int
    /// The bar's cells along its axis, its arrows among them.
    package let length: Int
    /// The bar's cells across its axis. All of them answer as the bar does.
    package let thickness: Int
    /// Where the bar's region goes among the buffer's.
    package let hitOrder: HitOrder

    package init(_ axis: Axis, x: Int, y: Int, length: Int, thickness: Int = 1, hitOrder: HitOrder) {
        self.axis = axis
        self.x = x
        self.y = y
        self.length = length
        self.thickness = thickness
        self.hitOrder = hitOrder
    }
}

extension ScrollbarRenderer {
    /// Makes a scroll bar drawn in `buffer` answer the pointer: its arrows
    /// step and repeat while held, its track pages or jumps, its thumb drags,
    /// and the cell under the pointer is noted (`hoveredBarCell`) for the
    /// bar to be drawn with.
    ///
    /// It asks the terminal for the pointer's motion, without which the bar
    /// would answer the pointer only where something else on the page had
    /// asked. And it reports what the bar's handler moves (``HandlerDrawing``),
    /// a hovered cell included, so a kept picture of the view is not served in
    /// place of a drawing with the bar lit. A bar wired by hand has to
    /// remember both, and a list's and a table's did not.
    ///
    /// Nothing is attached in a measure, or where nothing dispatches the
    /// pointer (a view rendered on its own). Whether the view is disabled is
    /// the caller's to ask.
    ///
    /// - Parameters:
    ///   - place: Where the bar is.
    ///   - buffer: The view's buffer, which the bar is drawn in.
    ///   - state: What the bar scrolls.
    ///   - focusID: The view a press on the bar gives the focus to, or `nil`
    ///     for a bar that gives it to none.
    ///   - repeatToken: The name a held arrow or track asks for frames by: the
    ///     bar's own, for the life of the view.
    ///   - drawn: What a bar can move of the view's picture.
    ///   - context: The view's context.
    @MainActor
    package static func attach(
        _ place: ScrollbarPlacement, to buffer: inout FrameBuffer, scrolling state: ScrollableOffsetState,
        focusing focusID: String?, repeatToken: @autoclosure () -> String,
        reportingChangesTo drawn: @escaping () -> some Equatable, context: RenderContext
    ) {
        let environment = context.environment
        guard !context.isMeasuring, let dispatcher = environment.mouseEventDispatcher else { return }
        dispatcher.requestFeature(.motion, in: context)
        var handler = mouseHandler(
            for: state, length: place.length, vertical: place.axis == .vertical,
            arrows: environment.scrollbarArrows, proportional: environment.scrollbarProportionalThumb,
            behavior: environment.scrollbarClickBehavior)
        if let focusID {
            handler = focusing(handler, focusID: focusID, focusManager: environment.focusManager)
        }
        let region = HitTestRegion(
            offsetX: place.x, offsetY: place.y,
            width: place.axis == .vertical ? place.thickness : place.length,
            height: place.axis == .vertical ? place.length : place.thickness,
            handlerID: dispatcher.register(in: context, reportingChangesTo: drawn, handler))
        // The dispatcher asks the last region first.
        switch place.hitOrder {
        case .behind: buffer.hitTestRegions.insert(region, at: 0)
        case .inFront: buffer.hitTestRegions.append(region)
        }
        // Keep a held arrow or page-track repeating: the press set the repeat, and this wakes the loop and
        // ticks it until the release clears it.
        driveAutoRepeat(state: state, token: repeatToken(), context: context)
    }
}
