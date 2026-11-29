//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+EdgeDrag.swift
//
//  A left drag held above or below a TextEditor scrolls it a row at a time,
//  on the scrollbar's auto-repeat lattice, and takes the selection's head, a
//  block's corner or the carried text's drop point to the row the scroll
//  brings to the edge (hunt DND-10). Before, the pointer's row was clamped
//  into the rows on screen and nothing scrolled, so a drag selection could
//  not grow past a screenful.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// A left drag the editor captured, held above or below it.
struct EditorEdgeDrag {
    /// The drag's last report, in the editor's cells: above or below them.
    var event: MouseEvent

    /// The text's width and the editor's height the report was read against.
    let contentWidth: Int
    let height: Int

    /// The press the drag is the gesture of. The repeat goes on only while
    /// the dispatcher holds it (``MouseEventDispatcher/leftPressHeld``): the
    /// release ends it, and so does a newer press, which says this one's
    /// release was lost.
    let press: MouseEventDispatcher.LeftPress

    /// When the next row is due, or `0` until a frame has seen the drag.
    var nextFireNanos: Int64 = 0

    /// The rows a tick scrolls: up above the editor, down below it.
    var step: Int { event.y < 0 ? -1 : 1 }
}

extension EditorPointer {
    /// Notes a left drag's report for the edge repeat: above or below the
    /// editor it starts the repeat, or keeps it on the same lattice with the
    /// latest report; over the rows it ends it. Sideways is not driven.
    func noteEdgeDrag(_ event: MouseEvent, press: MouseEventDispatcher.LeftPress?) {
        guard let press, event.y < 0 || event.y >= height else {
            handler.edgeDrag = nil
            return
        }
        // A report that keeps on past the edge keeps the tick that is due: a
        // pointer moving out there, reporting every few milliseconds, would
        // otherwise put it off for good.
        let due = handler.edgeDrag.flatMap { $0.press == press ? $0.nextFireNanos : nil } ?? 0
        handler.edgeDrag = EditorEdgeDrag(
            event: event, contentWidth: contentWidth, height: height, press: press, nextFireNanos: due)
    }
}

@MainActor extension _TextEditorCore {
    /// Steps a drag held above or below the editor (``EditorEdgeDrag``): one
    /// row a tick of the scrollbar's auto-repeat
    /// (``ScrollbarRenderer/autoRepeatIntervalTicks``, 15 a second), the drag
    /// read again at the edge row the scroll brought on. There is no initial
    /// delay, as there is for a held arrow: a drag past the edge is no click
    /// that might yet end. Called by the render before the window is laid
    /// out, so the frame shows the row.
    func driveEdgeDrag(_ handler: TextEditorHandler, context: RenderContext) {
        guard !context.isMeasuring, var edge = handler.edgeDrag else { return }
        guard let dispatcher = context.environment.mouseEventDispatcher, dispatcher.leftPressHeld == edge.press else {
            handler.edgeDrag = nil
            return
        }
        let ticks = ScrollbarRenderer.autoRepeatIntervalTicks
        let now = context.environment.frameNowNanos
        if edge.nextFireNanos == 0 {
            edge.nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        } else if now >= edge.nextFireNanos {
            // At the end of the text there is nothing to bring on: the repeat
            // stops until the pointer moves again.
            guard handler.scrollByWheel(edge.step, height: edge.height) else {
                handler.edgeDrag = nil
                return
            }
            EditorPointer(
                handler: handler, contentWidth: edge.contentWidth, height: edge.height,
                tabWidth: context.environment.tabWidth
            ).drag(edge.event)
            handler.publishSelection()
            edge.nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        }
        handler.edgeDrag = edge
        context.requestAnimation(token: "texteditor-edgedrag-\(context.identity.path)", frameTicks: ticks)
    }
}
