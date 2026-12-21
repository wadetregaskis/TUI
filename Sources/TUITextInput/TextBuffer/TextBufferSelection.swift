//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferSelection.swift
//
//  The selection in a text editor bound to a `TextBuffer` (TEXT-BINDING-1
//  (c), stage 4): shaped as `AttributedTextSelection` is for an
//  `AttributedString`, its indices a buffer's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// TUI-specific. The selection in a text editor bound to a ``TextBuffer``:
/// an insertion point, or one or more ranges of the text.
///
/// Its indices are the buffer's, which count UTF-8 bytes, so placing a
/// selection costs no walk of the text. The editor takes an index inside a
/// character as that character's start, and one past the end of the text as
/// its end.
///
/// ```swift
/// @State private var log = TextBuffer(loadedText)
/// @State private var selection = TextBufferSelection()
///
/// TextEditor(text: $log, selection: $selection)
/// ```
@_spi(TextBuffer)
public struct TextBufferSelection: Equatable, Sendable {
    /// The selected indices of a text.
    @frozen public enum Indices: Equatable, Sendable {
        /// An insertion point: nothing selected, the caret at the index.
        case insertionPoint(TextBuffer.Index)

        /// One or more selected ranges.
        case ranges(RangeSet<TextBuffer.Index>)
    }

    /// The indices the selection was made with, or `nil` for ``init()``'s:
    /// an insertion point at the end of whichever text it is read in.
    var storedIndices: Indices?

    /// The side the caret leans to where a row wrapped: upstream for a
    /// selection made outside the editor, as the macOS text system reports
    /// a caret the program set; the editor sets the lean its keys leave.
    var lean: TextSelectionAffinity = .upstream

    /// Creates the default selection for a new text editor: an insertion point
    /// at the end of the text.
    public init() {}

    /// Creates a selection that is an insertion point.
    ///
    /// - Parameter insertionPoint: Where the caret is.
    public init(insertionPoint: TextBuffer.Index) {
        storedIndices = .insertionPoint(insertionPoint)
    }

    /// Creates a selection of one range; an empty range is an insertion point
    /// at its start.
    ///
    /// - Parameter range: The selected range.
    public init(range: Range<TextBuffer.Index>) {
        storedIndices = range.isEmpty ? .insertionPoint(range.lowerBound) : .ranges(RangeSet(range))
    }

    /// Creates a selection of several ranges. An editor selects one range,
    /// so it shows the first.
    ///
    /// - Parameter ranges: The selected ranges.
    public init(ranges: RangeSet<TextBuffer.Index>) {
        storedIndices = .ranges(ranges)
    }

    /// The selection's indices in a text: its own where they lie inside
    /// `text`, and otherwise an insertion point at the text's end.
    ///
    /// - Parameter text: The text the selection is in.
    /// - Returns: The selected indices.
    public func indices(in text: TextBuffer) -> Indices {
        switch storedIndices {
        case .insertionPoint(let index):
            if index <= text.endIndex { return .insertionPoint(index) }
        case .ranges(let ranges):
            if let last = ranges.ranges.last, last.upperBound <= text.endIndex { return .ranges(ranges) }
        case nil:
            break
        }
        return .insertionPoint(text.endIndex)
    }

    /// The side the caret leans to where its position is both the end of one
    /// row and the start of the next.
    ///
    /// - Parameter text: The text the selection is in.
    /// - Returns: The selection's affinity.
    public func affinity(in text: TextBuffer) -> TextSelectionAffinity {
        lean
    }

    /// Whether an index the selection was made with lies past the end of
    /// `text`: one made in a longer buffer the app has since shortened, which
    /// ``indices(in:)`` reads as a caret at the end and the editor writes
    /// back so.
    func reachesPastEnd(of text: TextBuffer) -> Bool {
        switch storedIndices {
        case .insertionPoint(let index): index > text.endIndex
        case .ranges(let ranges): ranges.ranges.last.map { $0.upperBound > text.endIndex } ?? false
        case nil: false
        }
    }

    /// The first range the selection holds in `text`, as UTF-8 offsets, each
    /// at a scalar's start: what an editor, which selects one range, takes.
    func utf8Range(in text: TextBuffer) -> Range<Int> {
        let range: Range<TextBuffer.Index> =
            switch indices(in: text) {
            case .insertionPoint(let index): index..<index
            case .ranges(let ranges): ranges.ranges.first ?? text.endIndex..<text.endIndex
            }
        let lower = text.utf8Offset(of: range.lowerBound)
        return lower..<max(lower, text.utf8Offset(of: range.upperBound))
    }
}
