//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+Slices.swift
//
//  What an editor of a large text does a slice of in each frame it draws,
//  rather than all in its first: so its first frame draws what it shows, and
//  the frames after it fill the rest in while keys are still answered. A
//  slice is so much work, never so much time, so the same keys draw the same
//  frames however fast the machine, and a small text is done in its first.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension _TextEditorCore {
    /// Counts this frame's slice of the rows not counted yet
    /// (``EditorLayout/countRows(lines:inPass:)``, ``RowCounts/sliceLines``
    /// lines a width), before the frame draws them and the scroll bar sized
    /// to them: one slice a width in render pass `pass`, however often the
    /// frame is walked.
    func countSlice(layout: EditorLayout, pass: UInt32?) {
        layout.countRows(lines: RowCounts.sliceLines, inPass: pass)
    }

    /// Ends the frame this render draws (``EditorLayout/endFrame()``), and,
    /// where rows are left to count, asks for the next frame, a 60 Hz frame
    /// on, to count the next slice.
    func endFrame(_ handler: TextEditorHandler, context: RenderContext) {
        let layout = handler.displayLayout()
        layout.endFrame()
        guard !layout.isCounted else { return }
        context.requestWake(token: "texteditor-slice-\(context.identity.path)", afterSeconds: 1.0 / 60)
    }
}
