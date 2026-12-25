//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityBlend.swift
//
//  The cell arithmetic under `resolvingOpacity`: a rendered row taken apart
//  into per-column cells, one cell blended at a time, and the result re-emitted
//  as a self-contained span. The RULES — which glyph draws, what "behind"
//  means, what a yielded cell keeps — are documented at `OpacityResolution.swift`
//  and in `Documentation/Colour and styling/Opacity as composition.md` §10.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

// MARK: - The span

extension FrameBuffer {

    /// One cell of a rendered row, taken apart far enough to blend it.
    ///
    /// `style` carries everything SGR says that is NOT colour — bold, dim,
    /// underline, inverse — so a faded bold label stays bold. The two colours
    /// are pulled out separately because they are the only part the blend
    /// touches, and `SGRState` deliberately keeps them as parameter lists
    /// rather than as `Color`s (it lives a module below `Color`).
    struct RowCell {
        var character: Character
        var style: SGRState
        var foreground: Color?
        var background: Color?
        /// Whether the line had reverse video (SGR 7) in force on this cell.
        ///
        /// Not the 7 itself: `cells(in:through:defaultForeground:surface:)` has
        /// already exchanged the two colours above and dropped the attribute from
        /// `style`, so every blend rule reads what the cell displays. This is the
        /// only trace of it, kept for the one question the exchange cannot answer:
        /// whether the blended answer needs the 7 back to be spelled at all
        /// (``spelledWithReverseWhereNeeded(_:)``).
        var isReversed = false
        // Until 2026-09-24 such a cell read as no `background`; see Opacity as composition §95.
        /// Whether the line STATES the terminal's own field here — an `ESC[49m`
        /// still in force, not yet undone by a reset or a colour — rather than
        /// naming none.
        ///
        /// Such a cell's `background` is ``Color/terminalBackground``, and its
        /// `style` says 49: a field of its own, which on a page with an RGB is not
        /// the page (a row opens on the page, and 49 puts the terminal's own in its
        /// place). Read as no `background`, it would be the same cell to the blend
        /// as one naming none, so a fade would let what was behind it show at every
        /// alpha, and passed through it would be spelled however was shortest, a
        /// reset included. What this flag still answers is
        /// where a run's frame takes the field from, because the painters around a
        /// run disagree about a stated 49 (`blendedSpan`'s `fieldsFrom` and
        /// `fieldsUnderStatedDefault`).
        var statesTerminalField = false
        /// Whether the line says nothing about the background SLOT here — no
        /// colour, no `ESC[49m` — since its last reset.
        ///
        /// For a run's frame, whose unsaid field the painters around it supply
        /// (`blendedSpan`'s `fieldsFrom`). Not `background == nil`: a reversed cell
        /// shows that slot as its ink, which the exchange has already filled in with
        /// the terminal's page where it was unsaid, so only this can tell a reversed
        /// glyph with no field of its own from one on the page.
        var leavesFieldUnsaid = false
    }

    /// What one cell's three channels are worth, resolved from the region
    /// covering it.
    ///
    /// Three numbers rather than one because a layer's opacity and a colour's
    /// are different claims — see ``OpacityRegion/inkOpacity``. `layer` decides
    /// the glyph contest; `ink` and `field` only scale their own channel, and
    /// each multiplies the layer's on the way in.
    struct CellAlpha {
        var layer: Double
        var ink: Double
        var field: Double

        // "Opacity as composition" §105.
        /// The translucent fields painters put under the content here, the TOPMOST
        /// first — empty for every cell no such field is under. The three numbers
        /// above are the content's alone: a painter's field is below the content,
        /// and composited before it (`OpacityRegion.fieldUnderContent`).
        var painterFields: [PainterField] = []

        /// How the layer's colours combine with what is behind (``View/blendMode(_:)``):
        /// the first covering claim's that names one.
        var mode: BlendMode = .normal

        // "Opacity as composition" §111.
        /// Whether a material's translucent field covers the cell, which drops
        /// the glyph behind it (``OpacityRegion/frosts``): any covering
        /// claim's.
        var frosts = false

        /// The field behind the cell where its frost averages — its box's
        /// average colour (``FrostFields``), filled in by the resolution once
        /// the alphas are folded — or `nil`, where the frost keeps the field
        /// behind as it is.
        var frostField: Color?

        /// Whether the cell's colours mix in linear light
        /// (``OpacityRegion/blendsInLinearLight``): the innermost covering
        /// claim's, as for ``mode``.
        var linearLight = false

        /// Whether a repeating fade's claim covers the cell (``OpacityRegion/cycle``):
        /// any covering claim's. A picture there is copied at one of
        /// `DerivedImages.limit` levels (`FrameBuffer.pictureFraction(_:in:)`), so
        /// every phase of the cycle fits the copies the store keeps of it.
        var cycles = false

        init(layer: Double, ink: Double = 1, field: Double = 1, mode: BlendMode = .normal) {
            self.layer = layer
            self.ink = ink
            self.field = field
            self.mode = mode
        }

        /// The layer-only spelling, for a caller that has one number.
        static func layer(_ value: Double) -> Self { Self(layer: value) }
    }

    /// A painter's translucent field under a cell's content, and what its claim lets
    /// through of it.
    struct PainterField {
        /// The field's colour, or `nil` where it is the field the cell SHOWS — the
        /// content left it to the painter, and the line spells it there.
        var colour: Color?
        /// The claim's layer alpha: whatever fades enclose the painter.
        var layer: Double
        /// The field's own alpha.
        var field: Double
        /// How the field combines with what is behind it (``ShapeStyle/blendMode(_:)``).
        var mode: BlendMode = .normal
        /// Whether the field mixes in linear light (``CellAlpha/linearLight``).
        var linearLight = false
    }

    /// `colour` at `coverage` over `behind`, mixed in the space `alpha` names:
    /// ``Color/opacity(_:over:)``'s encoded sRGB, or
    /// ``Color/compositing(_:over:)``'s linear light inside a
    /// `drawingGroup(colorMode: .linear)`. The colour's own alpha is coverage
    /// either way, as `opacity(_:over:)` reads it.
    static func mixing(_ colour: Color, _ coverage: Double, over behind: Color, in alpha: CellAlpha) -> Color {
        guard alpha.linearLight else { return colour.opacity(coverage, over: behind) }
        return colour.compositing(Double(colour.alpha) / 255 * coverage, over: behind)
    }

    /// The blended replacement for `columns` of `source`, as a self-contained
    /// string that starts and ends at the terminal's default state.
    ///
    /// `alpha` returns `nil` for a column no region covers, which passes the
    /// source cell through untouched — a row can be covered in part, and a span
    /// that runs from the leftmost to the rightmost covered column is one
    /// splice instead of one per region.
    ///
    /// `fieldsFrom` and `fieldsUnderStatedDefault` are for a source that is a run's
    /// FRAME: the fields its containers painted under a cell the frame states no
    /// field for, and under one it puts on the terminal's own by stating `ESC[49m`
    /// — a run's two records (`AnimatedCellRun.ground`,
    /// `AnimatedCellRun.groundUnderStatedDefault`), which the splice draws those
    /// cells over, so each is blended as the cell the splice will show. And
    /// `drawnLine`, the line the render drew with the run's drawn frame in it, which
    /// spells the field a painter's claim says the cell SHOWS.
    ///
    /// `destinationCells` is `destination` already taken apart through
    /// `columns.upperBound + destinationShift`, by a caller that had to anyway — a
    /// material's frost reads the rows behind it to average them.
    static func blendedSpan(
        source: String,
        destination: String,
        columns: Range<Int>,
        destinationShift: Int,
        fieldsFrom: String? = nil,
        fieldsUnderStatedDefault: String? = nil,
        drawnLine: String? = nil,
        destinationCells: ArraySlice<RowCell?>? = nil,
        sharing apart: RowTakenApart? = nil,
        alpha: (Int) -> CellAlpha?,
        surface: Color,
        defaultForeground: Color,
        statingTheSurface: Bool = true,
        fillingStatedTerminalField: Bool = false,
        images: TerminalImageStore? = nil
    ) -> String {
        // Pinned rather than clamped: the span is documented as already trimmed to
        // the source's own coordinates, and the walk below indexes `sourceCells` by
        // absolute column with no bounds test — a negative start is `sourceCells[-1]`
        // and aborts. Clamping here instead would silently draw the frame's leading
        // cells at the wrong columns, which is how it went unnoticed; the caller is
        // the only place that knows which cells to drop.
        assert(
            columns.lowerBound >= 0,
            "blendedSpan's span starts left of the source's first column "
                + "(\(columns)): trim it at the caller, which knows what to cut")
        // Taken apart already where one row is blended at each step of a fade (``RowTakenApart``).
        let sourceCells = sourceCells(
            in: source, through: columns.upperBound, sharing: apart,
            defaultForeground: defaultForeground, surface: surface)
        // The row a run's frame is spliced INTO, when the source is a frame:
        // a frame cell stating no background wears that row's, exactly as the
        // splice will give it, so it is blended as the cell it replaces.
        let fieldCells = fieldsFrom.map {
            cells(in: $0, through: columns.upperBound, defaultForeground: defaultForeground, surface: surface)
        }
        // And under a cell the frame states the terminal's own field for, what the
        // painters made of THAT: nothing where they let the 49 through, their field
        // where they read it as none. Nothing painted, nothing recorded: the
        // terminal's own.
        let statedDefaultFieldCells = fieldsUnderStatedDefault.map {
            cells(in: $0, through: columns.upperBound, defaultForeground: defaultForeground, surface: surface)
        }
        // And here, or where a frost's averages read the same row this far
        // (``FrostFields/destinationCells(row:through:)``).
        let behindCells =
            destinationCells
            ?? Self.destinationCells(
                in: destination, through: columns.upperBound + destinationShift, sharing: apart,
                defaultForeground: defaultForeground, surface: surface)
        // The drawn line's cells, read the first time a painter's claim under a
        // frame's cell says it is about the field the line shows there.
        var drawnCells: [RowCell?]?

        var span = ""
        var emitted = SGRState()
        var column = columns.lowerBound
        var lastSourceCell: RowCell?
        while column < columns.upperBound {
            // A nil column is the continuation of a wide source character —
            // but the walk advances by what it EMITS, so reaching one means
            // the character did NOT claim it: the glyph yielded its contest
            // (or the region is at zero) and a narrow replacement took only
            // its start column. The continuation must then yield on its own —
            // skipping it left the span a column short per yielded character,
            // and the splice then replaced too few columns and let unfaded
            // source glyphs through. It yields as a space wearing the
            // character's own styling, so the blend's ordinary rules apply.
            var cell =
                sourceCells[column]
                ?? RowCell(
                    character: " ", style: lastSourceCell?.style ?? SGRState(),
                    foreground: lastSourceCell?.foreground,
                    background: lastSourceCell?.background,
                    isReversed: lastSourceCell?.isReversed ?? false,
                    // The character's whole field, including whether it states
                    // the terminal's own: a wide glyph's second column read the
                    // ground where the first read the record under a stated 49.
                    statesTerminalField: lastSourceCell?.statesTerminalField ?? false,
                    // With no character of the source before it — a frame that has
                    // drawn nothing yet, narrower than its run — the blank has said
                    // nothing about its field, and the splice draws it over the
                    // ground: the ground's to fill. Taken as naming none, it took the
                    // surface, and the faded frame put the page where the line has
                    // the painter's field.
                    leavesFieldUnsaid: lastSourceCell?.leavesFieldUnsaid ?? true)
            if sourceCells[column] != nil { lastSourceCell = cell }
            let (painted, statesTheTerminals) = Self.takingRecordedField(
                &cell, underStatedDefault: statedDefaultFieldCells?[column], ground: fieldCells?[column])
            // Bounds-checked rather than trusted: a negative shift is legal —
            // `composited` accepts one — and would index before the start.
            let behindColumn = column + destinationShift
            var behind =
                behindCells.indices.contains(behindColumn) ? behindCells[behindColumn] : nil
            var coverage = alpha(column)
            // Under a material's field what is behind shows as its field alone,
            // its glyph dropped — the field its box averaged, where the frost
            // averages (§111): one flag test a covered cell.
            if let frosting = coverage, frosting.frosts {
                behind = frosting.frostField.map(Self.frosted(field:)) ?? behind.map(Self.frosted)
            }
            // A compositor reads a layer's stated 49 as naming no field, and fills it
            // with the field under its column (`String.paintedOver(background:)`): the
            // cell unfaded shows the base's field wherever the base has one. Faded, it
            // is the same cell, and is blended as that field, which it is at every
            // alpha. Read as the terminal's own, it was mixed with the terminal's page
            // once the terminal had reported one — a label on `Color.default` faded in
            // a `ZStack` over red came out between the two, and at one it was on the
            // red (`Opacity as composition` §95). Over a base with no field of its own
            // it stays the terminal's, as it does unfaded. Over a REVERSED one the
            // composite fills it with the field the reversal shows, its ink, which is
            // what `behind` holds as its field (`cells(in:)` exchanges the two): left
            // the terminal's own there, a label on `Color.default` faded just under one
            // over inverted text was a hole the colour of the reported page in the
            // middle of the block, where unfaded it is on the block.
            if fillingStatedTerminalField, statesTheTerminals, coverage != nil, let behind,
                let field = behind.background
            {
                Self.fill(&cell, with: field)
                cell.statesTerminalField = false
            }
            // A frame is not the line its painters' claims were cut to: one frame
            // leaves a cell's field to the innermost painter where the drawn one
            // stated its own, or the other way round (a block caret's two frames).
            // So each frame says which, of the painter's field under it: the one it
            // shows where its cell took that painter's colour from the records, and
            // beneath its own, in that colour, where it shows another (§105).
            //
            // The records hold the painter's colour only where no painter inside it
            // reached the cell first: an OPAQUE painter between them (a `.background`,
            // a `.listRowBackground`) puts its own colour in the ground, and a bare
            // cell shows that colour over the translucent field, as the line's cell
            // does, whose claim names the translucent colour beneath it. And a stated
            // 49 an opaque persistent painter lets through is filled by the
            // translucent painter itself where it composites, so there the frame's
            // cell shows the translucent field while the ground holds the opaque one.
            // So a cell shows the painter's field only where the colour it took is
            // the painter's: the one its claim names, or, where the claim is about
            // the field the line's cell SHOWS, the one the drawn line spells there.
            // Taken for the painter's wherever a cell took the ground, the bare cells
            // of a run inside the opaque painter replayed on it mixed at the
            // translucent alpha; and taken for it only where a cell took the ground,
            // the frame stating 49 inside a `.background` inside a translucent
            // `.listRowBackground` replayed on the colour's opaque spelling.
            if fieldsFrom != nil, let adjusted = coverage, !adjusted.painterFields.isEmpty {
                coverage = Self.placingInnermostPainter(
                    adjusted, under: cell, painted: painted, ground: fieldCells?[column]
                ) {
                    if drawnCells == nil {
                        drawnCells = drawnLine.map {
                            cells(in: $0, through: columns.upperBound, defaultForeground: defaultForeground, surface: surface)
                        } ?? []
                    }
                    return drawnCells?.indices.contains(column) == true ? drawnCells?[column] : nil
                }
            }
            var blended = blend(
                source: cell, destination: behind, alpha: coverage,
                surface: surface, defaultForeground: defaultForeground)
            // A change the display cannot represent is not drawn as a change.
            // See `settled(_:replacing:)`.
            if coverage != nil {
                // Against what the destination SHOWS, not what it names: a
                // cell with no background of its own is not transparent to the
                // terminal, it is the surface — which is the whole reason the
                // arithmetic above reads it that way too. Comparing against
                // `nil` skipped exactly the cells the fault was reported on.
                let foreground = Self.settled(
                    blended.foreground, replacing: behind?.foreground ?? defaultForeground)
                let background = Self.settled(
                    blended.background, replacing: behind?.background ?? surface)
                if foreground != blended.foreground || background != blended.background {
                    blended.foreground = foreground
                    blended.background = background
                    blended.style =
                        blended.style
                        .settingForeground(foreground)
                        .settingBackground(background)
                }
            }
            // Inside a span, "no background" cannot be left unsaid. SGR 49 is
            // the TERMINAL's default — white on a light profile — and a span is
            // spliced into a row that opened with the PAGE's, so a cell emitted
            // as 49 stops inheriting the row and shows the terminal instead.
            // The arithmetic above already reads a missing background as
            // `surface` (that is what `behind` is); the answer has to say so
            // too. Reported as the spaces of a faded label punching white cells
            // through the band underneath it.
            //
            // Only for columns a region actually covers: an uncovered column
            // passes the source through, and the source is part of a row that
            // has not been taken apart. (A stated 49 among them is spelled 49,
            // the parse having put it in the cell's style: re-emitted as the
            // shortest change, it could come out as a reset, which puts the
            // row's page back in its place.)
            //
            // Stated only where the caller says the row is what shows: a compositor
            // inside the tree leaves it unsaid, since what is behind a cell its base
            // shows no field for is whatever is behind the compositor, which is not
            // known there (`resolvingOpacity(over:at:surface:palette:statingTheSurface:buildingRuns:)`).
            if statingTheSurface, coverage != nil, blended.background == nil {
                blended.background = surface
                blended.style = blended.style.settingBackground(surface)
            }
            // A picture behind: its cells name an image the terminal holds, and the
            // blend above read the image's id as a colour. They draw a copy of the
            // picture with this layer already applied (`Terminal graphics
            // protocols.md` §14). Read from the cell as it was, not the frost's
            // stand-in for it.
            blended = picture(cell, over: behindCells, at: behindColumn, alpha: coverage, surface: surface, ink: defaultForeground, images: images) ?? blended
            // A revealed DESTINATION character can be wide, and the walk
            // advances by what it emits: a two-column character from a
            // one-column decision would swallow the next source column's own
            // answer — a cell the region might not even cover. Emitting it
            // whole is safe only when the source's character here has the
            // same footprint (those continuation columns were already
            // nobody's decision) and the footprint fits inside the span.
            // Anywhere else one column of the destination's FIELD stands in:
            // half a glyph cannot be drawn, and the field is what the cell
            // shows wherever its glyph cannot be.
            let width = max(1, blended.character.terminalWidth)
            if width > 1, blended.character != cell.character,
                width != max(1, cell.character.terminalWidth)
                    || column + width > columns.upperBound
            {
                blended.character = " "
            }
            // Only where a reversed cell reached this column, on either side: a fill
            // merely stated as the terminal's foreground is spelled here as it is
            // outside a composite, so the two never disagree.
            if cell.isReversed || behind?.isReversed == true {
                blended = Self.spelledWithReverseWhereNeeded(blended)
            }
            // The span goes into a row the writer has yet to finish, which puts
            // the field around it back after every reset: a cell that names no
            // field after one that did — one the span passes over, which a reset
            // had put on that field — is spelled from a reset. As the shortest
            // change, `ESC[49m` wherever only the field and the ink moved, it
            // took the terminal's own field (`Opacity as composition` §94).
            span += blended.style.rendered(changingFrom: emitted, resetRestoresAField: true)
            span.append(blended.character)
            emitted = blended.style
            column += max(1, blended.character.terminalWidth)
        }
        // Close the span rather than leaving its styling open: `splicing`
        // restores the line's own state where the span ends, and an open
        // background would otherwise reach the cell after it.
        span += SGRState().rendered(changingFrom: emitted)
        return span
    }

    // "Opacity as composition" §95.
    /// `cell` — a cell of a run's frame — given the field its records say it is drawn
    /// on: a stated 49 whatever the painters made of one — the terminal's own where
    /// they let it through, which is what the cell already says, and their field where
    /// they filled it — and a bare cell what they painted. A cell of a line, which has
    /// no records, as it is.
    ///
    /// In the background SLOT, both, and a reversed cell shows that slot as its ink:
    /// its field is its foreground, which no painter touches. The record's own
    /// slot likewise: in a row that reverses — which the frame is drawn in, reversed,
    /// by `restatingGroundStyle` — the field the painters left under a cell is in the
    /// record's background slot, which the record, reversed too, shows as its ink.
    ///
    /// A stated 49 a painter FILLED — a compositor, which reads it as no field — took
    /// that painter's colour, as a bare cell takes the ground's. Taken as a field of the
    /// frame's own, a spinner's frame stating 49 inside a translucent
    /// `.listRowBackground` replayed on the fill's opaque spelling, where a render drew
    /// it on the fill at its alpha.
    ///
    /// - Returns: The painter's colour the cell's field now is — the ground's, or the
    ///   one a compositor filled its stated 49 with — `nil` where the field is the
    ///   cell's own; and whether the field it shows is the terminal's own, stated — by
    ///   the cell, or by the painters where it takes theirs; never under a reversal,
    ///   whose 49 is in the slot it shows as ink.
    private static func takingRecordedField(
        _ cell: inout RowCell, underStatedDefault statedDefault: RowCell?, ground: RowCell?
    ) -> (painted: Color?, statesTheTerminals: Bool) {
        if cell.statesTerminalField, let record = statedDefault, let field = fieldSlot(record) {
            fill(&cell, with: field)
            return (
                record.statesTerminalField ? nil : field,
                !cell.isReversed && record.statesTerminalField && !record.isReversed
            )
        }
        if cell.leavesFieldUnsaid, let record = ground, let field = fieldSlot(record) {
            fill(&cell, with: field)
            return (field, !cell.isReversed && record.statesTerminalField && !record.isReversed)
        }
        return (nil, cell.statesTerminalField && !cell.isReversed)
    }

    /// `alpha` with its innermost painter's field said as the place `cell` — a run's
    /// frame's cell, its field `painted` from the records where it took a painter's —
    /// shows of it: the field the cell shows where the colour it took is the
    /// painter's, and beneath the cell's own field, in that colour, anywhere else.
    /// The painter's colour is the one its claim names, or, where the claim is about
    /// the field the line's cell SHOWS, the one the `drawn` line's cell spells there,
    /// or failing that the `ground`'s. Where there is none, the painter's field goes.
    private static func placingInnermostPainter(
        _ alpha: CellAlpha, under cell: RowCell, painted: Color?, ground: RowCell?, drawn: () -> RowCell?
    ) -> CellAlpha {
        var placed = alpha
        let painter =
            alpha.painterFields[0].colour
            ?? drawn().flatMap { $0.isReversed ? nil : $0.background } ?? ground.flatMap(fieldSlot)
        if let painted, painted == painter, !cell.isReversed {
            placed.painterFields[0].colour = nil
        } else if let painter {
            placed.painterFields[0].colour = painter
        } else {
            placed.painterFields.removeFirst()
        }
        return placed
    }

    /// What `record` — a cell of one of a run's records — has in its background
    /// SLOT: its field, or, reversed, its ink. `nil` where it says nothing there.
    private static func fieldSlot(_ record: RowCell) -> Color? {
        guard !record.leavesFieldUnsaid else { return nil }
        return record.isReversed ? record.foreground : record.background
    }

    /// `cell` with `field` in its background SLOT, which a reversed cell shows as
    /// its ink.
    private static func fill(_ cell: inout RowCell, with field: Color) {
        if cell.isReversed {
            cell.foreground = field
            cell.style = cell.style.settingForeground(field)
        } else {
            cell.background = field
            cell.style = cell.style.settingBackground(field)
        }
    }

    /// A colour the display cannot tell from the one it is replacing, left as
    /// it was.
    ///
    /// A composite at a low alpha lands very close to what is behind it, and on
    /// a 256-colour terminal "very close" can still quantise to a distant cube
    /// entry: the cube is sparse, and the nearest entry to a faintly tinted
    /// near-black may be a saturated one. Reported as a label at 1% opacity
    /// drawing a visible green band over the demo behind it — the arithmetic was
    /// right to within three units per channel, and the cube turned three units
    /// into ninety-five.
    ///
    /// The rule is "never round further from the truth than staying put would
    /// be": if the blended colour is nearer to what was already there than to
    /// the entry it would otherwise take, it keeps what was already there. That
    /// makes the composite MONOTONE in the only sense a cell grid can be —
    /// nothing changes until the change is big enough to be represented — and
    /// it is why 1% now looks like 1%.
    ///
    /// Only where the display quantises. A truecolor terminal draws what it is
    /// given and the two are never further apart than they are.
    private static func settled(_ blended: Color?, replacing existing: Color?) -> Color? {
        guard ColorDepth.current == .palette256, let blended, let existing else { return blended }
        guard let truth = blended.rgbComponents, let was = existing.rgbComponents,
            let entry = blended.downsampledToPalette256().rgbComponents
        else { return blended }
        func squaredDistance(
            _ lhs: (red: UInt8, green: UInt8, blue: UInt8),
            _ rhs: (red: UInt8, green: UInt8, blue: UInt8)
        ) -> Int {
            let red = Int(lhs.red) - Int(rhs.red)
            let green = Int(lhs.green) - Int(rhs.green)
            let blue = Int(lhs.blue) - Int(rhs.blue)
            return red * red + green * green + blue * blue
        }
        // What was already there can be a translucent palette's colour, and the
        // emitter takes only opaque ones.
        return squaredDistance(truth, was) <= squaredDistance(truth, entry) ? existing.opaqueSpelling : blended
    }

    /// What a cell shows where its glyph draws — its ink where it paints one,
    /// and its FIELD where it does not, because a cell with no glyph is what
    /// its field shows. `nil` where it states neither: a blank carrying no
    /// background of its own paints nothing at all, and so paints nothing into
    /// this channel either.
    ///
    /// Read the same way on both sides of the blend, which is what keeps a
    /// space from being a case of its own. A veil's blank cell covers the text
    /// under it exactly as much as it covers the field around it, so both
    /// channels move toward the veil's colour by the same alpha and the cell
    /// fades evenly. The same reading is what lets a label thin out over an
    /// empty page: the page's blank cells show their field, and that is the
    /// colour the label fades into.
    static func displayedInk(of cell: RowCell?, defaultForeground: Color) -> Color? {
        guard let cell else { return nil }
        guard cell.character != " " || cell.style.paintsInkOnBlankCell else {
            return cell.background
        }
        return cell.foreground ?? defaultForeground
    }

    // "Opacity as composition" §105.
    /// One cell's answer.
    ///
    /// Where painters' translucent fields are under the content, each is
    /// composited first, bottom up, as the blank it is — a pane over what is behind,
    /// at what its claim lets through — and the content over the result at its own
    /// alphas: a fade inside a translucent fill fades toward the fill as it lands,
    /// and leaves the fill alone. A field the cell shows is taken off the content
    /// first, being the painter's; a field of the content's own stays, over them.
    private static func blend(
        source: RowCell, destination: RowCell?, alpha: CellAlpha?,
        surface: Color, defaultForeground: Color
    ) -> RowCell {
        guard let alpha, !alpha.painterFields.isEmpty else {
            return blendLayer(
                source: source, destination: destination, alpha: alpha,
                surface: surface, defaultForeground: defaultForeground)
        }
        var below = destination
        var content = source
        for painter in alpha.painterFields.reversed() {
            let colour: Color
            if let spelled = painter.colour {
                colour = spelled
            } else {
                // The field the cell shows is this painter's: the content's is none.
                guard let shown = content.background, !content.isReversed else { continue }
                colour = shown
                content.background = nil
                content.style = content.style.settingBackground(nil)
                content.statesTerminalField = false
                content.leavesFieldUnsaid = true
            }
            let pane = RowCell(
                character: " ", style: SGRState().settingBackground(colour),
                foreground: nil, background: colour)
            below = blendLayer(
                source: pane, destination: below,
                alpha: {
                    var alpha = CellAlpha(layer: painter.layer, field: painter.field, mode: painter.mode)
                    alpha.linearLight = painter.linearLight
                    return alpha
                }(),
                surface: surface, defaultForeground: defaultForeground)
        }
        var own = alpha
        own.painterFields = []
        return blendLayer(
            source: content, destination: below, alpha: own,
            surface: surface, defaultForeground: defaultForeground)
    }

    /// `cell`'s style with its stated underline colour blended over `field` as
    /// its ink is: a picture cell's `58` is its placement id, and stays.
    private static func blendingUnderline(
        of cell: RowCell, mode: BlendMode, alpha: CellAlpha, over field: Color
    ) -> SGRState {
        guard cell.character.unicodeScalars.first != .terminalImagePlaceholder,
            let underline = cell.style.underlineColour?.asColor()
        else { return cell.style }
        let blended =
            mode == .normal
            ? mixing(underline, alpha.layer, over: field, in: alpha)
            : underline.blending(mode, at: alpha.layer * alpha.ink, over: field, linearLight: alpha.linearLight)
        return cell.style.settingUnderlineColour(blended)
    }

    /// One layer's answer over what is behind it: the whole of the blend for a cell
    /// no painter's translucent field is under.
    static func blendLayer(
        source: RowCell, destination: RowCell?, alpha: CellAlpha?,
        surface: Color, defaultForeground: Color
    ) -> RowCell {
        // Uncovered: the source stands as it is.
        guard let alpha else { return source }
        // A blend mode (``View/blendMode(_:)``) other than an arithmetic one over
        // something decides first which side shows.
        let mode: BlendMode
        if alpha.mode == .normal {
            mode = .normal
        } else {
            switch Self.blendingByMode(
                source: source, destination: destination, alpha: alpha, surface: surface,
                defaultForeground: defaultForeground)
            {
            case .decided(let cell): return cell
            case .colours(let colourMode): mode = colourMode
            }
        }
        // Fully opaque: the layer wins the cell outright — and that is a
        // different statement from "the source stands as it is", which is what
        // this used to say and which put the range's only discontinuity at its
        // top.
        //
        // A cell that names no background has none to win WITH. There is
        // nothing to blend and nothing to paint, so what is behind it shows —
        // at 1 exactly as at 0.999, which is the rule the whole range below
        // follows. Taking the source verbatim instead punched those cells out
        // to the ambient surface: text over a coloured field that read
        // correctly at 99% and gained a black (or, on a light terminal, white)
        // rectangle at 100%, and a fade breathing up to 1 that flickered once
        // per cycle as it touched the top.
        //
        // What DOES snap at 1 is the pane rule below: under a translucent pane
        // the destination keeps its own character (the veil tints the surface
        // under text, never the text), and an OPAQUE pane is not a veil — a
        // source blank carrying a background hides what is behind it. That
        // discontinuity is the deliberate one, and it is in the character
        // rather than the colour, which is where a cell grid puts every other
        // one.
        // Every channel, not just the layer: `opacity: 1, inkOpacity: 0.5` is a
        // translucent ink at full layer strength, and the old single test took
        // "the layer wins the cell outright" and returned the source verbatim —
        // eating the colour's alpha whole.
        if alpha.layer >= 1, alpha.ink >= 1, alpha.field >= 1, mode == .normal {
            guard source.background == nil else { return source }
            // Painting nothing at all — no background and no ink — leaves the
            // destination exactly as it was, which is what keeps a fully opaque
            // container's padding from blanking the rectangle it covers.
            if source.character == " ", !source.style.paintsInkOnBlankCell {
                return destination ?? source
            }
            guard let background = destination?.background else { return source }
            var result = source
            result.background = background
            result.style = source.style.settingBackground(background)
            return result
        }
        // At zero the source contributes nothing at all, and the destination
        // is not merely approximated, it is UNTOUCHED: character, colours and
        // attributes — re-emitted through the span, so equivalent styling
        // rather than identical bytes. Every blend below converges here as
        // alpha does, so this is a shortcut, not a discontinuity.
        // The LAYER only. Ink at 0 with the layer at 1 is "no glyph, but the
        // field still paints" — not "the source contributes nothing", which
        // would make `.clear` text erase the background it was drawn on.
        guard alpha.layer > 0 else {
            return destination ?? RowCell(character: " ", style: SGRState())
        }
        // Each channel blends with its own counterpart and nothing else: ink
        // toward ink, field toward field. This is the whole model — the two
        // never mix, so nothing has to estimate how much of a cell a glyph
        // inks. An earlier design averaged a cell's ink into its field by an
        // estimated coverage and blended that single "paint" value, which made
        // a yielded glyph tint the cell it lost (0.43 alpha × 0.15 coverage of
        // a bright foreground is a visible 6.5% wash) and made blank cells and
        // lettered ones behave differently for no reason a viewer could see.
        //
        // Both channels are read through the same pair of questions, asked of
        // both sides, so a space is not a case: what does this cell show where
        // a glyph draws, and what does it show where none does. A cell that
        // states nothing in a channel contributes nothing to it and the other
        // side survives untouched — which is emptiness, not blankness, and is
        // what keeps a faded `VStack`'s padding transparent instead of a
        // rectangle punched through the page.
        let sourceInk = displayedInk(of: source, defaultForeground: defaultForeground)
        let destinationInk =
            displayedInk(of: destination, defaultForeground: defaultForeground) ?? surface
        let destinationField = destination?.background ?? surface

        // ``Color/opacity(_:over:)``, the ENCODED-sRGB mix, not
        // ``Color/compositing(_:over:)``'s linear-light one — see
        // `OpacityFade.fading` and `Documentation/Colour and styling/Opacity as composition.md`.
        //
        // TWO blends for the ink, in this order, because a colour's alpha and a
        // layer's resolve against different things — which is what compositing
        // IS: resolve a layer's own pixels first, then composite the layer over
        // the backdrop.
        //
        // A translucent INK is paint on a surface, and the surface is the field
        // the glyph is drawn on — this layer's own background where it has one,
        // and otherwise the field it will inherit. Never the destination's INK:
        // the source glyph displaced that glyph by winning the cell, so it is
        // not behind anything.
        //
        // This was one multiplied blend against `destinationInk`, and the bug
        // was visible by default in `Table`: a row paints its own background,
        // and translucent ink over it faded toward the PAGE behind the row
        // rather than toward the row. It also put the range's discontinuity at
        // ink 0, where "blend fully toward the destination's ink" means "draw an
        // invisible glyph in the displaced glyph's colour" — dots in the colour
        // of the letters they replaced.
        //
        // The LAYER's blend still resolves against `destinationInk`, unchanged:
        // that one is a contest between two layers' glyphs, and blending toward
        // the loser's colour is what makes a fade over text read as a dissolve.
        // The layer's own field, at its OWN alpha only: the surface this layer's
        // glyphs actually sit on. A translucent field has to be resolved BEFORE
        // the ink blends over it, or the glyph is drawn against a colour its own
        // cell does not end up having — 40% green over FULL red, sitting on a
        // background that is 40% red.
        let fieldWithinLayer =
            source.background.map { mixing($0, alpha.field, over: destinationField, in: alpha) }
        let ownField = fieldWithinLayer ?? destinationField
        let sourcePaintsInk =
            source.character != " " || source.style.paintsInkOnBlankCell
        let destinationPaintsInk =
            destination.map { $0.character != " " || $0.style.paintsInkOnBlankCell } ?? false
        // A blank source has no ink: its ink channel is its FIELD, and over a glyph
        // it covers that glyph by the field's own alpha, as it covers the field
        // around it (rule 3) — a veil, which the glyph shows through. Not the ink's
        // alpha, which is 1 for a cell that paints none: folded with that, a
        // translucent colour laid over text — `ZStack { Text("hello");
        // Color.blue.opacity(0.5) }` — drew the letters in the blue itself, on a
        // field half way to it (`Opacity as composition` §104). Only where a glyph
        // shows through: over a blank the answer is a blank, whose ink nobody sees.
        let inkWithinLayer: Color?
        if !sourcePaintsInk, destinationPaintsInk, let field = source.background {
            inkWithinLayer = mixing(field, alpha.field, over: destinationInk, in: alpha)
        } else {
            inkWithinLayer = sourceInk.map { mixing($0, alpha.ink, over: ownField, in: alpha) }
        }
        let foreground: Color?
        if mode == .normal {
            foreground =
                inkWithinLayer.map { mixing($0, alpha.layer, over: destinationInk, in: alpha) }
                ?? destination?.foreground
        } else {
            foreground = Self.inkBlended(
                by: mode, source: source, sourceInk: sourceInk, alpha: alpha,
                over: destinationInk, sourcePaintsInk: sourcePaintsInk,
                destinationPaintsInk: destinationPaintsInk)
                ?? destination?.foreground
        }
        // The field takes the second blend too, and lands on exactly the number
        // one multiplied blend gave: a field is the bottom of its own layer, so
        // both of its backdrops are `destinationField`, and sequential blends
        // against ONE backdrop multiply exactly
        // (`c.opacity(a, over: d).opacity(b, over: d) == c.opacity(a * b, over: d)`).
        // Written as two steps regardless, because the first step is the value the
        // ink needs above and computing it twice is how the two drift apart.
        // Under a blend mode a translucent field is the source at its own alpha, not
        // a colour composited within the layer first: `(1 − α)·b + α·B(b, s)`, which
        // is what macOS draws for `Color.red.opacity(0.5).blendMode(.multiply)`.
        let background =
            mode == .normal
            ? fieldWithinLayer.map { mixing($0, alpha.layer, over: destinationField, in: alpha) }
                ?? destination?.background
            : source.background.map {
                $0.blending(mode, at: alpha.layer * alpha.field, over: destinationField, linearLight: alpha.linearLight)
            }
                ?? destination?.background

        // Only the glyph needs a DECISION, because a cell can hold one and
        // the contest is between GLYPHS: the cell shows whichever side paints
        // one, and where both do, ½ decides. A side painting no glyph is not a
        // candidate — it has nothing to draw, and "drawing" it would mean
        // erasing the side that does.
        // A TRANSPARENT ink is still in the contest, and this is the one place
        // where a terminal's answer differs from a raster's on purpose.
        //
        // `alpha.ink == 0` does not mean "no glyph". It means the glyph's colour
        // is nothing — which in a cell grid is indistinguishable from painting it
        // in the exact colour of the field, and that is what the blend above
        // produces. Nobody expects `.foregroundColor(.black)` on a black field to
        // let text behind show through, and `.clear` is that colour with the
        // field's name instead of black's.
        //
        // The reason it matters more here than it would on a canvas: a cell's
        // character is the SELECTABLE text. Dropping the glyph makes the cell
        // hold whatever a sibling drew, so a transparent label would be copied out
        // of the terminal as the text underneath it. Emitting it keeps copy and
        // paste honest. Removing something from the picture is what `.hidden()`,
        // `.opacity(0)` and simply not drawing it are for; a transparent colour is
        // a colour.
        // (`sourcePaintsInk` and `destinationPaintsInk` are asked above, where the
        // ink channel of a blank is decided.)
        // The LAYER's alpha decides the contest, never the ink's. The contest is
        // between two layers' glyphs — how present this layer is — while a
        // translucent ink has no contest at all: it is one cell's own glyph over
        // its own field, and at 0.4 it should draw faintly rather than disappear.
        let sourceDraws = sourcePaintsInk && (!destinationPaintsInk || alpha.layer >= 0.5)
        // Weight cannot blend — bold, underline and their kin are on or off —
        // so the non-colour styling comes from whichever side drew the glyph.
        var result = sourceDraws ? source : (destination ?? RowCell(character: " ", style: SGRState()))
        result.foreground = foreground
        result.background = background
        result.style = result.style.settingForeground(foreground).settingBackground(background)
        result.style = blendingUnderline(of: result, mode: mode, alpha: alpha, over: destinationField)
        // A translucent ink the display cannot show — `.tertiary` text at 16 colours,
        // whose nearest colour is the page — is drawn legibly instead: faint (SGR 2)
        // in its own colour at 16, the first step toward its colour that the 256
        // palette tells from the field at 256. Never invisible (A-EFFECTS-1, the
        // owner's option 3, 2026-10-27). A translucent INK only, never a layer's
        // opacity: a view faded to nothing is meant to go.
        if mode == .normal, sourceDraws, sourcePaintsInk, alpha.ink > 0, alpha.ink < 1, let sourceInk,
            let legible = Self.legibleFaintInk(
                foreground, ink: sourceInk, inkAlpha: alpha.ink, field: background ?? surface)
        {
            result.foreground = legible.ink
            result.style = result.style.settingForeground(legible.ink)
            if legible.faint { result.style.apply("\u{1B}[2m") }
        }
        // A glyph whose ink is the page the terminal has not reported, drawn ON that
        // page, draws nothing. It is invisible, but the foreground slot has no
        // spelling for that page and emits 39, so the glyph would show at full
        // strength in the terminal's foreground. It gets here because a blend with
        // no RGB snaps: a label faded below ½ over such a page becomes the page,
        // and so does an ink whose own alpha is below ½, even where its layer is
        // whole and wins the contest. Dropping the glyph makes both a cut at ½, the
        // side of it rule 9 already puts the colours on.
        // The attributes that ink a blank cell go with it (rule 6).
        //
        // This is where §12's "a transparent ink keeps its glyph" gives way. That
        // rule keeps copy and paste honest by emitting the glyph in the field's
        // colour, which here cannot be emitted. `Opacity as composition` §76.
        if Self.isTheUnreportedPageOnItself(ink: foreground, field: background ?? surface) {
            result.character = " "
            result.style.apply("\u{1B}[24;25;29m")
        }
        return result
    }

    // Owner, 2026-10-27: levels may meet on one colour; none disappears.
    /// The ink to draw instead of `blended` — a translucent `ink` at `inkAlpha`
    /// over `field` — where the display's colours cannot show it, and whether to
    /// draw it faint; `nil` where `blended` shows as it is.
    ///
    /// At 16 colours the nearest colour to a faint ink is often the field itself,
    /// and otherwise often the ink at full strength: `.tertiary` vanished into the
    /// page and `.secondary` drew as `.primary` (`FaintLevelsAuditTests`). Both are
    /// drawn in the ink's own colour, faint, which every supported terminal draws
    /// as a fainter ink: the one thing between the ink and the page that 16 colours
    /// offer. At 256 the levels only vanish, and the palette has colours between, so
    /// the ink steps toward full strength until it lands on one that is not the
    /// field's. Levels may meet on one colour; none disappears.
    /// Truecolour draws what it is given.
    static func legibleFaintInk(
        _ blended: Color?, ink: Color, inkAlpha: Double, field: Color
    ) -> (ink: Color, faint: Bool)? {
        let depth = ColorDepth.current
        guard depth == .basic16 || depth == .palette256, let blended else { return nil }
        let page = field.downsampled(to: depth)
        let shown = blended.downsampled(to: depth)
        if depth == .basic16 {
            let whole = ink.downsampled(to: depth)
            // Faint stands for "about half": nearer the truth than full strength for an
            // ink below three quarters, which `.secondary` (0.5, stored as 128/255) is.
            guard whole != page, shown == page || (shown == whole && inkAlpha < 0.75) else { return nil }
            return (ink, true)
        }
        guard shown == page else { return nil }
        for step in 1...16 {
            let stronger = ink.opacity(inkAlpha + (1 - inkAlpha) * Double(step) / 16, over: field)
            if stronger.downsampled(to: depth) != page { return (stronger, false) }
        }
        return nil
    }

    // "Opacity as composition" §83.
    /// Whether `ink` is the terminal's page, unreported, and `field` is that page too.
    ///
    /// Only `.terminalBackground`, and only with no RGB. Reported, the foreground
    /// slot spells it as its RGB, so the glyph is emitted in the field's colour as
    /// any other invisible ink is. On a different field the glyph is visible
    /// ink, in the wrong colour (39), and dropping it would lose it.
    ///
    /// Shared with `OpacityFade`, whose rewrite of a drawn line reaches the same
    /// cell.
    package static func isTheUnreportedPageOnItself(ink: Color?, field: Color) -> Bool {
        guard let ink, case .terminalBackground = ink.value, case .terminalBackground = field.value else {
            return false
        }
        return ink.rgbComponents == nil
    }

    // "Opacity as composition" §85.
    /// `cell` spelled with reverse video where its colours have no spelling without it.
    ///
    /// A reversed cell is blended in the colours it displays, and the answer is
    /// emitted in them with the 7 dropped. That is exact wherever each colour has a
    /// spelling in the slot it lands in. The terminal's own pair, before the terminal
    /// reports it, has none there: the page as ink emits 39, the terminal's
    /// foreground, and the terminal's foreground as a field emits 49, the page. So
    /// the cell came out un-reversed. Stated the other way round, the field in the
    /// foreground slot and the ink in the background slot, with the 7, both are
    /// exact, and so is every colour that means the same in either slot.
    ///
    /// Two colours mean different things in the two slots, so neither is ever moved
    /// across: a default (`nil`, or `Color.default`), which is 39 in one and 49 in the
    /// other, and the half of the terminal's pair that has no spelling in the slot it
    /// would move to.
    ///
    /// Where neither spelling states both, the ink and the field are the same colour
    /// of the terminal's, so the glyph cannot be seen. It is dropped with the
    /// attributes that ink a blank cell, as ``isTheUnreportedPageOnItself(ink:field:)``
    /// drops one, and the blank takes whichever spelling states its field.
    private static func spelledWithReverseWhereNeeded(_ cell: RowCell) -> RowCell {
        let paintsInk = cell.character != " " || cell.style.paintsInkOnBlankCell
        let inkIsSpelled = !paintsInk || !isUnreported(cell.foreground, page: true)
        let fieldIsSpelled = !isUnreported(cell.background, page: false)
        guard !inkIsSpelled || !fieldIsSpelled else { return cell }
        var result = cell
        let inkMoves = !paintsInk || movesAcrossSlots(cell.foreground, asPage: false)
        if !(inkMoves && movesAcrossSlots(cell.background, asPage: true)) {
            result.character = " "
            result.style.apply("\u{1B}[24;25;29m")
            guard !fieldIsSpelled else { return result }
        }
        result.style.apply("\u{1B}[7m")
        let ink = movesAcrossSlots(cell.foreground, asPage: false) ? cell.foreground : nil
        result.style = result.style.settingForeground(cell.background).settingBackground(ink)
        return result
    }

    /// Whether `colour` is the terminal's page (`page`) or its foreground, unreported.
    private static func isUnreported(_ colour: Color?, page: Bool) -> Bool {
        guard let colour, colour.rgbComponents == nil else { return false }
        switch colour.value {
        case .terminalBackground: return page
        case .terminalForeground: return !page
        default: return false
        }
    }

    /// Whether `colour` shows the same colour spelled in the other slot: an ink in the
    /// background slot, or a field (`asPage`) in the foreground slot.
    private static func movesAcrossSlots(_ colour: Color?, asPage: Bool) -> Bool {
        guard let colour else { return false }
        if case .terminalDefault = colour.value { return false }
        return !isUnreported(colour, page: asPage)
    }

    /// `line` taken apart into one entry per COLUMN, up to `width`.
    ///
    /// `nil` where a wide character claims a column it did not start, and where
    /// the line ran out. Indexed by column so the two sides line up without
    /// either having to be walked twice.
    ///
    /// Cells are normalised to the colours they DISPLAY: reverse video (SGR 7)
    /// swaps which colour fills the cell and which the ink draws in, so it is
    /// folded in here — colours exchanged, the attribute dropped — and every
    /// blend rule downstream sees the cell the viewer sees. Without this, a
    /// reversed space read as a blank when it is a solid fill, and the field
    /// behind a reversed cell read as its background when the viewer sees its
    /// foreground. The defaults are parameters because the unstated side of a
    /// reversed cell shows the terminal's OTHER default: ink from the default
    /// background (`surface`), field from the default foreground.
    static func cells(
        in line: String, through width: Int,
        defaultForeground: Color, surface: Color
    ) -> [RowCell?] {
        var result = [RowCell?](repeating: nil, count: max(0, width))
        guard width > 0, !line.isEmpty else { return result }
        var state = SGRState()
        var foreground: Color?
        var background: Color?
        // `ESC[49m` is the one background report that is `nil`, and it is a
        // field: the terminal's own, which is not the page a row opens on (§95).
        var statesTerminalField = false
        var column = 0
        unsafe line.forEachANSISegmentInPlace { segment in
            switch unsafe segment {
            case .ansi(let sequence, let isSGR):
                unsafe state.apply(utf8: sequence)
                guard isSGR else { return true }
                unsafe SGRColorRewrite.readingColors(utf8: sequence) { which, color in
                    switch which {
                    case .foreground: foreground = color
                    case .background:
                        background = color ?? .terminalBackground
                        statesTerminalField = color == nil
                    case .reset: foreground = nil; background = nil; statesTerminalField = false
                    case .underline: break
                    }
                }
            case .visible(let character):
                // Past the last cell of the row nothing further can be
                // recorded, so the walk is finished.
                guard column < width else { return false }
                if character.terminalWidth == 0 {
                    // A zero-width scalar — a combining mark separated from
                    // its base by an escape. It has no cell of its own; it
                    // belongs to the nearest preceding character, and granting
                    // it a column displaced every colour decision after it one
                    // cell to the right of the real row. (At the row's very
                    // start there is no base, and nothing to attach to.)
                    var owner = column - 1
                    while owner >= 0, result[owner] == nil { owner -= 1 }
                    if owner >= 0, var cell = result[owner] {
                        let combined = String(cell.character) + String(character)
                        if combined.count == 1, let merged = combined.first {
                            cell.character = merged
                            result[owner] = cell
                        }
                    }
                    return true
                }
                var cell = RowCell(
                    character: character,
                    // The state keeps a stated 49 as no background, as a reset
                    // leaves it; the cell's own spelling keeps the 49.
                    style: statesTerminalField ? state.settingBackground(.terminalBackground) : state,
                    foreground: foreground, background: background,
                    statesTerminalField: statesTerminalField,
                    leavesFieldUnsaid: background == nil)
                if state.reversesVideo {
                    var unreversed = state
                    unreversed.apply("\u{1B}[27m")
                    cell.foreground = background ?? surface
                    cell.background = foreground ?? defaultForeground
                    // The STYLE's colour parameters swap too, not only the
                    // cell's fields: several blend outcomes re-emit the style
                    // as it stands — an uncovered column passing through, the
                    // zero-alpha reveal, a yielded contest that sets only the
                    // background — and a style still holding the unswapped
                    // lists would display the ink and field exchanged, with
                    // the inversion that used to exchange them back stripped.
                    cell.style = unreversed
                        .settingForeground(cell.foreground)
                        .settingBackground(cell.background)
                    cell.isReversed = true
                }
                result[column] = cell
                column += max(1, character.terminalWidth)
            }
            return true
        }
        return result
    }
}

// MARK: - Setting a colour on a parsed state

extension SGRState {
    /// This state with its foreground replaced. `nil` is the terminal's
    /// default (SGR 39) — what a cell that named no colour of its own had.
    ///
    /// The colour is handed over in the form ``SGRState`` actually keeps — a
    /// named code, a 256-colour index, or three components — not as the
    /// parameter list that spells it. Both routes reach the same state, and
    /// `SGRStateColourSetterTests` pins them equal; this one skips the array
    /// and up-to-five `String`s ``Color/foregroundCodes(depth:)`` builds and
    /// the `Int` parse per code that read them back. Two rounds of the same
    /// removal: the sequence build and its reparse went first (a parse per cell
    /// of every translucent overlay, 17% of that page's frame), and this is the
    /// parameter list that was still passing between them.
    ///
    /// - Parameters:
    ///   - color: The colour, or `nil` for the terminal's default.
    ///   - depth: The depth to quantise for. Defaults to the current one, read
    ///     once per call exactly as the list route read it.
    func settingForeground(_ color: Color?, depth: ColorDepth = ColorDepth.current) -> Self {
        var result = self
        // NIL FIRST, THEN THE DEPTH — not the other way round. This is not a
        // "handle the easy case early" ordering, it is the whole correctness of
        // the function. `nil` means CLEAR the colour, and it clears at every
        // depth, ``ColorDepth/noColor`` included. It is a NON-nil colour at
        // `.noColor` that has to leave the state untouched, because there a
        // colour has no SGR form at all — `foregroundCodes` returns `[]`, and
        // ``SGRState/setForeground(parameters:)`` guards that emptiness rather
        // than applying it. Opening with `guard depth != .noColor` instead
        // would silently stop `nil` clearing on a monochrome terminal, which is
        // the same shape as the fault that guard was written for: a faded bold
        // heading coming back unemphasised.
        guard let color else {
            result.setForeground(nil)  // the SGRState.Colour? overload: SGR 39
            return result
        }
        guard depth != .noColor else { return result }
        result.setForeground(color.sgrForeground(depth: depth))
        return result
    }

    /// This state with its background replaced. `nil` is SGR 49.
    ///
    /// The background twin of ``settingForeground(_:depth:)``, nil-before-depth
    /// rule and all.
    ///
    /// - Parameters:
    ///   - color: The colour, or `nil` for the terminal's default.
    ///   - depth: The depth to quantise for.
    func settingBackground(_ color: Color?, depth: ColorDepth = ColorDepth.current) -> Self {
        var result = self
        // See ``settingForeground(_:depth:)``: nil clears at every depth, a
        // colour at `.noColor` changes nothing.
        guard let color else {
            result.setBackground(nil)  // the SGRState.Colour? overload: SGR 49
            return result
        }
        guard depth != .noColor else { return result }
        result.setBackground(color.sgrBackground(depth: depth))
        return result
    }

    /// The underline twin of ``settingForeground(_:depth:)``.
    ///
    /// - Parameters:
    ///   - color: The colour, or `nil` for the text's own colour (SGR 59).
    ///   - depth: The depth to quantise for.
    func settingUnderlineColour(_ color: Color?, depth: ColorDepth = ColorDepth.current) -> Self {
        var result = self
        guard let color else {
            result.setUnderlineColour(nil)
            return result
        }
        guard depth != .noColor else { return result }
        result.setUnderlineColour(color.sgrForeground(depth: depth))
        return result
    }
}

extension SGRState.Colour {
    /// Maps this SGR colour representation back to a ``Color``.
    package func asColor() -> Color? {
        switch self {
        case .rgb(let red, let green, let blue):
            return Color.rgb(red, green, blue)
        case .indexed(let index):
            return Color.palette256(index)
        case .named(let code):
            switch code {
            case 30...37: return SGRColorRewrite.basicColor(base: Int(code) - 30, isBright: false)
            case 40...47: return SGRColorRewrite.basicColor(base: Int(code) - 40, isBright: false)
            case 90...97: return SGRColorRewrite.basicColor(base: Int(code) - 90, isBright: true)
            case 100...107: return SGRColorRewrite.basicColor(base: Int(code) - 100, isBright: true)
            default: return nil
            }
        }
    }
}

// MARK: - A colour in the form the state keeps

// Here rather than beside ``Color/foregroundCodes(depth:)``, and not because
// this is where it is used: `SGRState` and `Color` are declared as SIBLING
// modules with no dependency either way, so neither can name the other's type.
// This module is the lowest one that sees both, which makes it the only place
// the mapping can be written.
extension Color {
    /// This colour as the value ``SGRState`` holds for a FOREGROUND slot, at
    /// `depth`.
    ///
    /// The same answer ``foregroundCodes(depth:)`` spells — same downsample,
    /// same codes — without the parameter list in between. The slot matters
    /// only for the NAMED colours (30–37 and 90–97 against 40–47 and 100–107)
    /// and for the two carried terminal colours (39 or 49 in their own slot);
    /// the 256-colour and 24-bit forms carry their 38/48 introducer at render
    /// time, from whichever slot they were stored in, so they are the same
    /// value either way.
    ///
    /// Not defined at ``ColorDepth/noColor``: the answer there is "change
    /// nothing", which no colour value can express. The caller checks — see
    /// ``SGRState/settingForeground(_:depth:)``.
    ///
    /// - Parameter depth: The colour depth to quantise for, never `.noColor`.
    /// - Returns: The colour in `SGRState`'s own form.
    package func sgrForeground(depth: ColorDepth) -> SGRState.Colour {
        assert(isOpaque, "translucent colour reached sgrForeground: alpha \(alpha)")
        switch downsampled(to: depth).value {
        case .ansi(let slot): return .named(UInt8(slot.foregroundCode))
        case .palette256(let index): return .indexed(index)
        case .rgb(let red, let green, let blue): return .rgb(red, green, blue)
        case .terminalDefault, .terminalForeground: return .named(UInt8(ANSIColor.defaultForegroundCode))
        // The other slot: the reported RGB, quantised, or this slot's own default
        // while there is none, as `foregroundCodes` spells it.
        case .terminalBackground:
            guard let paper = rgbComponents else { return .named(UInt8(ANSIColor.defaultForegroundCode)) }
            return Self.rgb(paper.red, paper.green, paper.blue).sgrForeground(depth: depth)
        case .semantic:
            fatalError(
                "Semantic color must be resolved before rendering. Call Color.resolve(with:) first."
            )
        // Unresolved, its light value, as `foregroundCodes` spells it.
        case .system(let name):
            return name.color(in: .light).sgrForeground(depth: depth)
        case .lightDark(let index):
            return index.color(in: .light).sgrForeground(depth: depth)
        }
    }

    /// The BACKGROUND twin of ``sgrForeground(depth:)``.
    ///
    /// Kept as a twin rather than folded into one function with a slot
    /// parameter, to match ``foregroundCodes(depth:)`` /
    /// ``backgroundCodes(depth:)`` exactly: four functions with the same shape
    /// in two files, and the codes read off the same two ``ANSIColor``
    /// properties, is easier to keep honest than three plus a branch.
    ///
    /// - Parameter depth: The colour depth to quantise for, never `.noColor`.
    /// - Returns: The colour in `SGRState`'s own form.
    package func sgrBackground(depth: ColorDepth) -> SGRState.Colour {
        assert(isOpaque, "translucent colour reached sgrBackground: alpha \(alpha)")
        switch downsampled(to: depth).value {
        case .ansi(let slot): return .named(UInt8(slot.backgroundCode))
        case .palette256(let index): return .indexed(index)
        case .rgb(let red, let green, let blue): return .rgb(red, green, blue)
        case .terminalDefault, .terminalBackground: return .named(UInt8(ANSIColor.defaultBackgroundCode))
        // The other slot: the reported RGB, quantised, or this slot's own default
        // while there is none, as `backgroundCodes` spells it.
        case .terminalForeground:
            guard let ink = rgbComponents else { return .named(UInt8(ANSIColor.defaultBackgroundCode)) }
            return Self.rgb(ink.red, ink.green, ink.blue).sgrBackground(depth: depth)
        case .semantic:
            fatalError(
                "Semantic color must be resolved before rendering. Call Color.resolve(with:) first."
            )
        // Unresolved, its light value, as `foregroundCodes` spells it.
        case .system(let name):
            return name.color(in: .light).sgrBackground(depth: depth)
        case .lightDark(let index):
            return index.color(in: .light).sgrBackground(depth: depth)
        }
    }
}

// MARK: - A region's three channels

extension OpacityRegion {
    /// This region's three channels and its blend mode, as one cell's worth of alpha.
    ///
    /// On `OpacityRegion` rather than in the resolver so every caller that
    /// substitutes an alpha for a region — the row rebuild, the run replay, the
    /// cycle phases — reads the same three fields. `OpacityRegion` lives a module
    /// below `FrameBuffer.CellAlpha`, hence the extension here rather than there.
    var cellAlpha: FrameBuffer.CellAlpha {
        var alpha = FrameBuffer.CellAlpha(layer: opacity, ink: inkOpacity, field: fieldOpacity, mode: blendMode)
        alpha.linearLight = blendsInLinearLight
        return alpha
    }
}
