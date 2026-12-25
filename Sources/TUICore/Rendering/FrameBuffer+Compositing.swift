//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+Compositing.swift
//
//  Overlay compositing and background painting on `FrameBuffer`.
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Compositing

extension FrameBuffer {
    /// This buffer with `background` in force on every cell that names none of
    /// its own — the buffer-level twin of `String.paintedOver(background:)`.
    ///
    /// What makes a floating layer opaque. A cell that already states its own
    /// background is untouched, so a dialog that paints itself comes back
    /// byte-identical and only the blanks a surface never got round to
    /// colouring are filled.
    ///
    /// - Parameter background: A background escape
    ///   (`SGRState.renderedBackground`), or `""` to leave the buffer alone.
    package func paintedOver(background: String) -> Self {
        guard !background.isEmpty else { return self }
        // Through `replacingLines`, and with the geometry handed back rather
        // than recomputed: painting inserts ESCAPES and no visible cells, so
        // every width this buffer already knows is still true. Letting
        // `FrameBuffer(lines:)` re-measure would walk every line of every
        // floating layer, every frame, to arrive at the numbers above.
        var painted = replacingLines(
            storage.map { $0.paintedOver(background: background) },
            width: width, uniformWidth: linesAreUniformWidth, lineWidths: lineWidths)
        // The runs' cells were painted over it too, wherever their frames leave
        // them bare: the same painting, on their grounds.
        painted.paintRunGrounds { _, ground in ground.paintedOver(background: background) }
        return painted
    }

    /// Creates a new buffer with another buffer composited on top at the specified position.
    ///
    /// Compositing replaces the base cell under every cell of the overlay,
    /// blanks included — a buffer that should not erase what it covers must be
    /// trimmed before it gets here (see ``trimmingTrailingBlankCells()``).
    /// Only a zero-length overlay line is skipped.
    ///
    /// The **field** is the exception, and it is not an exception to the rule
    /// so much as a second statement about the same cell. A glyph and the
    /// colour behind it are two things, and an overlay cell that names no
    /// background of its own has said nothing about the field it lands on — so
    /// it keeps the one that is there, under that cell. That is what makes
    /// `ZStack { Color.red; Text("hi") }` draw the letters ON the red instead
    /// of punching a hole in it, and a label over two colours draws on each; it
    /// costs nothing where the base has no background, which is the ordinary
    /// case. An overlay that names its own background still wins: its escapes
    /// are the later statement.
    ///
    /// - Parameters:
    ///   - overlay: The buffer to composite on top.
    ///   - position: The (x, y) offset where the overlay should be placed.
    /// - Returns: A new buffer with the overlay composited.
    public func composited(with overlay: Self, at position: (x: Int, y: Int)) -> Self {
        composited(with: overlay, at: position, overlayIsPainted: false)
    }

    // Row reuse: `Opacity as composition.md` §117.
    /// ``composited(with:at:)`` for an overlay that has already stated every
    /// cell's field itself, `overlayIsPainted`, so the field it lands on is not
    /// asked for — in the lines or under its runs.
    ///
    /// A floating layer that is a surface (`OverlayLayer.isOpaque`) is painted onto
    /// the page's colour before it is composited, so every cell of it names a
    /// field, and that field is the layer's. Composited as anything else, the one
    /// cell it can still differ on is the surface's own `ESC[49m` on a palette whose
    /// page is the terminal's own: compositing reads a stated 49 as no field and
    /// fills it, so the surface took the field under it and showed it through.
    ///
    /// `terminalForeground` answers with the RGB the terminal reported for its own
    /// foreground, where the caller knows one, as a field: what an overlay cell over a
    /// cell reversed on the terminal's own ink is drawn on. Asked only under such a
    /// cell. Without an answer such a cell is drawn reversed itself
    /// (``String/paintedOver(fieldsReversing:)``), the one other spelling.
    ///
    /// `composingRows`, where given, puts a painted overlay's rows together itself:
    /// it is handed the base's line on every row of the result ("" past the base's
    /// end), the overlay's line on a row (`nil` where it has none), and the function
    /// that cuts a row's base line into the pieces either side of an overlay line so
    /// wide (``OverlayRowPieces``), and must leave each row as those pieces joined
    /// round the overlay's line. It may join pieces it kept from an earlier
    /// composite of the same base line, column, width and line width
    /// (`OpacityRowReuse`). Not asked for an
    /// overlay that is not painted, or one at a negative column.
    package func composited(
        with overlay: Self, at position: (x: Int, y: Int), overlayIsPainted: Bool,
        terminalForeground: () -> SGRState.Colour? = { nil },
        composingRows: ((inout [String], (Int) -> String?, (String, Int?) -> OverlayRowPieces) -> Void)? = nil
    ) -> Self {
        guard !overlay.isEmpty else {
            // Nothing visible to draw, but the overlay may still carry its
            // own nested layers / hit-test regions that need to be
            // lifted into the result.
            // All FOUR payloads, as the in-place twin's guard names them: a
            // faded subtree clamped to no rows is exactly a line-empty overlay
            // whose only payload is its opacity region, and this returned
            // `self` for it while `composite(with:at:)` lifted the region.
            guard overlay.hasNonLinePayloads else { return self }
            var result = self
            result.liftNonLinePayloads(from: overlay, shiftedByX: position.x, y: position.y)
            return result
        }

        // A painted overlay is inserted as it is, between the pieces of the base
        // either side of it; at a negative column it is cut first, below.
        let insertsInPieces = overlayIsPainted && position.x >= 0

        // Over a uniform base the in-place twin IS this composite, and touches
        // only the rows the overlay covers: on a copy of this buffer it costs the
        // copy of the array of rows (a retain each) and the overlay's rows. Built
        // here, every row of the base was padded — a measure each — and measured
        // again by `Self(lines:)`, however little the overlay covered, and the
        // root composites every floating layer through here: a menu, a tooltip,
        // every `.offset` view's drawing. A one-cell overlay over 800 rows of
        // wide glyphs cost 17.1× what it did over 50 (hunt 11-20, CORE1-4). Not
        // for a painted overlay whose rows the caller puts together itself
        // (`composingRows`), which reads every row by design.
        if linesAreUniformWidth, !(insertsInPieces && composingRows != nil) {
            var copy = self
            copy.composite(
                with: overlay, at: position, overlayIsPainted: overlayIsPainted, terminalForeground: terminalForeground)
            return copy
        }

        let resultWidth = max(width, position.x + overlay.width)
        let resultHeight = max(height, position.y + overlay.height)
        // Each base row's width as this buffer knows it — measured here only where
        // it knows none, and then once — so a row is padded without measuring it
        // and the result built without measuring it again. A row is padded to
        // `resultWidth` and an insertion keeps its width, so each row of the
        // result is the wider of the two.
        let baseWidths = (0..<resultHeight).map { row in
            knownWidth(ofRow: row, line: row < lines.count ? lines[row] : "")
        }
        let rowWidths = baseWidths.map { Swift.max($0, resultWidth) }

        // The fields each overlay row was painted over, for the overlay's runs to
        // record — kept only when it carries any, and when it was painted over them.
        // See `shiftedRuns(groundedOn:byX:y:)`.
        var fields =
            overlay.animatedCells.isEmpty || overlayIsPainted
            ? nil : [FieldsUnderOverlay](repeating: .none, count: overlay.lines.count)

        // The overlay's line on a row of the result, where it has one with anything
        // on it.
        func overlayLine(onRow row: Int) -> String? {
            let overlayRow = row - position.y
            guard overlayRow >= 0, overlayRow < overlay.lines.count, !overlay.lines[overlayRow].isEmpty
            else { return nil }
            return overlay.lines[overlayRow]
        }
        // A painted overlay's row, in its pieces (`OverlayRowPieces`): the base's
        // line padded, and cut round the overlay's line where it has one of
        // `overlayWidth` cells on the row.
        func pieces(_ base: String, overlayWidth: Int?) -> OverlayRowPieces {
            // Measured once, for the pad and the split both.
            let baseWidth = base.strippedLength
            return Self.paintedOverlayPieces(
                base: base.padToVisibleWidth(resultWidth, knownVisibleWidth: baseWidth), atColumn: position.x,
                overlayWidth: overlayWidth, baseWidth: Swift.max(baseWidth, resultWidth),
                terminalForeground: terminalForeground)
        }
        // One row of the result from the base's line on it ("" past the base's
        // end, which pads to a blank row): the line padded to the result's width,
        // with the overlay's line on that row, if it has one, inserted.
        func composedRow(_ row: Int, _ base: String) -> String {
            let baseLine = base.padToVisibleWidth(resultWidth, knownVisibleWidth: baseWidths[row])
            if insertsInPieces {
                let line = overlayLine(onRow: row)
                return Self.paintedOverlayPieces(
                    base: baseLine, atColumn: position.x, overlayWidth: line?.strippedLength,
                    baseWidth: rowWidths[row], terminalForeground: terminalForeground
                ).joined(around: line ?? "")
            }
            guard let overlayLine = overlayLine(onRow: row) else { return baseLine }
            let overlayRow = row - position.y
            let inserted = Self.insertOverlay(
                base: baseLine,
                overlay: overlayLine,
                atColumn: position.x,
                overlayIsPainted: overlayIsPainted,
                knownBaseWidth: rowWidths[row],
                knownOverlayWidth: overlay.knownWidth(ofRow: overlayRow, line: overlayLine),
                terminalForeground: terminalForeground
            )
            fields?[overlayRow] = inserted.fields
            return inserted.line
        }

        var result = (0..<resultHeight).map { $0 < lines.count ? lines[$0] : "" }
        if insertsInPieces, let composingRows {
            composingRows(&result, overlayLine(onRow:), pieces(_:overlayWidth:))
        } else {
            for row in result.indices {
                result[row] = composedRow(row, result[row])
            }
        }

        // Not `Self(lines:)`, which measured every row to learn `rowWidths`. A
        // result of no rows is as wide as one of any rows would be, as the
        // in-place twin's is: measured, it was none.
        let resultUniform = rowWidths.allSatisfy { $0 == resultWidth }
        var composited = FrameBuffer(
            lines: result, width: rowWidths.max() ?? resultWidth, uniformWidth: resultUniform,
            lineWidths: resultUniform ? nil : rowWidths)
        assert(
            Self.firstLineWidthMismatch(in: result, against: rowWidths, from: 0) == nil,
            "a composited row is not its base row's width padded to the composite's")
        // Keep this buffer's own layers + hit-test regions (their
        // overflow cut where the overlay lands); lift the overlay's nested
        // ones, shifted to where the overlay was placed.
        composited.overlays = overflowCovered(under: overlay, at: position)
        composited.overlaysAreFreeOfOverflow = overlaysAreFreeOfOverflow
        composited.appendOverlays(of: overlay, shiftedByX: position.x, y: position.y)
        composited.hitTestRegions = hitTestRegions
        composited.appendHitTestRegions(of: overlay, shiftedByX: position.x, y: position.y)
        // The base's runs are dropped where the overlay covers them, for the
        // same reason its regions are punched below: a run replays its cells
        // over whatever is on screen, and a spinner under a freshly-opened
        // popup would repaint itself THROUGH the popup within one tick. The
        // modal and alert presenters cleared base runs by hand for exactly
        // this; every other overlap — popovers, menus, toasts, ZStack
        // siblings — went uncovered. A partly covered run is CUT to the cells
        // still showing, not dropped whole — `FrameBuffer+Punching.swift` has
        // the reasoning (688a9aa7; it used to be dropped, and a spinner half
        // under a popover froze). The in-place twin below defers here.
        let punched = claimsPunched(by: overlay, at: position)
        composited.animatedCells =
            punched.animatedCells + overlay.shiftedRuns(groundedOn: fields, byX: position.x, y: position.y)
        // BOTH sides. The result is built from a bare `Self(lines:)`, so the
        // DESTINATION's own regions are as easy to drop here as the overlay's
        // — and dropping them un-fades a faded buffer the moment anything is
        // composited into it, which is what `_UserResizableCore` and `Grid` do
        // to their contents routinely.
        //
        // The destination's regions are PUNCHED first: they name cells of the
        // base, and the overlay just replaced some of those cells. A claim
        // left standing over the replaced footprint would fade the overlay's
        // content at the root — content that was never under the fade, as in
        // `.opacity(0.5).overlay { … }`, where the overlay applies to the
        // already-faded view.
        composited.opacityRegions =
            punched.opacityRegions + overlay.shiftedOpacityRegions(byX: position.x, y: position.y)
        return composited
    }

    /// Composites `overlay` on top at `position`, **in place**, touching only
    /// the rows the overlay actually covers.
    ///
    /// Identical in result to ``composited(with:at:)``, and there for the case
    /// that method is quadratic in: compositing many small children into one
    /// canvas. `composited` returns a new buffer, so it copies the array of
    /// rows per call — and over a ragged base rebuilds and re-pads *every* line
    /// of it — so folding n children through it costs n × canvas even when each
    /// child covers two rows. A custom `Layout` placing 160 subviews paid 160
    /// full-canvas rebuilds, which is most of what made it slow. (Over a uniform
    /// base `composited` is this, on a copy.)
    ///
    /// Only valid while the receiver's lines are uniform width, which is what
    /// lets the width bookkeeping stay incremental; otherwise it falls back to
    /// the copying path, so callers need not check.
    public mutating func composite(with overlay: Self, at position: (x: Int, y: Int)) {
        composite(with: overlay, at: position, terminalForeground: { nil })
    }

    private var hasNonLinePayloads: Bool {
        !overlays.isEmpty || !hitTestRegions.isEmpty || !animatedCells.isEmpty || !opacityRegions.isEmpty
    }

    private mutating func liftNonLinePayloads(from overlay: Self, shiftedByX dx: Int, y dy: Int) {
        appendOverlays(of: overlay, shiftedByX: dx, y: dy)
        appendHitTestRegions(of: overlay, shiftedByX: dx, y: dy)
        animatedCells.append(contentsOf: overlay.shiftedRuns(groundedOn: nil, byX: dx, y: dy))
        opacityRegions.append(contentsOf: overlay.shiftedOpacityRegions(byX: dx, y: dy))
    }

    /// ``composite(with:at:)`` with the RGB the terminal reported for its own
    /// foreground, where the caller knows one, and for an overlay that already
    /// states every field it needs (`overlayIsPainted`, drawn over nothing of
    /// the base's) — see ``composited(with:at:overlayIsPainted:terminalForeground:)``.
    package mutating func composite(
        with overlay: Self, at position: (x: Int, y: Int), overlayIsPainted: Bool = false,
        terminalForeground: () -> SGRState.Colour?
    ) {
        guard !overlay.isEmpty else {
            // No visible cells, but nested layers, hit regions, animated runs, and opacity regions still lift.
            guard overlay.hasNonLinePayloads else { return }
            liftNonLinePayloads(from: overlay, shiftedByX: position.x, y: position.y)
            return
        }
        guard linesAreUniformWidth else {
            self = composited(
                with: overlay, at: position, overlayIsPainted: overlayIsPainted,
                terminalForeground: terminalForeground)
            return
        }

        let resultWidth = Swift.max(width, position.x + overlay.width)
        let resultHeight = Swift.max(height, position.y + overlay.height)

        // Written through `storage`, not `lines`: the row writes below are the
        // whole point of this method, and each one through the public property
        // would re-measure the entire canvas to derive a width this method
        // already knows and overwrites at the end.
        //
        // Grow to the final size. Rows the overlay does not reach keep their
        // contents; they are re-padded only when the width actually grew, which
        // is what keeps every line the same width (and the bookkeeping below
        // honest) without touching them on the common in-bounds path.
        if storage.count < resultHeight {
            storage.append(
                contentsOf: Array(
                    repeating: String.spaces(resultWidth),
                    count: resultHeight - storage.count))
        }
        if resultWidth > width {
            for row in storage.indices {
                storage[row] = storage[row].padToVisibleWidth(resultWidth)
            }
        }

        // As in the copying twin: the fields each overlay row was painted over,
        // and none for a painted overlay, which is painted over nothing. Its line
        // goes in as it is, so its runs' grounds must keep the fields the overlay
        // stated too: grounded on the base's, a run replayed its frames on a
        // field its line does not show, and the next full frame took it back —
        // a flicker between two fields at the animation's rate, which a pinned
        // header carrying a spinner, over a selected row, drew (hunt 11-20,
        // CORE1-9).
        var fields =
            overlay.animatedCells.isEmpty || overlayIsPainted
            ? nil : [FieldsUnderOverlay](repeating: .none, count: overlay.lines.count)
        // A painted overlay as wide as the canvas from its first column covers
        // each of its rows whole: nothing of the base shows on them, so the base
        // need not be split around it — the split reads every cell of the row —
        // and the row is the overlay, between the resets an insertion puts round
        // it (``endsPlain(_:)``). A table's header pinned to a scroll view's top
        // is one, drawn over a row of its own on every frame that scrolls past
        // it (SCROLL-FIT P6b), and the split was most of what pinning it cost.
        // It reports no fields, as a painted overlay needs none (above).
        let coversRows = overlayIsPainted && position.x == 0 && overlay.linesAreUniformWidth
            && overlay.width >= resultWidth
        for overlayRow in overlay.lines.indices {
            let row = position.y + overlayRow
            guard row >= 0, row < storage.count else { continue }
            let overlayLine = overlay.lines[overlayRow]
            guard !overlayLine.isEmpty else { continue }
            if coversRows, Self.endsPlain(storage[row]) {
                storage[row] = Self.ansiReset + overlayLine + Self.ansiReset
                continue
            }
            // The row is `resultWidth` already: every row was `width` (the
            // guard above), and was padded to `resultWidth` if that is wider.
            // Measuring it again to pad it by nothing walked the whole row, a
            // second time beside the split's own walk, for every overlay.
            assert(
                storage[row].strippedLength == resultWidth,
                "a buffer said its rows are one width, and row \(row) is not \(resultWidth) cells")
            let inserted = Self.insertOverlay(
                base: storage[row],
                overlay: overlayLine,
                atColumn: position.x,
                overlayIsPainted: overlayIsPainted,
                knownBaseWidth: resultWidth,
                knownOverlayWidth: overlay.knownWidth(ofRow: overlayRow, line: overlayLine),
                terminalForeground: terminalForeground)
            storage[row] = inserted.line
            fields?[overlayRow] = inserted.fields
        }

        width = resultWidth
        linesAreUniformWidth = true
        lineWidths = nil
        coverOverflow(under: overlay, at: position)
        appendOverlays(of: overlay, shiftedByX: position.x, y: position.y)
        appendHitTestRegions(of: overlay, shiftedByX: position.x, y: position.y)
        // Punched, then lifted — same reasoning as the copying twin above: the
        // overlay replaced base cells that pending regions were claiming and
        // runs were repainting.
        (animatedCells, opacityRegions) = claimsPunched(by: overlay, at: position)
        animatedCells.append(
            contentsOf: overlay.shiftedRuns(groundedOn: fields, byX: position.x, y: position.y))
        opacityRegions.append(
            contentsOf: overlay.shiftedOpacityRegions(byX: position.x, y: position.y))
    }

    /// Writes each of `rows` in place, each line as wide as the buffer, as
    /// ``composite(with:at:)`` writes the rows it lays an overlay into: the
    /// width kept, every line that width, and no per-line widths carried.
    /// For ``composite(rowOverlays:)``, which has checked the widths.
    mutating func replaceRowsKeepingWidth(_ rows: [(row: Int, line: String)]) {
        guard !rows.isEmpty else { return }
        for (row, line) in rows {
            assert(
                line.strippedLength == width,
                "a row laid over a buffer one width is \(line.strippedLength) cells, not \(width)")
            storage[row] = line
        }
        linesAreUniformWidth = true
        lineWidths = nil
    }
}
