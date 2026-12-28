//  🖥️ TUI — A Terminal UI framework for Swift
//  ASCIIArt.swift
//
//  What a conversion produces: the styled lines, and what each cell's ink and
//  field were actually drawn at.
//
//  Created by Wade Tregaskis
//  License: MIT

// See `Documentation/Colour and styling/Opacity as composition.md` §42.
// Previously `ASCIIConverter.convert(_:width:height:)` returned `[String]`, which
// had nowhere to carry per-cell alpha; renderers composited over black instead.
// Not public. The engine behind `Image`, whose inputs and output change as the rendering does. Could be public,
// with an output that does not expose TUI's escape sequences, if an app needs to turn a picture into text
// outside a view.
/// The result of converting an ``RGBAImage`` to styled terminal text.
///
/// Carries the ANSI-styled cell rows alongside per-cell opacity runs
/// (``coverage``) and fully transparent runs (``uncovered``), so callers can
/// composite semi-transparent images over whatever sits behind them rather than
/// flattening onto a solid background.
package struct ASCIIArt: Sendable, Equatable {
    /// The styled lines, one per cell row.
    package var lines: [String]

    /// Runs of cells whose glyph (ink) or background (field) has partial
    /// coverage (`< 255`).
    ///
    /// Empty for a fully opaque image, avoiding per-cell allocation on the
    /// common path.
    package var coverage: [CoverageRun]

    // See `Documentation/Colour and styling/Opacity as composition.md` §70.5.
    /// The cells nothing of the picture reaches: every pixel each one was drawn from is
    /// fully transparent. Runs in reading order, at `ink` and `field` 0 — which is what
    /// those cells were drawn at.
    ///
    /// **Not part of ``coverage``, and not redundant with the lines.** A colour renderer
    /// already spells such a cell in its bytes — a space stating no colour — and
    /// `coverage` becomes compositor claims, which a cell stating nothing does not need.
    /// But a ``ASCIIColorMode/mono`` line has no colours to leave out: the space where a
    /// pixel is transparent and the space where it is dark are the same byte. A caller
    /// that draws mono in a theme's ink and paper — `Image` does — needs this to leave
    /// the paper off a transparent surround, rather than papering over whatever the
    /// picture sits on.
    ///
    /// Recorded by every renderer in every mode, so it is a fact about the picture and
    /// not about one caller's mode. Empty for a picture with no fully transparent cell,
    /// which is nearly every picture: nothing is recorded and nothing allocated.
    package var uncovered: [CoverageRun]

    /// Wraps a cached layout fact so synthesized `Equatable` ignores it.
    struct CachedWidth: Sendable, Equatable {
        var value: Int?
        static func == (_: Self, _: Self) -> Bool { true }
    }

    private var cachedUniformWidth = CachedWidth()

    /// The exact visible width of every line when the converter knows every
    /// glyph emitted is one cell wide (all built-in block, braille, ASCII, and
    /// Unicode sets, and any single-cell custom ramp), or `nil` when a caller
    /// must measure the lines (e.g. a custom ramp containing wide glyphs).
    package var knownUniformWidth: Int? {
        get { cachedUniformWidth.value }
        set { cachedUniformWidth.value = newValue }
    }

    /// Creates a converted picture from styled lines and optional alpha runs.
    package init(lines: [String], coverage: [CoverageRun] = [], uncovered: [CoverageRun] = []) {
        self.lines = lines
        self.coverage = coverage
        self.uncovered = uncovered
    }

    package init(
        lines: [String], coverage: [CoverageRun] = [], uncovered: [CoverageRun] = [],
        knownUniformWidth: Int?
    ) {
        self.lines = lines
        self.coverage = coverage
        self.uncovered = uncovered
        self.cachedUniformWidth = CachedWidth(value: knownUniformWidth)
    }

    // Coalescing mirrors `Array.appendCoalescing` on `OpacityRegion` one module up.
    /// A contiguous run of cells on one line whose ink and field share a coverage.
    ///
    /// Stored as runs rather than individual cells because an image's alpha is
    /// typically uniform across large regions (such as a transparent surround),
    /// and a fully opaque photograph produces no runs at all.
    package struct CoverageRun: Sendable, Equatable {
        /// The zero-based row index into ``ASCIIArt/lines``.
        package var line: Int

        /// The zero-based column range on that line.
        package var columns: Range<Int>

        /// Foreground (glyph) coverage (`0` = transparent, `.max` = opaque or no glyph).
        package var ink: UInt8

        /// Background (cell field) coverage (`0` = transparent, `.max` = opaque or unpainted).
        package var field: UInt8

        /// Creates a coverage run for a contiguous column range on a single line.
        package init(line: Int, columns: Range<Int>, ink: UInt8, field: UInt8) {
            self.line = line
            self.columns = columns
            self.ink = ink
            self.field = field
        }
    }
}

/// Collects a picture's coverage runs as its cells are emitted.
///
/// Every renderer walks cells left to right, top to bottom, so a run closes when the
/// next cell disagrees about either channel or skips a column. Fully opaque cells are
/// dropped rather than recorded, which is what keeps an opaque picture's list empty
/// without the caller testing for it.
struct CoverageMap {
    private(set) var runs: [ASCIIArt.CoverageRun] = []

    /// One cell, at `column` of `line`.
    ///
    /// The two channels are separate because a half-block cell paints them from
    /// DIFFERENT pixels — the top pixel is the field and the bottom one the ink — so a
    /// cell can be fully covered in one and not at all in the other. That is also the
    /// case that stops such a cell coalescing with its neighbours.
    /// `@inline(__always)` because this runs once per CELL of every converted picture,
    /// and its whole body for an opaque one is the first `guard`. Unannotated it was a
    /// non-inlined call per cell — 120 × 50 of them per frame — and the glyph path
    /// measured +3.9% for it. This module counts retain/release pairs in its inner
    /// loops; a call that does nothing is not free here.
    @inline(__always)
    mutating func note(line: Int, column: Int, ink: UInt8, field: UInt8) {
        guard ink != .max || field != .max else { return }
        if var last = runs.last, last.line == line, last.columns.upperBound == column,
            last.ink == ink, last.field == field
        {
            last.columns = last.columns.lowerBound..<(column + 1)
            runs[runs.count - 1] = last
            return
        }
        runs.append(
            ASCIIArt.CoverageRun(
                line: line, columns: column..<(column + 1), ink: ink, field: field))
    }
}
