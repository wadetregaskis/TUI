//  🖥️ TUI — A Terminal UI framework for Swift
//  String+ANSIRunSlicing.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Cutting a row into runs, once

extension String {

    /// Cuts this row into consecutive runs and hands each piece to `receive`,
    /// in one pass over the row.
    ///
    /// Each piece is exactly what ``ansiAwareSlice(visibleStart:visibleCount:)``
    /// returns for that run, and `ANSIRunSlicingTests` pins it against that
    /// function over a corpus of styled, linked and wide-glyph rows rather than
    /// restating the rules here. What differs is the cost. The slice function
    /// rebuilds this row's whole segment list and rescans it from the first byte
    /// on every call, so cutting a row into *n* runs walked it *n* times — and a
    /// gradient background cuts at every colour change, which for a smooth ramp
    /// is one run per column. (Measured on the `gradients` stress page:
    /// `ansiAwareSlice` and `ansiSegments` were 14% of the frame between them.)
    ///
    /// The runs are described by a count and a width function rather than an
    /// array, and the pieces are handed over one at a time rather than returned
    /// together, so a caller that consumes each piece as it arrives — painting
    /// it and appending it to a row — allocates nothing per row but its own
    /// output. Runs tile the row from column zero: these are widths, not
    /// positions, and a width of zero yields an empty piece, as the slice
    /// function does for a zero-cell window.
    ///
    /// - Parameters:
    ///   - runCount: How many runs the row is cut into.
    ///   - width: The cell width of the run at an index, left to right.
    ///   - receive: Called once per run, in order, with the run's index and its
    ///     piece of this row.
    @usableFromInline
    package func ansiAwareSlicedRuns(
        runCount: Int,
        width: (Int) -> Int,
        receive: (Int, String) -> Void
    ) {
        ansiAwareSlicedRuns(runCount: runCount, width: width, keepingWideGlyphsWhole: false, receive: receive)
    }

    // The blanked wide glyphs were found 2026-11-29 by `ReplayedRunFieldTests`.
    /// ``ansiAwareSlicedRuns(runCount:width:receive:)``, choosing what becomes
    /// of a glyph that straddles a cut.
    ///
    /// - Parameter keepingWideGlyphsWhole: Whether a wide glyph a cut falls
    ///   inside goes whole into the piece it begins in, the next piece starting
    ///   where the glyph ends and so holding fewer cells than its run, rather
    ///   than being blanked on both sides of the cut. Blanking is right for a
    ///   cut that keeps one side and drops the other (a clip); it is wrong for
    ///   a cut that only paints each side differently, which is what a ramp
    ///   behind a row does, at every column: there, every wide glyph that was
    ///   not at an even boundary would come out as two blank cells (`漢` and the
    ///   emoji-chrome toggle `⬛︎` on a `LinearGradient` background, under
    ///   iTerm2, whose toggles are `⬛︎`). Kept whole, the glyph is drawn on the
    ///   first of its cells' fields, as a terminal draws a wide glyph on one
    ///   background anyway.
    package func ansiAwareSlicedRuns(
        runCount: Int,
        width: (Int) -> Int,
        keepingWideGlyphsWhole: Bool,
        receive: (Int, String) -> Void
    ) {
        guard runCount > 0 else { return }
        // Two shapes are the slice function's own and are delegated rather than
        // reproduced: a single run (nothing to amortise), and a row no wider
        // than the run starting at column zero — where that function returns the
        // whole string verbatim, trailing sequences and an unclosed hyperlink
        // included, and every later piece is empty anyway. (The run at column
        // zero is the first one with any width; leading empty runs do not move
        // the start.)
        var firstPositive = 0
        for index in 0..<runCount where width(index) > 0 {
            firstPositive = width(index)
            break
        }
        if (runCount == 1 && !keepingWideGlyphsWhole) || strippedLength <= firstPositive {
            var start = 0
            for index in 0..<runCount {
                let runWidth = width(index)
                receive(index, ansiAwareSlice(visibleStart: start, visibleCount: runWidth))
                start += max(0, runWidth)
            }
            return
        }

        var cutter = ANSIRunCutter(
            runCount: runCount, firstWidth: width(0), keepingWideGlyphsWhole: keepingWideGlyphsWhole)
        forEachANSISegment { cutter.take($0, width: width, receive: receive) }
        cutter.finish(width: width, receive: receive)
    }

    /// The pieces this row cuts into at the given run widths, gathered up.
    ///
    /// The array form of ``ansiAwareSlicedRuns(runCount:width:receive:)`` — for
    /// callers that want the pieces rather than a stream of them, and the form
    /// the equivalence test states its property over.
    ///
    /// - Parameter runWidths: The cell width of each run, left to right.
    /// - Returns: One piece per run, in the same order.
    @usableFromInline
    package func ansiAwareSlices(runWidths: [Int]) -> [String] {
        var pieces: [String] = []
        pieces.reserveCapacity(runWidths.count)
        ansiAwareSlicedRuns(
            runCount: runWidths.count,
            width: { runWidths[$0] },
            receive: { _, piece in pieces.append(piece) })
        return pieces
    }
}

/// The walk of ``Swift/String/ansiAwareSlicedRuns(runCount:width:keepingWideGlyphsWhole:receive:)``:
/// where it is, and the piece it is gathering.
///
/// A piece is `the style in force where it starts` + `what it holds` +
/// `what it owes an open hyperlink`. The walk is in column order, so the
/// first is a snapshot taken as the piece begins and the last is the link
/// scan's state as the walk leaves it — which is why one pass can answer
/// for every piece, and why each can be handed over the moment its last
/// column goes by. The style is netted (`CarriedStyle`), not the escapes
/// before the piece one after another: replayed, a row with an SGR per
/// cell cut into one-cell runs carried about W²/2 escapes.
///
/// A type, not variables beside functions that share them: such variables live in
/// boxes, and each use of one is checked for a clash as it is made
/// (`swift_beginAccess`), which was 30% of the walk's time on a page of
/// gradients. One value changed in place is checked by the compiler.
private struct ANSIRunCutter {
    let runCount: Int
    let keepingWideGlyphsWhole: Bool

    private var scratch = ""
    private var index = 0
    private var start = 0
    private var end: Int
    private var entered = false
    private var prefix = ""
    private var style = CarriedStyle()
    private var link = HyperlinkScan()
    private var visible = 0
    /// Whether this piece closed the link at its right edge already, before
    /// the blanks of a glyph cut there (``straddle(_:from:to:)``).
    private var closedAtCut = false

    init(runCount: Int, firstWidth: Int, keepingWideGlyphsWhole: Bool) {
        self.runCount = runCount
        self.keepingWideGlyphsWhole = keepingWideGlyphsWhole
        end = max(0, firstWidth)
    }

    /// Takes the row's next segment, handing over each piece it ends; whether
    /// there are more pieces to fill.
    mutating func take(_ segment: ANSISegment, width: (Int) -> Int, receive: (Int, String) -> Void) -> Bool {
        finishPieces(passing: visible, width: width, receive: receive)
        // Every piece is done: ``finish(width:receive:)`` is then a no-op (both
        // of its loops are `while index < runCount`), so stopping here and
        // falling out are the same thing.
        guard index < runCount else { return false }
        switch segment {
        case .ansi(let sequence, let isSGR):
            if start <= visible, visible < end {
                enterPiece()
                scratch += sequence
            }
            if isSGR {
                style.note(sequence)
            } else {
                link.note(sequence)
            }
        case .visible(let character):
            let charWidth = character.terminalWidth
            guard charWidth > 0 else {
                appendZeroWidth(character)
                return true
            }
            let charEnd = visible + charWidth
            while index < runCount, start < charEnd {
                if end > visible {
                    if visible >= start && charEnd <= end {
                        enterPiece()
                        scratch.append(character)
                    } else {
                        straddle(character, from: visible, to: charEnd)
                    }
                }
                guard end <= charEnd else { break }
                finishPiece(width: width, receive: receive)
            }
            visible = charEnd
        }
        return true
    }

    /// Hands over what is left once the row has ended.
    mutating func finish(width: (Int) -> Int, receive: (Int, String) -> Void) {
        finishPieces(passing: visible, width: width, receive: receive)
        // Whatever is left starts past the end of the row: all style, no cells.
        while index < runCount { finishPiece(width: width, receive: receive) }
    }

    private mutating func finishPiece(width: (Int) -> Int, receive: (Int, String) -> Void) {
        receive(index, width(index) > 0 ? prefix + scratch + (entered && !closedAtCut ? link.closingIfOpen : "") : "")
        index += 1
        scratch.removeAll(keepingCapacity: true)
        entered = false
        closedAtCut = false
        prefix = style.prefix()
        start = end
        end = start + (index < runCount ? max(0, width(index)) : 0)
    }

    /// Hands over every piece the walk has now passed the end of.
    private mutating func finishPieces(
        passing columnNow: Int, width: (Int) -> Int, receive: (Int, String) -> Void
    ) {
        while index < runCount, end <= columnNow { finishPiece(width: width, receive: receive) }
    }

    /// The hyperlink in force is restated once, as a piece is entered — the
    /// same rule the single-slice walk applies, and for the same reason: the
    /// columns that opened it are on the other side of the cut.
    private mutating func enterPiece() {
        guard !entered else { return }
        entered = true
        scratch += link.reopening
    }

    private mutating func appendZeroWidth(_ character: Character) {
        guard start <= visible, visible < end else { return }
        enterPiece()
        scratch.append(character)
    }

    /// A glyph over `column ..< charEnd` straddles this piece's edge.
    ///
    /// Keeping wide glyphs whole, it goes whole into the piece it begins
    /// in, and a later piece it reaches into adds nothing for those cells.
    /// Otherwise its in-window cells are blanked, so the piece is the width
    /// it claims, and outside the link, as the single slice's are. Cut by
    /// the left edge it does not enter the piece, so the link is restated
    /// after the blanks; cut by the right edge, the link is closed before
    /// them.
    private mutating func straddle(_ character: Character, from column: Int, to charEnd: Int) {
        if keepingWideGlyphsWhole {
            guard column >= start else { return }
            enterPiece()
            scratch.append(character)
        } else {
            if charEnd > end {
                if entered { scratch += link.closingIfOpen }
                closedAtCut = true
            }
            scratch += String(repeating: " ", count: min(charEnd, end) - max(column, start))
        }
    }
}
