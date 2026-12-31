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

/// Editor-specific state for a left drag held above or below the editor.
struct EditorEdgeDrag {
    /// The drag's last report, in the editor's cells: above or below them.
    var event: MouseEvent

    /// The text's width and the editor's height the report was read against.
    let contentWidth: Int
    let height: Int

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
        handler.edgeDrag = EdgeDragRepeater.noting(
            handler.edgeDrag,
            payload: EditorEdgeDrag(event: event, contentWidth: contentWidth, height: height),
            press: press)
    }
}

@MainActor extension _TextEditorCore {
    /// Steps a drag held above or below the editor (`EditorEdgeDrag`): one
    /// row a tick of the scrollbar's auto-repeat
    /// (``ScrollbarRenderer/autoRepeatIntervalTicks``, 15 a second), the drag
    /// read again at the edge row the scroll brought on. There is no initial
    /// delay, as there is for a held arrow: a drag past the edge is no click
    /// that might yet end. Called by the render before the window is laid
    /// out, so the frame shows the row.
    func driveEdgeDrag(_ handler: TextEditorHandler, context: RenderContext) {
        guard !context.isMeasuring, var edge = handler.edgeDrag else { return }
        handler.edgeDrag = edge.step(context: context, token: "texteditor-edgedrag-\(context.identity.path)") { payload in
            // At the end of the text there is nothing to bring on: the repeat
            // stops until the pointer moves again.
            guard handler.scrollByWheel(payload.step, height: payload.height) else { return false }
            EditorPointer(
                handler: handler, contentWidth: payload.contentWidth, height: payload.height,
                tabWidth: context.environment.tabWidth
            ).drag(payload.event)
            handler.publishSelection()
            return true
        }
    }
}
