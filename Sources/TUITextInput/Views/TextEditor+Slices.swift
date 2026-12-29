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

    /// Ends the frame this render draws (``EditorLayout/endFrame()``), and
    /// does a slice of the find bar's search
    /// (``FindMatchCache/searchMore()``). Where rows are left to count or
    /// the search goes on, asks for the next frame, a 60 Hz frame on, to do
    /// the next slice.
    func endFrame(_ handler: TextEditorHandler, context: RenderContext) {
        let layout = handler.displayLayout()
        layout.endFrame()
        if handler.drawsLineStyles || handler.attributedSource != nil || handler.highlightLayer != nil {
            let low = min(handler.scrollLine, handler.cursorLine)
            let high = max(handler.scrollLine + max(1, handler.viewportHeight), handler.cursorLine)
            handler.lineStyleCache.trim(keeping: max(0, low)...max(0, high))
        }
        // One slice a frame: a walk of it made again, for what an effect
        // wrote (`FrameSettling`), does none, but asks for the next frame
        // again, as each walk's requests are the frame's. The find bar's
        // count, which the slice moves on, is such a write: a slice in each
        // walk was three a frame, and a key typed into the bar over 100 MB
        // took 200 ms.
        let pass = context.stateStorage?.currentPass
        if pass == nil || handler.searchedPass != pass {
            handler.searchedPass = pass
            if handler.findCache?.isSearching == true {
                handler.changeFindMatches(in: handler.layout()) { $0.searchMore() }
            }
        }
        guard !layout.isCounted || (handler.findCache?.isSearching ?? false) else { return }
        context.requestWake(token: "texteditor-slice-\(context.identity.path)", afterSeconds: 1.0 / 60)
    }
}
