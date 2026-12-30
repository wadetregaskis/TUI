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
        lay(drawnCellsOf: layer, at: position, settlingIn: composite) {
            $0.layResolvingClaims(with: $1, at: $2, in: composite)
        }
        fileClickShielding(shielding)
    }

    /// Lays `layer` over this buffer at `position` where it draws, a part of it
    /// at a time: `laying` composites one part, handed this buffer, the part and
    /// where it goes, by the caller's own rule for the claims on it. All of the
    /// layer at once where every cell of it is drawn, or where nothing beneath
    /// could show through one that isn't. Cells with no claim to settle are laid here,
    /// and so is a layer with no claim of its own over claims it only has to settle,
    /// where `composite` says how ``settlingClaims(under:drawing:at:in:)`` does.
    package mutating func lay(
        drawnCellsOf layer: Self, at position: (x: Int, y: Int), settlingIn composite: CompositeEnvironment? = nil,
        laying: (inout Self, Self, (x: Int, y: Int)) -> Void
    ) {
        var cells = layer
        cells.overlays = []
        cells.hitTestRegions = []
        // Nothing to resolve: no cell of either holds a claim, which a clear cell
        // laid over one would settle or carry.
        let resolvesNothing = settlesNoClaims && cells.settlesNoClaims && cells.animatedCells.isEmpty
        guard let runs = layer.drawnRuns(over: resolvesNothing ? self : nil, at: position) else {
            laying(&self, layer, position)
            return
        }
        grow(toHold: layer, at: position)
        if resolvesNothing {
            // A row's runs are laid in one walk of it.
            self.composite(
                rowOverlays: cells.rowOverlays(of: runs, at: position),
                terminalForeground: { Self.reportedTerminalForegroundField })
        } else if let composite, cells.settlesNoClaims, cells.animatedCells.isEmpty {
            // The claims under every drawn cell at once, and a row's runs in one walk.
            // A block at a time, each word cut the layer and settled and split its row.
            let settled = settlingClaims(under: cells, drawing: runs, at: position, in: composite)
            self = settled.base
            self.composite(
                rowOverlays: cells.rowOverlays(of: runs, at: position),
                terminalForeground: { Self.reportedTerminalForegroundField })
            if !settled.kept.isEmpty { opacityRegions = settled.kept + opacityRegions }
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

    /// Whether anything on this line but a field would show in `columns` of what
    /// is laid over it, or in those of them `clear` marks, counted from the first:
    /// a composite keeps the field under a cell that names none, so without
    /// anything else beneath, a clear cell looks the same laid or left out.
    private func showsMoreThanFields(onRow row: Int, in columns: Range<Int>, where clear: [Bool]? = nil) -> Bool {
        guard lines.indices.contains(row) else { return false }
        if animatedCells.contains(where: { $0.offsetY == row }) { return true }
        if let told = lines[row].drawsMoreThanFields(in: columns, where: clear) { return told }
        guard let clear else { return true }
        let blank = lines[row].columnsDrawingNoGlyph(width: columns.upperBound)
        return columns.clamped(to: blank.indices).contains { clear[$0 - columns.lowerBound] && !blank[$0] }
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
    ///
    /// - Parameters:
    ///   - base: What this is to be laid over. A line that nothing would show
    ///     through there is taken as drawn in every cell.
    ///   - position: Where on `base`.
    func drawnRuns(over base: Self? = nil, at position: (x: Int, y: Int) = (0, 0)) -> [[Range<Int>]]? {
        var drawsEveryCell = true
        let runs = lines.indices.map { row -> [Range<Int>] in
            let line = lines[row]
            let width = knownWidth(ofRow: row, line: line)
            guard width > 0 else { return [] }
            // No space in it, and so no blank.
            guard line.utf8.contains(0x20) else { return [0..<width] }
            let columns = position.x..<(position.x + width)
            func isBare(where clear: [Bool]? = nil) -> Bool {
                guard let base else { return false }
                return !base.showsMoreThanFields(onRow: position.y + row, in: columns, where: clear)
            }
            // The first is cheaper to ask than which cells are clear.
            guard !isBare() else { return [0..<width] }
            let clear = columnsLeftClear(onRow: row, width: width)
            guard clear.contains(true), !isBare(where: clear) else { return [0..<width] }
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
            let line = lines[row]
            if let run = drawn.first, drawn.count == 1, run == 0..<knownWidth(ofRow: row, line: line) {
                overlays.append(
                    RowOverlay(
                        row: position.y + row, column: position.x, line: line, width: run.count, opacityRegions: []))
                continue
            }
            // The clear cells before each run, and the run.
            var widths: [Int] = []
            var end = 0
            for run in drawn {
                widths += [run.lowerBound - end, run.count]
                end = run.upperBound
            }
            let pieces = line.ansiAwareSlices(runWidths: widths)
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

extension String {
    /// Whether this line draws more than fields in `columns`, or in those of them
    /// `clear` marks, counted from the first: a glyph, or something that inks a
    /// blank cell. `nil` for a line it can't tell of at a glance, one with anything
    /// but ASCII and colours before it has an answer.
    fileprivate func drawsMoreThanFields(in columns: Range<Int>, where clear: [Bool]?) -> Bool? {
        unsafe withUTF8Buffer { bytes in
            var index = 0
            var column = 0
            var inksBlanks = false
            while column < columns.upperBound, index < bytes.count {
                let byte = unsafe bytes[index]
                switch byte {
                case 0x20...0x7E:
                    if byte != UInt8(ascii: " ") || inksBlanks, column >= columns.lowerBound,
                        clear?[column - columns.lowerBound] ?? true
                    {
                        return true
                    }
                    column += 1
                    index += 1
                case 0x1B:
                    guard index + 1 < bytes.count, unsafe bytes[index + 1] == UInt8(ascii: "[") else { return nil }
                    var end = index + 2
                    while end < bytes.count, unsafe bytes[end] != UInt8(ascii: "m") {
                        let current = unsafe bytes[end]
                        guard (current >= 0x30 && current <= 0x39) || current == 0x3B else { return nil }
                        end += 1
                    }
                    guard end < bytes.count else { return nil }
                    let body = unsafe UnsafeBufferPointer(rebasing: bytes[(index + 2)..<end])
                    guard let inks = unsafe Self.inksBlanks(inParameters: body, inking: inksBlanks) else { return nil }
                    inksBlanks = inks
                    index = end + 1
                default: return nil
                }
            }
            return false
        }
    }

    /// Whether a blank cell is inked after the plain `ESC[…m` parameter bytes,
    /// given whether one was before it; `nil` for a malformed extended colour
    /// or non-numeric parameter.
    private static func inksBlanks(inParameters body: UnsafeBufferPointer<UInt8>, inking: Bool) -> Bool? {
        var inking = inking
        var ok = true
        unsafe SGRState.forEachParameter(in: body) { parameter, _ in
            switch parameter {
            case .code(0):
                inking = false
            // Weight and slant, which a blank does not show, and colours.
            case .code(1...3), .code(22), .code(23), .code(30...37), .code(39...47), .code(49),
                .code(59), .code(90...97), .code(100...107):
                break
            case .colour(_, .some, _):
                break
            case .colour(_, nil, _), .text:
                ok = false
                return false
            // An underline, a strike, reverse video: until the next reset.
            case .code:
                inking = true
            }
            return true
        }
        return ok ? inking : nil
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
