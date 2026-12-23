//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityBlend+Pictures.swift
//
//  A translucent layer over a picture the terminal draws: the cells under it
//  re-pointed at a copy of the picture with the layer applied
//  (`Terminal graphics protocols.md` §14).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension FrameBuffer {
    /// What a covered cell draws where a picture is involved — `cell` a picture's
    /// cell inside a fade (``fadedPicture(_:over:alpha:surface:images:)``), or the
    /// cell behind it one (``overPicture(_:under:alpha:defaultForeground:images:)``)
    /// — or `nil` where neither is, for the blend's own answer. The one call
    /// `blendedSpan` makes per covered cell; the cell behind is read as it was,
    /// not as a frost's stand-in. `defaultForeground` is the ink of a glyph that
    /// names none.
    static func picture(
        _ cell: RowCell, over behindCells: ArraySlice<RowCell?>, at column: Int, alpha: CellAlpha?, surface: Color,
        ink defaultForeground: Color, images: TerminalImageStore?
    ) -> RowCell? {
        guard images != nil, alpha != nil else { return nil }
        let behind = behindCells.indices.contains(column) ? behindCells[column] : nil
        return fadedPicture(cell, over: behind, alpha: alpha, surface: surface, images: images)
            ?? overPicture(
                behindCells, at: column, under: cell, alpha: alpha, surface: surface,
                defaultForeground: defaultForeground, images: images)
    }

    // Hunt 11-20, H-15.
    /// How much of a picture's colour a copy mixes away, `fraction`, as the store
    /// is asked for it under `alpha`: as it is, or, under a repeating fade, at the
    /// nearest of `DerivedImages.limit` levels from none to all.
    ///
    /// A repeating fade is replayed from frames built for every phase of every row
    /// it covers, at each render, and each frame's picture cells ask for a copy at
    /// that phase: rows outermost, so with more levels than the store keeps of one
    /// picture, each row made them all again and pushed out the row before's. One
    /// render of a 20-row picture under a 40-step breath sent some four hundred
    /// copies, and the frames of every row but the last named copies deleted after
    /// it. At these levels a cycle's copies of one picture over one ground are never
    /// more than the store keeps, the identity among them (a cell drawing a glyph
    /// over it asks for that too): each is made once, and every frame, the line's
    /// own at the drawn step included, names one still held. The line is copied at
    /// the same levels as the frames, so the frame at the step the render drew is
    /// the line, cell for cell. A picture fades in up to eight steps where text
    /// beside it fades smoothly.
    static func pictureFraction(_ fraction: Double, in alpha: CellAlpha) -> Double {
        guard alpha.cycles else { return fraction }
        let steps = Double(DerivedImages.limit - 1)
        return (min(1, max(0, fraction)) * steps).rounded() / steps
    }

    /// ``overPicture(_:under:alpha:defaultForeground:images:)`` for the cell at
    /// `column` of `cells` — `nil` where there is no such cell, no alpha over
    /// it, or no store to draw a copy from. The one call `blendedSpan` makes per
    /// covered cell.
    static func overPicture(
        _ cells: ArraySlice<RowCell?>, at column: Int, under cell: RowCell, alpha: CellAlpha?, surface: Color,
        defaultForeground: Color?, images: TerminalImageStore?
    ) -> RowCell? {
        guard let images, let alpha, cells.indices.contains(column), let behind = cells[column] else { return nil }
        return overPicture(
            behind, under: cell, alpha: alpha, surface: surface, defaultForeground: defaultForeground, images: images)
    }

    /// What `cell` paints over a picture, the lowest first, each by the
    /// fraction it mixes in: the painters' translucent fields under the
    /// content — a material's, a `.background`'s — at the alphas their claims
    /// let through, and the content's own field over them. A painter's field
    /// that the cell shows is the cell's background, and then the content has
    /// none of its own.
    private static func paintsOverPicture(_ cell: RowCell, alpha: CellAlpha) -> [(colour: Color, fraction: Double)] {
        var paints: [(colour: Color, fraction: Double)] = []
        for painter in alpha.painterFields.reversed() {
            guard let colour = painter.colour ?? cell.background, colour.rgbComponents != nil else { continue }
            paints.append((colour, pictureFraction(painter.layer * painter.field, in: alpha)))
        }
        let showsPainter = alpha.painterFields.contains { $0.colour == nil }
        if !showsPainter, let own = cell.background, own.rgbComponents != nil {
            paints.append((own, pictureFraction(alpha.layer * alpha.field, in: alpha)))
        }
        return paints
    }

    /// `cell`, a picture's cell in a layer faded by `alpha`, drawn as a copy of
    /// the picture mixed toward what is behind it — `behind`'s field, or the
    /// surface — by as much as the fade takes away: or `nil` where `cell` is no
    /// picture's, or there is nothing to change.
    ///
    /// A picture is not a glyph, so the glyph contest does not apply: at any
    /// alpha above none the picture draws, fainter; at none the blend's answer,
    /// what is behind, stands.
    static func fadedPicture(
        _ cell: RowCell, over behind: RowCell?, alpha: CellAlpha?, surface: Color, images: TerminalImageStore?
    ) -> RowCell? {
        guard let images, let alpha, alpha.layer > 0, let ink = cell.foreground?.rgbComponents,
            let picture = KittyGraphics.placeholderCell(cell.character, foreground: ink)
        else { return nil }
        let ground = (behind?.background ?? surface).rgbComponents
        let fraction = pictureFraction(1 - alpha.layer, in: alpha)
        let transform = ImageTransform(blurs: false, toward: ground ?? (0, 0, 0), fraction: fraction)
        // Unfaded, or over a ground with no colour to mix toward: the picture as it is.
        guard !transform.isIdentity, ground != nil else { return cell }
        guard let copy = images.derived(picture, by: transform) else { return cell }
        var drawn = cell
        drawn.character = copy.character
        // swiftlint:disable:next framework_colour_literal
        let id = Color.rgb(UInt8((copy.id >> 16) & 0xFF), UInt8((copy.id >> 8) & 0xFF), UInt8(copy.id & 0xFF))
        drawn.foreground = id
        drawn.style = drawn.style.settingForeground(id, depth: .truecolor)
        // Where the picture is transparent, what is behind shows.
        if drawn.background == nil, let field = behind?.background {
            drawn.background = field
            drawn.style = drawn.style.settingBackground(field)
        }
        return drawn
    }

    // The backdrop laid under the whole glass: graphics notes §14.6 ("Terminal graphics protocols").
    /// What a cell of a translucent layer, `cell` at `alpha`, makes of the
    /// picture cell `behind` — or `nil` where `behind` is not a picture this
    /// app put in the terminal.
    ///
    /// - A cell painting nothing — no glyph, no field, no frost — leaves the
    ///   picture as it is.
    /// - One painting a field, or frosting what is behind it, draws a copy of
    ///   the picture, blurred where it frosts and mixed toward the field by its
    ///   alpha: the same row and column of the copy (``TerminalImageStore/derived(_:by:)``).
    /// - One drawing a glyph cannot also hold a picture, so the glyph stands on
    ///   the copy's average colour there — or, where the terminal draws a
    ///   picture under text (``KittyGraphics/isPictureUnderTextSupported``), on
    ///   the terminal's own field, carrying the mark that has the copy's pixels
    ///   for the cell laid under it (``PictureUnderTextMarker``).
    /// - There, every cell over a frost's backdrop carries the mark, glyph or
    ///   none: the backdrop is laid under the whole glass as one picture, with
    ///   no seam where a placeholder cell would meet a laid one.
    ///
    /// The glyph is as present as its layer, as it is over any other cell
    /// (`blendLayer`). In a layer at no opacity it is not drawn, and the cell
    /// is the picture's. On an average-colour block it is in the contest
    /// between two layers' glyphs, the picture standing for the other: in a
    /// layer under one half it yields, and the picture shows, or its copy
    /// where the layer paints a field. Laid over the picture it hides
    /// nothing, so it draws at any opacity above none. Where it draws, its
    /// ink is mixed toward the copy's average colour by the layer's alpha and
    /// its own, so a caption fades over a photograph as it does over a
    /// colour. Before, the glyph was drawn as the layer stated it, whatever
    /// the alphas: a caption faded to nothing stayed, at full strength, on a
    /// flat block where the picture should have been.
    ///
    /// Where the picture is transparent a glyph stands on what is behind the
    /// picture, under any field the layer paints: `behind`'s own field, or the
    /// surface.
    ///
    /// - Parameters:
    ///   - surface: What is behind a cell that states no field.
    ///   - defaultForeground: The ink of a glyph that names none, or
    ///     `nil` where it is not known, which leaves such a glyph's ink as it is.
    static func overPicture(
        _ behind: RowCell, under cell: RowCell, alpha: CellAlpha, surface: Color, defaultForeground: Color? = nil,
        images: TerminalImageStore
    ) -> RowCell? {
        guard let ink = behind.foreground?.rgbComponents,
            let picture = KittyGraphics.placeholderCell(behind.character, foreground: ink)
        else { return nil }
        let paints = paintsOverPicture(cell, alpha: alpha)
        // A field of the content's own that hides what is under it hides the
        // picture too: the ordinary blend draws it.
        if !alpha.painterFields.isEmpty, alpha.painterFields[0].colour != nil, let last = paints.last,
            cell.background != nil, last.fraction >= 1
        {
            return nil
        }
        let underText = KittyGraphics.isPictureUnderTextSupported
        // The layer's alpha alone decides whether the glyph draws, never the ink's:
        // a transparent ink is a colour, and its glyph is still the cell's text.
        let inks = cell.character != " " || cell.style.paintsInkOnBlankCell
        let paintsGlyph = inks && alpha.layer > 0 && (underText || alpha.layer >= 0.5)
        let isBackdrop = images.isBackdrop(picture.id)
        let laysUnder = underText && (paintsGlyph || isBackdrop)
        // A frost's backdrop is blurred already (`FrameBuffer.frostBackdrop`).
        var transform = ImageTransform(blurs: alpha.frosts && !isBackdrop, toward: (0, 0, 0), fraction: 0)
        for paint in paints {
            guard let field = paint.colour.rgbComponents else { continue }
            transform = transform.followed(by: ImageTransform(blurs: false, toward: field, fraction: paint.fraction))
        }
        guard !transform.isIdentity || paintsGlyph || laysUnder else { return behind }
        guard let copy = images.derived(picture, by: transform) else { return nil }
        let average = images.average(of: picture, by: transform)
        // What shows where the picture is transparent: what is behind it, under
        // the layer's own field.
        func behindPicture() -> Color? {
            let under = behind.background ?? surface
            guard under.rgbComponents != nil else { return nil }
            return paints.reduce(under) { shown, paint in
                paint.fraction > 0 ? mixing(paint.colour.opaqueSpelling, paint.fraction, over: shown, in: alpha) : shown
            }
        }
        // What a glyph stands on: the copy's average there, over that.
        func ground() -> Color? {
            guard let average else { return nil }
            // swiftlint:disable:next framework_colour_literal
            let shown = Color.rgb(average.red, average.green, average.blue)
            guard average.alpha < 255, let under = behindPicture() else { return shown }
            return mixing(shown, Double(average.alpha) / 255, over: under, in: alpha)
        }
        if laysUnder, let rect = images.pixelRect(ofCopy: copy.id, column: picture.column, row: picture.row) {
            // A glyph that does not draw leaves a blank to carry the mark.
            var drawn = inks && !paintsGlyph ? RowCell(character: " ", style: SGRState()) : cell
            if paintsGlyph, let ground = ground() {
                Self.fadeInk(of: &drawn, toward: ground, alpha: alpha, defaultForeground: defaultForeground)
            }
            // The terminal's own field, stated: a cell with any field of its own
            // hides a picture laid under its text (graphics notes §14.5).
            drawn.background = .terminalBackground
            drawn.statesTerminalField = true
            drawn.style = drawn.style.settingBackground(.terminalBackground)
            drawn.style.apply(
                PictureUnderTextMarker.sequence(
                    .init(image: copy.id, x: rect.x, y: rect.y, width: rect.width, height: rect.height)))
            return drawn
        }
        if paintsGlyph {
            guard let ground = ground() else { return nil }
            var drawn = cell
            drawn.background = ground
            drawn.style = drawn.style.settingBackground(ground)
            Self.fadeInk(of: &drawn, toward: ground, alpha: alpha, defaultForeground: defaultForeground)
            return drawn
        }
        var drawn = behind
        drawn.character = copy.character
        // The copy's id, spelled as the picture's own cells spell theirs.
        // swiftlint:disable:next framework_colour_literal
        let id = Color.rgb(UInt8((copy.id >> 16) & 0xFF), UInt8((copy.id >> 8) & 0xFF), UInt8(copy.id & 0xFF))
        drawn.foreground = id
        drawn.style = drawn.style.settingForeground(id, depth: .truecolor)
        // The copy takes the layer's field into its own pixels; its clear ones
        // show the cell's field, which takes it here.
        if let average, average.alpha < 255,
            paints.contains(where: { $0.fraction > 0 && $0.colour.rgbComponents != nil }), let under = behindPicture()
        {
            drawn.background = under
            drawn.style = drawn.style.settingBackground(under)
        }
        return drawn
    }

    /// Mixes the ink of `cell`, a glyph drawn over a picture, toward `ground`,
    /// the average colour of the picture's copy there, by as much as `alpha`
    /// takes from it: the layer's alpha and the ink's own, as one coverage.
    ///
    /// The two multiply because both are over the one colour: the average is
    /// the field the glyph is drawn on and all that is behind it, where over
    /// another layer's glyph (`blendLayer`) they are two colours. Unchanged at
    /// full strength, and for a glyph naming no ink where `defaultForeground`
    /// is not known.
    private static func fadeInk(
        of cell: inout RowCell, toward ground: Color, alpha: CellAlpha, defaultForeground: Color?
    ) {
        let strength = alpha.layer * alpha.ink
        guard strength < 1, let ink = cell.foreground ?? defaultForeground else { return }
        let faded = mixing(ink, strength, over: ground, in: alpha)
        cell.foreground = faded
        cell.style = cell.style.settingForeground(faded)
    }
}
