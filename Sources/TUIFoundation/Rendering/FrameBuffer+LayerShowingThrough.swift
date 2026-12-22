//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+LayerShowingThrough.swift
//
//  A layer laid over what is beneath it only where it draws: an `.overlay`, a
//  `ZStack`'s later child, the content in front of a `.background { }`, what a
//  view draws past its frame. In SwiftUI the space round a view's content — its
//  padding, the room a frame gives it, a `Spacer`, the gap between two words —
//  is clear, and what is beneath shows there (measured:
//  `Tools/SwiftUIProbes/*/overlaypad.out`, `zstackclear.out` and
//  `overlapclear.out`). A composite is opaque per cell, blanks included, so
//  those cells used to be blanked.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension FrameBuffer {
    /// ``compositedCarryingClaimsOverNothing(with:at:in:)``, with `layer` laid
    /// only where it draws (``drawnRuns()``): this buffer keeps its cells, the
    /// claims on them and the runs that play in them everywhere else.
    ///
    /// Each run of drawn cells is composited as a layer of its own, so what is
    /// true of a composite is true of each, and nothing of the layer reaches a
    /// cell it left clear. What the layer carries beside its cells is lifted
    /// once and whole: its floating layers, and its hit regions — a button is
    /// one target, the blanks in its label with it — with the click shields it
    /// files over this buffer's controls, which are already only where it
    /// draws.
    func composited(
        withDrawnCellsOf layer: Self, at position: (x: Int, y: Int), in composite: CompositeEnvironment
    ) -> Self {
        var result = self
        result.composite(drawnCellsOf: layer, at: position, in: composite)
        return result
    }

    /// ``composited(withDrawnCellsOf:at:in:)`` in place, for a canvas many
    /// layers are folded into. The canvas grows to hold the whole layer, the
    /// cells it leaves clear included, as ``composite(with:at:)`` grows it.
    package mutating func composite(
        drawnCellsOf layer: Self, at position: (x: Int, y: Int), in composite: CompositeEnvironment
    ) {
        let shielding = clickShielding(under: layer, at: position)
        lay(drawnCellsOf: layer, at: position) { $0.layResolvingClaims(with: $1, at: $2, in: composite) }
        fileClickShielding(shielding)
    }

    /// Lays `layer` over this buffer at `position` where it draws, a part of it
    /// at a time: `laying` composites one part, handed this buffer, the part and
    /// where it goes, by the caller's own rule for the claims on it. All of the
    /// layer at once where every cell of it is drawn. Cells with no claim to
    /// settle are laid here.
    package mutating func lay(
        drawnCellsOf layer: Self, at position: (x: Int, y: Int),
        laying: (inout Self, Self, (x: Int, y: Int)) -> Void
    ) {
        guard let runs = layer.drawnRuns() else {
            laying(&self, layer, position)
            return
        }
        grow(toHold: layer, at: position)
        var cells = layer
        cells.overlays = []
        cells.hitTestRegions = []
        if settlesNoClaims, cells.settlesNoClaims, cells.animatedCells.isEmpty {
            // Nothing to resolve: a row's runs are laid in one walk of it.
            self.composite(
                rowOverlays: cells.rowOverlays(of: runs, at: position),
                terminalForeground: { Self.reportedTerminalForegroundField })
        } else {
            let whole = OverlayLayer(offsetX: 0, offsetY: 0, content: cells, clampsToScreen: false, isOpaque: false)
            for block in Self.blocks(ofRuns: runs) {
                guard
                    let part = whole.cropped(
                        x: block.columns.lowerBound, y: block.rows.lowerBound,
                        width: block.columns.count, height: block.rows.count)
                else { continue }
                laying(&self, part.content, (x: position.x + part.offsetX, y: position.y + part.offsetY))
            }
        }
        appendOverlays(of: layer, shiftedByX: position.x, y: position.y)
        appendHitTestRegions(of: layer, shiftedByX: position.x, y: position.y)
    }

    /// Makes room for all of `layer` at `position`, blank where it is new.
    private mutating func grow(toHold layer: Self, at position: (x: Int, y: Int)) {
        let held = (width: max(width, position.x + layer.width), height: max(height, position.y + layer.height))
        guard held.width > width || held.height > height else { return }
        var canvas = FrameBuffer(emptyWithWidth: held.width, height: held.height)
        canvas.composite(with: self, at: (x: 0, y: 0))
        self = canvas
    }

    /// The runs of cells each line draws, left to right, or `nil` where every
    /// cell of every line is drawn: the usual badge, and any filled layer.
    ///
    /// A cell is drawn unless it shows nothing of its own
    /// (``String/columnsShowingNothing(width:)``, by which the layer's clicks
    /// are its own or its base's, too): a glyph, a blank on a field — the
    /// terminal's own, stated, among them — or one with a line through it. So
    /// is a cell an animated run repaints, whatever the line holds under it.
    func drawnRuns() -> [[Range<Int>]]? {
        var drawsEveryCell = true
        let runs = lines.indices.map { row -> [Range<Int>] in
            let line = lines[row]
            let width = knownWidth(ofRow: row, line: line)
            guard width > 0 else { return [] }
            // No space in it, and so no blank.
            guard line.utf8.contains(0x20) else { return [0..<width] }
            let clear = columnsLeftClear(onRow: row, width: width)
            guard clear.contains(true) else { return [0..<width] }
            drawsEveryCell = false
            var drawn: [Range<Int>] = []
            var start = 0
            while let first = clear[start...].firstIndex(of: false) {
                let end = clear[first...].firstIndex(of: true) ?? width
                drawn.append(first..<end)
                start = end
            }
            return drawn
        }
        return drawsEveryCell ? nil : runs
    }

    /// For each column of line `row`, whether the cell is one ``drawnRuns()``
    /// leaves out.
    ///
    /// - Parameters:
    ///   - row: The line, in this buffer's coordinates.
    ///   - width: How many columns to answer for, the buffer's by default.
    func columnsLeftClear(onRow row: Int, width: Int? = nil) -> [Bool] {
        var clear = lines[row].columnsShowingNothing(width: width ?? self.width)
        for run in animatedCells where run.offsetY == row {
            for column in (run.offsetX..<(run.offsetX + run.width)).clamped(to: clear.indices) { clear[column] = false }
        }
        return clear
    }

    /// Whether this buffer holds no claim, in a region or a run's own frames,
    /// that compositing it with another would have to resolve.
    private var settlesNoClaims: Bool {
        opacityRegions.isEmpty && !animatedCells.contains { $0.alpha?.isTranslucent == true }
    }

    /// `runs`, this buffer's drawn cells, as overlays of one row each, for a
    /// buffer this one lands on at `position`.
    private func rowOverlays(of runs: [[Range<Int>]], at position: (x: Int, y: Int)) -> [RowOverlay] {
        var overlays: [RowOverlay] = []
        for (row, drawn) in runs.enumerated() where !drawn.isEmpty {
            // The clear cells before each run, and the run.
            var widths: [Int] = []
            var end = 0
            for run in drawn {
                widths += [run.lowerBound - end, run.count]
                end = run.upperBound
            }
            let pieces = lines[row].ansiAwareSlices(runWidths: widths)
            for (index, run) in drawn.enumerated() {
                overlays.append(
                    RowOverlay(
                        row: position.y + row, column: position.x + run.lowerBound, line: pieces[index * 2 + 1],
                        width: run.count, opacityRegions: []))
            }
        }
        return overlays
    }
}

/// The box round the layers laid on a canvas so far. A layer clear of it has
/// nothing under it but the blank canvas, so its clear cells show the same
/// whether they are laid or not, and need not be looked for: most of a custom
/// layout's children, and a stack's first layer.
struct LaidLayers {
    private var columns = 0..<0
    private var rows = 0..<0

    /// Whether `layer`, at `position`, may land on one laid before it. It counts
    /// among them from here on.
    mutating func add(_ layer: FrameBuffer, at position: (x: Int, y: Int)) -> Bool {
        let itsColumns = position.x..<(position.x + max(0, layer.width))
        let itsRows = position.y..<(position.y + max(0, layer.height))
        guard !itsColumns.isEmpty, !itsRows.isEmpty else { return false }
        guard !columns.isEmpty, !rows.isEmpty else {
            (columns, rows) = (itsColumns, itsRows)
            return false
        }
        let lands = itsColumns.overlaps(columns) && itsRows.overlaps(rows)
        columns = min(columns.lowerBound, itsColumns.lowerBound)..<max(columns.upperBound, itsColumns.upperBound)
        rows = min(rows.lowerBound, itsRows.lowerBound)..<max(rows.upperBound, itsRows.upperBound)
        return lands
    }
}
