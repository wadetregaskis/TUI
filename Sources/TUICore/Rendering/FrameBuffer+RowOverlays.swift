//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+RowOverlays.swift
//
//  Many one-row overlays laid over a buffer as one composite each would lay
//  them, with each row's line walked once rather than once an overlay: a
//  canvas's labels over its pixel cells.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FrameBuffer {
    /// One row of cells to lay over a buffer: `line`, `width` cells wide, at
    /// (`column`, `row`), with the claims its cells make, from its own
    /// top-left (``OpacityRegion``).
    package struct RowOverlay {
        package var row: Int
        package var column: Int
        package var line: String
        package var width: Int
        package var opacityRegions: [OpacityRegion]

        package init(row: Int, column: Int, line: String, width: Int, opacityRegions: [OpacityRegion]) {
            self.row = row
            self.column = column
            self.line = line
            self.width = width
            self.opacityRegions = opacityRegions
        }

        /// The overlay as a buffer of its own, which ``FrameBuffer/composite(with:at:)`` lays.
        var buffer: FrameBuffer {
            var buffer = FrameBuffer(lines: [line], width: width, lineWidths: [width])
            buffer.opacityRegions = opacityRegions
            return buffer
        }
    }

    // CANVAS-PERF: one composite at a time cost 13.9% of a frame on
    // `canvas-labels`.
    /// Lays each of `overlays` over this buffer in turn, exactly as
    /// ``composite(with:at:)`` lays each one's ``RowOverlay/buffer``: the same
    /// lines, byte for byte, and the same claims in the same order.
    ///
    /// One at a time, each composite splits its row's line at the overlay, and
    /// the split reads the line from its start: a row of eight labels over a
    /// canvas's pixel cells, whose lines are long runs of escapes, read the row
    /// eight times, and each composite punched the overlay's cells out of every
    /// claim the canvas made, a copy of hundreds a label (13.9% of a frame on
    /// the `canvas-labels` page). Here a row's overlays are laid left to
    /// right, each split from what the last left of the line, which is where a
    /// composite's split would have read on from: the last one's tail starts
    /// with a reset and states the style the base had there, so the split's
    /// state after it is the base's, as it is reading the whole line. The
    /// claims are punched once, each region by the overlays on its rows in
    /// their order, as the composites punched them one after another.
    ///
    /// That holds for overlays on the buffer, in order, with a cell between
    /// two on a row, on a buffer of one width with no runs, no overflow and no
    /// link, whose own claims stay inside their cells; anything else is laid
    /// one composite at a time. A cell between, because a split at the first
    /// column takes nothing of the line, where one further along takes the
    /// escapes before its column: an overlay right after another, split from
    /// the last one's tail, would leave out the style that tail restates,
    /// which the composite's split of the whole line keeps. A canvas's runs
    /// always have one: a run ends where no glyph is.
    ///
    /// - Parameters:
    ///   - overlays: The overlays, in row order and, on a row, left to right.
    ///   - terminalForeground: The RGB the terminal reported for its own
    ///     foreground, where the caller knows one (``composited(with:at:overlayIsPainted:terminalForeground:composingRows:)``).
    package mutating func composite(
        rowOverlays overlays: [RowOverlay], terminalForeground: () -> SGRState.Colour? = { nil }
    ) {
        guard !overlays.isEmpty else { return }
        guard laysInOneWalk(overlays) else {
            for overlay in overlays {
                composite(
                    with: overlay.buffer, at: (x: overlay.column, y: overlay.row), terminalForeground: terminalForeground)
            }
            return
        }
        var rows: [(row: Int, line: String)] = []
        var first = 0
        while first < overlays.count {
            var end = first + 1
            while end < overlays.count, overlays[end].row == overlays[first].row { end += 1 }
            let row = overlays[first].row
            rows.append((row, Self.laying(
                overlays[first..<end], over: lines[row], width: width, terminalForeground: terminalForeground)))
            first = end
        }
        replaceRowsKeepingWidth(rows)
        // What each composite did beside its row, which a buffer with no
        // overflow among its layers does once as well as many times.
        coverOverflow(under: FrameBuffer(), at: (x: 0, y: 0))
        opacityRegions = Self.punching(opacityRegions, by: overlays)
        for overlay in overlays where !overlay.opacityRegions.isEmpty {
            opacityRegions.append(contentsOf: overlay.opacityRegions.map { $0.shifted(byX: overlay.column, y: overlay.row) })
        }
    }

    /// Whether ``composite(rowOverlays:)`` can lay `overlays` a row at a time
    /// and draw what laying each in turn draws.
    func laysInOneWalk(_ overlays: [RowOverlay]) -> Bool {
        guard linesAreUniformWidth, animatedCells.isEmpty, overlaysHoldNoOverflow else { return false }
        var last: (row: Int, end: Int) = (-1, 0)
        for overlay in overlays {
            guard overlay.row >= 0, overlay.row < lines.count, overlay.column >= 0, overlay.width > 0,
                overlay.column + overlay.width <= width,
                overlay.row > last.row || (overlay.row == last.row && overlay.column > last.end),
                !overlay.line.isEmpty, !Self.opensLink(overlay.line), overlay.line.strippedLength == overlay.width
            else { return false }
            for region in overlay.opacityRegions {
                guard region.offsetY >= 0, region.offsetY + region.height <= 1, region.offsetX >= 0,
                    region.offsetX + region.width <= overlay.width
                else { return false }
            }
            if overlay.row != last.row, Self.opensLink(lines[overlay.row]) { return false }
            last = (overlay.row, overlay.column + overlay.width)
        }
        return true
    }

    /// Whether `line` holds an operating-system command (a link): the split
    /// carries an open link across the overlay, which a split read from the
    /// middle of the line would not know of.
    private static func opensLink(_ line: String) -> Bool {
        var afterEscape = false
        for byte in line.utf8 {
            if afterEscape, byte == 0x5D { return true }
            afterEscape = byte == 0x1B
        }
        return false
    }

    /// `base`, a row `width` cells wide, with `overlays` laid over it left to
    /// right, as one ``insertOverlay(base:overlay:atColumn:overlayIsPainted:knownBaseWidth:terminalForeground:)``
    /// after another lays them.
    private static func laying(
        _ overlays: ArraySlice<RowOverlay>, over base: String, width: Int, terminalForeground: () -> SGRState.Colour?
    ) -> String {
        var laid = ""
        var rest = base
        var restColumn = 0
        for overlay in overlays {
            let column = overlay.column - restColumn
            let split = rest.ansiOverlaySplit(
                prefixColumns: column, suffixDropColumns: column + overlay.width, knownTotalWidth: width - restColumn,
                terminalForeground: terminalForeground)
            let seams = seams(of: split, atColumn: column)
            laid += seams.head
            laid += overlayPainted(overlay.line, over: split, overlayIsPainted: false)
            rest = seams.tail
            restColumn = overlay.column + overlay.width
        }
        laid += rest
        return laid
    }

    /// `regions` with every overlay's cells punched out, as one composite after
    /// another punches them: the same pieces, in the same order.
    private static func punching(_ regions: [OpacityRegion], by overlays: [RowOverlay]) -> [OpacityRegion] {
        guard !regions.isEmpty else { return [] }
        // The overlays on each row, in their order: a region asks only its rows'.
        var onRow: [Int: [Range<Int>]] = [:]
        for overlay in overlays { onRow[overlay.row, default: []].append(overlay.column..<(overlay.column + overlay.width)) }
        var punched: [OpacityRegion] = []
        punched.reserveCapacity(regions.count)
        for region in regions { appendPieces(of: region, around: onRow, to: &punched) }
        return punched
    }

    /// `region` less the cells of `onRow`, each row's left to right and apart, onto `pieces`.
    ///
    /// A cut leaves what is above the overlay, then what is below, then what is
    /// left of it and right (``OpacityRegion/subtracting(columns:rows:)``), and a
    /// later overlay meets only one of those: on the same row the piece to the
    /// right, on a later one the piece below. So the pieces above go in order,
    /// then the last piece below, then each row's gaps, the last row's first.
    /// Going through every piece for each overlay took their product: for a page of
    /// words over one claim, three times as long as laying the words one at a time.
    private static func appendPieces(
        of region: OpacityRegion, around onRow: [Int: [Range<Int>]], to pieces: inout [OpacityRegion]
    ) {
        let rows = region.offsetY..<(region.offsetY + region.height)
        let columns = region.offsetX..<(region.offsetX + region.width)
        func piece(_ itsColumns: Range<Int>, _ itsRows: Range<Int>) -> OpacityRegion {
            var piece = region
            (piece.offsetX, piece.width) = (itsColumns.lowerBound, itsColumns.count)
            (piece.offsetY, piece.height) = (itsRows.lowerBound, itsRows.count)
            return piece
        }
        var gaps: [OpacityRegion] = []
        // Where each cut row's gaps start in `gaps`.
        var starts: [Int] = []
        var below = rows.lowerBound
        for row in rows {
            guard let spans = onRow[row], !columns.isEmpty else { continue }
            var right = columns.lowerBound
            var isCut = false
            for span in spans where span.overlaps(columns) {
                if !isCut {
                    isCut = true
                    starts.append(gaps.count)
                    if below < row { pieces.append(piece(columns, below..<row)) }
                    below = row + 1
                }
                if right < span.lowerBound { gaps.append(piece(right..<span.lowerBound, row..<(row + 1))) }
                right = span.upperBound
            }
            if isCut, right < columns.upperBound { gaps.append(piece(right..<columns.upperBound, row..<(row + 1))) }
        }
        guard !starts.isEmpty else {
            pieces.append(region)
            return
        }
        if below < rows.upperBound { pieces.append(piece(columns, below..<rows.upperBound)) }
        var end = gaps.count
        for start in starts.reversed() {
            pieces += gaps[start..<end]
            end = start
        }
    }
}
