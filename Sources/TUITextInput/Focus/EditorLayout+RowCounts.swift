//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+RowCounts.swift
//
//  Where each of a document's lines starts among its rows at a width, counted
//  from the text's bytes and the layout's starts (`RowCounts`), as far as a
//  frame asks and the rest a slice a frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension EditorLayout {
    /// What the rows of this layout's lines are counted from (``RowCounts``):
    /// its lines, and where each starts in characters.
    var rowCountSource: RowCounts.Source {
        RowCounts.Source(lines: lines, characterStarts: characterStarts)
    }

    /// The first row of each line wrapped at `width`, and one past the last
    /// row at the end, as ``WrappedRows/init(lines:width:tabWidth:)`` counts
    /// them: every line counted, as ``RowCounts`` counts them, from the
    /// text's bytes.
    func rowStarts(width: Int, tabWidth: TabWidth) -> [Int] {
        let counts = RowCounts(source: rowCountSource, width: max(1, width), tabWidth: tabWidth)
        counts.complete()
        return counts.starts
    }

    /// Whether every wrapping kept has every line's rows counted.
    var isCounted: Bool { wrappings.allSatisfy(\.rows.isCounted) }

    /// Counts the next `quota` lines of each width kept whose rows are not
    /// all counted yet, each width once in render pass `pass`
    /// (``RowCounts/countMore(lines:inPass:)``): what a frame does before it
    /// draws, so a large document's rows fill in over the frames after its
    /// first, rather than all in it, and a small one's are all counted in
    /// its first. Once a width, not once a pass: a walk of the frame made
    /// again may draw at a width the first walk did not, as the first frame
    /// does once the editor takes the focus and its scroll bar a cell.
    ///
    /// - Returns: Whether every width's rows are counted.
    @discardableResult
    func countRows(lines quota: Int, inPass pass: UInt32? = nil) -> Bool {
        var done = true
        for wrapping in wrappings where !wrapping.rows.isCounted {
            done = wrapping.rows.countMore(lines: quota, inPass: pass) && done
        }
        return done
    }
}
