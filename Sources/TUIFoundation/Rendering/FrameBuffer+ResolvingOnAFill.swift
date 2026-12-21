//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+ResolvingOnAFill.swift
//
//  A painter that puts a field under content it did not draw is the backdrop of
//  every fade inside that content, and the only place both are known: what the
//  content is, and what is right behind it. Carried further, a fade meets the
//  painter's field as if it were the faded layer's own, and fades it with
//  everything else toward whatever is behind the painter — the page, a sibling,
//  the terminal's own field — which is `.background` fading at the alpha of a
//  label drawn on it. `Opacity as composition.md` §96; the one painter that
//  always did this is `.listRowBackground` (§22), and a row that REVERSES is
//  another (§86.1).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

extension FrameBuffer {

    // See Documentation/Colour and styling/Opacity as composition.md §122.
    /// Whether anything on this buffer fades in a way whose answer depends on what
    /// is behind the faded cells: a layer's opacity below 1, or a cycle of one; a
    /// field's own alpha below 1; a blend mode, at any strength, which combines the
    /// cells with what is behind them; a run whose
    /// frames owe a translucent field.
    ///
    /// An ink's own alpha is not one. It is paint on the cell's own field, and the
    /// blend reads that field off the cell wherever it resolves, so it comes out the
    /// same at a painter as at the root — and a palette with a translucent ink puts a
    /// claim on every label it draws, which a painter that spent them would walk for
    /// nothing.
    package var hasFadeOnWhatIsBehind: Bool {
        Self.fadesOnWhatIsBehind(opacityRegions, runAlphas: animatedCells.lazy.map(\.alpha))
    }

    /// ``hasFadeOnWhatIsBehind`` asked of the claims and the runs' alphas a buffer would
    /// carry, before one is built to carry them.
    package static func fadesOnWhatIsBehind(
        _ regions: [OpacityRegion], runAlphas: some Sequence<AnimatedRunAlpha?>
    ) -> Bool {
        regions.contains { $0.opacity < 1 || $0.fieldOpacity < 1 || $0.cycle != nil || $0.blendMode != .normal }
            || runAlphas.contains { alpha in
                alpha?.perFrame.contains { $0.contains { $0.field < 1 } } == true
            }
    }

    // Profiled (remora, a focused window-sized Canvas): the focus tint resolving
    // a canvas's blank cells against each colour of its breath was 15.5% of the
    // main thread.
    /// This buffer — content an OPAQUE fill is about to be painted under — less the
    /// claims that fill answers by itself: a claim handing a cell's field back to
    /// what is behind it (its field at 0, its layer and its ink whole, as a blank
    /// cell of a canvas claims) on cells whose lines, `unpainted`, leave their field
    /// to the painter (`String.columnsLeavingFieldToPainter(width:)`).
    ///
    /// Painted, such a cell's field is the fill, and spent against the fill it is
    /// the fill again, its glyph and ink untouched. Left on, a claim of that kind
    /// over a large view had the resolution rebuild every row it covers, and a
    /// breathing fill rebuild them for every colour of its breath, to draw what the
    /// painting already drew. A claim over a run's cells is kept: the run's other
    /// frames are not the lines.
    ///
    /// - Parameters:
    ///   - unpainted: The content's lines, squared off to the fill.
    ///   - leftToPainter: A row's cells that leave their field to the painter, from
    ///     its index and its line in `unpainted`, for a caller that keeps them;
    ///     `nil` works them out.
    /// - Returns: The buffer, its claims fewer by those.
    package func droppingClaimsAnOpaqueFillAnswers(
        unpainted: [String], leftToPainter columnsLeft: ((Int, String) -> [Bool])? = nil
    ) -> Self {
        func handsBackItsField(_ claim: OpacityRegion) -> Bool {
            claim.fieldOpacity == 0 && claim.opacity == 1 && claim.inkOpacity == 1 && claim.blendMode == .normal
                && claim.cycle == nil && claim.fieldUnderContent == nil && !claim.frosts && !claim.blendsInLinearLight
        }
        guard opacityRegions.contains(where: handsBackItsField) else { return self }
        var leftToPainter: [Int: [Bool]] = [:]
        func leavesFieldToPainter(column: Int, row: Int) -> Bool {
            guard unpainted.indices.contains(row) else { return false }
            let columns: [Bool]
            if let known = leftToPainter[row] {
                columns = known
            } else {
                columns =
                    columnsLeft?(row, unpainted[row]) ?? unpainted[row].columnsLeavingFieldToPainter(width: width)
                leftToPainter[row] = columns
            }
            return columns.indices.contains(column) && columns[column]
        }
        func coversARun(_ claim: OpacityRegion) -> Bool {
            animatedCells.contains { run in
                claim.spans(row: run.offsetY) && run.offsetX < claim.offsetX + claim.width
                    && claim.offsetX < run.offsetX + run.width
            }
        }
        var result = self
        result.opacityRegions.removeAll { claim in
            guard handsBackItsField(claim), !coversARun(claim) else { return false }
            for row in claim.offsetY..<(claim.offsetY + claim.height) {
                for column in claim.offsetX..<(claim.offsetX + claim.width)
                where !leavesFieldToPainter(column: column, row: row) {
                    return false
                }
            }
            return true
        }
        return result
    }

    // Profiled (Stress app-shapes/pixel-timeline-scroll, 200 × 50, release):
    // resolving a page-filling canvas's blank cells at the root, every row of it
    // on a frame whose every row changed, was 37.5% of the frame.
    /// This buffer — the whole screen, about to be written — with its opacity
    /// resolved against `surface`, as
    /// ``resolvingOpacity(surface:palette:images:reusing:)`` resolves it, less the
    /// claims the writer answers by itself.
    ///
    /// The writer is the page's persistent fill: it puts `surface` under every
    /// line, and back after every reset in it, as a painter's fill does. So a
    /// claim handing a cell's field back to what is behind it, on a cell that
    /// leaves its field to that fill, is answered as an opaque fill answers it
    /// (``droppingClaimsAnOpaqueFillAnswers(unpainted:)``): resolved, the cell
    /// states `surface`, and left, the writer paints it there.
    ///
    /// - Parameters:
    ///   - surface: The page's colour, which the writer fills under the lines.
    ///   - palette: Resolves `surface` and SGR 39.
    ///   - images: The pictures the app has put in the terminal.
    ///   - rows: What this screen's previous resolutions made of each row, and
    ///     which of each row's cells leave their field to the page.
    /// - Returns: A buffer with no opacity regions, ready to write.
    package func resolvingOpacityUnderThePage(
        surface: Color, palette: any Palette, images: TerminalImageStore?, reusing rows: OpacityRowReuse?
    ) -> Self {
        let answered =
            !opacityRegions.isEmpty && surface.resolve(with: palette).isOpaque
            ? droppingClaimsAnOpaqueFillAnswers(
                unpainted: lines,
                leftToPainter: rows.map { rows in
                    { [width] row, line in rows.columnsLeavingFieldToPage(row: row, line: line, width: width) }
                })
            : self
        return answered.resolvingOpacity(surface: surface, palette: palette, images: images, reusing: rows)
    }

    // "Opacity as composition" §95 (a stated 49), §22 (a translucent fill is no
    // backdrop yet), §122 (a blend mode spent against the fill).
    /// This buffer — content a painter has just painted an OPAQUE field under,
    /// every cell of it and every run's ground, as it paints — with its opacity
    /// spent against that field, and its regions cleared, where anything in it
    /// fades toward what is behind it (``hasFadeOnWhatIsBehind``); otherwise the
    /// buffer as it is, its claims travelling on.
    ///
    /// Painted first, so the blend reads each cell as the painter left it: a cell
    /// the content left bare is on the fill, one the content gave a field of its
    /// own is on that, a stated 49 the painter let through is the terminal's own,
    /// and a reversed cell's unstated side is the fill the 7 exchanges.
    /// Then each fades toward the fill under it, which is what is behind the fade.
    ///
    /// Only for an opaque fill. A translucent one is not a backdrop yet: the
    /// content's fades travel up with the fill's own claim and resolve with it.
    ///
    /// A blend mode is spent here too, against the fill: the fill is the
    /// destination, and where its field shows under a blended cell — a cell whose
    /// field the painting changed from `unpainted` — that field is the painter's, said
    /// with a claim on it (``FieldUnderContent/shown``), so the resolution takes it off
    /// the content's cell and lays it underneath. The content's glyph is blended into
    /// the fill, a field the content states is blended into it, and the fill itself is
    /// not blended. Read as the content's own, the fill was blended with the fill, or,
    /// over an empty destination, with nothing.
    ///
    /// - Parameters:
    ///   - fill: The painter's field alone — spaces painted exactly as the content
    ///     was — where it differs from cell to cell (a ramp), or `nil` where it is
    ///     `surface` under every cell. Asked for only when there is a fade to spend.
    ///   - unpainted: The content's lines before the painter painted them, read only
    ///     where a blend mode is to be spent.
    ///   - surface: The fill's colour, or for a ramp the ambient background.
    ///   - palette: Resolves the surface and SGR 39.
    ///   - buildingRuns: `false` for a caller that keeps only the LINES — a breathing
    ///     row spending its content against a colour of its breath that the frame
    ///     being drawn does not show — so every run is left out rather than faded and
    ///     thrown away (``resolvingOpacity(over:at:surface:palette:statingTheSurface:buildingRuns:)``).
    /// - Returns: The buffer, spent, or as it was.
    package func resolvingOpacity(
        onOpaqueFill fill: () -> FrameBuffer?, unpainted: [String], surface: Color, palette: any Palette,
        buildingRuns: Bool = true
    ) -> Self {
        // Nothing asking what is behind it — nearly every painter, nearly every
        // frame, and every label of a palette with a translucent ink — and nothing
        // built.
        guard hasFadeOnWhatIsBehind else { return self }
        var content = self
        // A whole region is the identity over an opaque fill: painted, every cell
        // states a field, and at full strength a cell with a field of its own is the
        // source outright (§9.7). Dropped rather than walked, which is what the
        // resolution does of its own accord only where there is nothing behind.
        content.opacityRegions.removeAll { !$0.isTranslucent && $0.cycle == nil }
        // The terminal's own field as a fill is the terminal's page: `Color.default`
        // never measures, and the page, once reported, does (§80).
        var backdrop = surface
        if case .terminalDefault = surface.value { backdrop = .terminalBackground }
        var destination = fill() ?? Self()
        // A mode combines with what is behind it, which is the fill; a painter's own
        // mode claim (a blended fill further in) already says which field is whose.
        let modes = content.opacityRegions.filter { $0.blendMode != .normal && $0.fieldUnderContent == nil }
        if !modes.isEmpty {
            if destination.isEmpty {
                // A flat fill: built only here, where something blends with it.
                let blank = String.spaces(width).withPersistentBackground(backdrop) + ANSIRenderer.reset
                destination = Self(lines: lines.map { _ in blank })
            }
            // Last: the painters' claims are read from the innermost out, and this
            // painter is the outermost.
            content.opacityRegions += claimingFieldShown(under: modes, unpainted: unpainted)
        }
        return content.resolvingOpacity(
            over: destination, at: (x: 0, y: 0), surface: backdrop, palette: palette, statingTheSurface: true,
            fillingStatedTerminalField: false, buildingRuns: buildingRuns)
    }

    /// A full-strength claim on the painter's field (``FieldUnderContent/shown``) over
    /// each cell of `modes` where that field shows: where the painting changed the
    /// field the content's line had, in `unpainted`, which a field the content states
    /// itself — a stated 49 the painter let through included — keeps.
    private func claimingFieldShown(under modes: [OpacityRegion], unpainted: [String]) -> [OpacityRegion] {
        var painted: [Int: [Bool]] = [:]
        func paintersField(_ row: Int, _ column: Int) -> Bool {
            let read: [Bool]
            if let known = painted[row] {
                read = known
            } else {
                let after = lines.indices.contains(row) ? lines[row].columnsBackgroundEscapes(width: width) : []
                let before =
                    unpainted.indices.contains(row) ? unpainted[row].columnsBackgroundEscapes(width: width) : []
                read = after.indices.map { !before.indices.contains($0) || after[$0] != before[$0] }
                painted[row] = read
            }
            return read.indices.contains(column) && read[column]
        }
        var claims: [OpacityRegion] = []
        for mode in modes {
            for (piece, shown) in Self.cutting(mode, by: paintersField) where shown {
                var claim = OpacityRegion(
                    offsetX: piece.offsetX, offsetY: piece.offsetY, width: piece.width, height: piece.height,
                    opacity: 1)
                claim.fieldUnderContent = .shown
                claims.append(claim)
            }
        }
        return claims
    }

    // See Documentation/Colour and styling/Opacity as composition.md §85, §86.1 and §101.
    /// This buffer — content a painter has just drawn in REVERSE VIDEO, its lines
    /// and its runs' grounds, restating `ESC[7;<ink>;<field>m` after every reset as
    /// it paints — with its opacity spent against the reversal, where anything in it
    /// fades toward what is behind it; otherwise the buffer as it is.
    ///
    /// A reversal is a painter as a fill is: the row it draws is behind every fade
    /// inside it. Its field is its INK, which is what the reversal shows under a
    /// cell that states nothing, so that is the backdrop. Spent AFTER the painting,
    /// over the finished lines, where the reversal is already in force under every
    /// cell: the blend reads each cell as the row draws it, exchanged (rule 6), and
    /// spells its answer in the exchanged colours, the 7 only where they have no
    /// spelling without it. A painter that restated its reversal over the spent
    /// span afterwards would reverse those cells a second time, so this is the last
    /// thing the painter does to them.
    ///
    /// The runs it blends drop their ground, as every blended run does: the tick
    /// then restates no reversal over frames that already carry theirs.
    ///
    /// - Parameters:
    ///   - ink: The reversal's ink — the colour it shows as its field.
    ///   - palette: Resolves SGR 39 and the terminal's own colours.
    /// - Returns: The buffer, spent, or as it was.
    package func resolvingOpacity(onReversal ink: Color, palette: any Palette) -> Self {
        guard hasFadeOnWhatIsBehind else { return self }
        var content = self
        content.opacityRegions.removeAll { !$0.isTranslucent && $0.cycle == nil }
        // `Color.default` as an ink is the terminal's own foreground.
        var backdrop = ink
        if case .terminalDefault = ink.value { backdrop = .terminalForeground }
        return content.resolvingOpacity(over: Self(), surface: backdrop, palette: palette)
    }
}
