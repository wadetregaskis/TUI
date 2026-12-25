//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelection+Frame.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - The frame

extension ScreenSelection {
    /// Takes in the frame's page, before the layers over it are composited:
    /// keeps its lines for the next selection, and, while there is one,
    /// follows it and draws its highlight.
    ///
    /// - A resize clears the selection: the cells it named are gone. Only the
    ///   width says so; the content area's height also moves with the status
    ///   bar's rows, which is no reason to lose a selection.
    /// - A selection being made follows the screen, as a terminal's does.
    /// - A finished one keeps its text, and its highlight goes when the cells
    ///   under it no longer read that text. Where the content area is where
    ///   the highlight was last drawn, the cells themselves changed — a log
    ///   scrolled on, a spinner turned — and it is gone for good: a highlight
    ///   that came back whenever they read the text again blinked over a
    ///   cycling line, its keys with it, and an equal line scrolling into
    ///   place revived a selection long gone. Such a selection is dropped,
    ///   so no later frame pays to read its cells, unless its own menu is
    ///   open over it. Where the content area moved —
    ///   a status-bar tooltip's row, a copy's line, taking a row from a
    ///   centred page — the page moved under it, and it comes back, keys and
    ///   all, when the area is back and the cells read the text again.
    /// - A presentation that comes or goes over it — a sheet, an alert, an
    ///   open menu — clears it too: what is under a modal's backdrop is not
    ///   the user's to copy, and its keys are the presentation's. The
    ///   selection's own menu is the exception.
    ///
    /// While a sheet, a cover or an alert is up, `buffer` is the page with it
    /// composited: what is selected then is on the surface, and keeps to it
    /// (``ScreenSelection/area(at:)``).
    ///
    /// `top` is the screen row the page is drawn from, below the window's top
    /// bar; `presented` what is presented over the page, the selection's menu
    /// apart; `underPresentation` whether what is holds the focus, which a menu
    /// of the menu bar's does with nothing in `presented`.
    @MainActor
    func takeFrame(
        _ buffer: FrameBuffer, width: Int, palette: any Palette, top: Int = 0,
        underPresentation: Bool = false, presented: [PresentedSurface] = []
    ) -> FrameBuffer {
        let resized = width != frameWidth
        let changedPresentation = presented != self.presented
        self.presented = presented
        pageIsCovered = underPresentation
        frameLines = buffer.lines
        frameRegions = buffer.hitTestRegions
        let marker = presented.isEmpty ? nil : frameRegions.lastIndex { $0.handlerID == .presentedSurface }
        surface = marker.map { frameRegions[$0] }
        // The page's texts under a surface aren't on it.
        if underPresentation, let marker { frameRegions.removeSubrange(..<marker) }
        frameWidth = width
        frameTop = top
        guard var selection = selectionForFrame else { return buffer }
        // One on a notification reads the notification
        // (``highlighting(_:in:palette:)-(Toast,_,_)``), which what comes and
        // goes under it doesn't change.
        guard selection.toast == nil else { return buffer }
        let isCovered = underPresentation && surface == nil && menuAnchor == nil
        if resized || changedPresentation || isCovered {
            clear()
            return buffer
        }
        // Gone for good, its menu still open over it (below): nothing to
        // follow, and no cells to read again.
        guard selection.isMaking || selection.shownIn != nil else { return buffer }
        // Share one row-cell cache between text verification and highlight drawing.
        var cellCache: [Int: [Character?]] = [:]
        func cellsOf(_ row: Int) -> [Character?] {
            if let cached = cellCache[row] { return cached }
            let cells = row >= 0 && row < frameLines.count ? Self.cells(of: frameLines[row]) : []
            cellCache[row] = cells
            return cells
        }
        let area = contentArea
        if selection.isMaking {
            selection.text = Self.text(of: selection, cells: cellsOf)
            selection.shownIn = area
            markTextFresh()
            clearVerifiedLines()
        } else if let shownIn = selection.shownIn {
            let stillMatches =
                if selection.isHighlighted, area == shownIn, matchesVerifiedLines(for: selection, in: frameLines) {
                    true
                } else {
                    Self.text(of: selection, cells: cellsOf) == selection.text
                }
            if stillMatches, selection.isHighlighted || area == shownIn {
                selection.isHighlighted = true
                selection.shownIn = area
                recordVerifiedLines(for: selection, in: frameLines)
            } else {
                selection.isHighlighted = false
                clearVerifiedLines()
                // The page did not move: the cells changed under it. Gone for
                // good, so dropped, and no later frame reads its cells — unless
                // its own menu is open over it, whose Copy copies what was
                // selected; then it is kept, unread, until the menu goes.
                if area == shownIn {
                    guard menuAnchor != nil else {
                        clear()
                        return buffer
                    }
                    selection.shownIn = nil
                }
            }
        }
        selectionForFrame = selection
        guard selection.isHighlighted else { return buffer }
        return Self.highlighting(
            selection, in: buffer, palette: palette, frames: frameRegions.textFrames,
            pictures: frameRegions.pictureRects, cells: cellsOf)
    }
}

// MARK: - Drawing the highlight

extension ScreenSelection {
    /// `buffer` with `selection`'s cells drawn in the selection colours of the
    /// text inputs (``FieldTextLayout/selectionColors(palette:background:ink:)``), reverse video
    /// where the palette leaves the colours to the terminal.
    ///
    /// The cells it crosses that are drawn: the text frames it crosses
    /// (`frames`, read off the frame's `HitTestRegion.HandlerID.textFrame`
    /// regions), not the padding round them, with drawing that is no text
    /// taken as before (``highlightedSpans(of:frames:pictures:cells:)``).
    ///
    /// Except a picture's cells (`pictures`, read off the frame's
    /// `HitTestRegion.pictureCorners`): their glyphs and colours ARE the
    /// picture — a solid style's pixels are spaces on their colour, a fine
    /// style's two pixels a half block's two colours — so the selection
    /// colour is laid over them, translucent, rather than drawn in their place,
    /// which left a flat field of selection colour where a picture was, or
    /// half blocks scattered over one.
    ///
    /// Composited as a painted layer over the page, so the cells
    /// under it give up what they claimed there: an opacity region stops
    /// fading them, and an animated run stops redrawing them, as under a menu.
    @MainActor
    static func highlighting(
        _ selection: Selection, in buffer: FrameBuffer, palette: any Palette, frames: [CellRect] = [],
        pictures: [CellRect] = [], cells sharedCells: ((Int) -> [Character?])? = nil
    ) -> FrameBuffer {
        let colors = Self.selectionColors(palette: palette, background: nil)
            .resolved(with: palette)
        var style = TextStyle()
        style.foregroundColor = colors.isReversed ? colors.background : colors.foreground
        style.backgroundColor = colors.isReversed ? colors.foreground : colors.background
        style.isInverted = colors.isReversed
        let introducer = ANSIRenderer.styleSequence(for: style)

        var cache: [Int: [Character?]] = [:]
        func cellsOf(_ row: Int) -> [Character?] {
            if let sharedCells { return sharedCells(row) }
            if let cached = cache[row] { return cached }
            let cells = row >= 0 && row < buffer.lines.count ? Self.cells(of: buffer.lines[row]) : []
            cache[row] = cells
            return cells
        }
        // Rows with the same columns go in one layer: a stream selection is at
        // most three, a rectangle one.
        var result = buffer
        var band: (columns: Range<Int>, top: Int, lines: [String])?
        func flush() {
            guard let finished = band else { return }
            result = result.compositedResolvingOpacity(
                with: FrameBuffer(lines: finished.lines), at: (x: finished.columns.lowerBound, y: finished.top),
                palette: palette, overlayIsPainted: true)
            band = nil
        }
        /// The selected text of `columns`, in the selection's colours.
        func highlighted(_ columns: Range<Int>, of cells: [Character?]) -> String {
            var text = ""
            for column in columns {
                if column < cells.count {
                    if let character = cells[column] { text.append(character) }
                } else {
                    text.append(" ")
                }
            }
            return ANSIRenderer.wrap(text, in: introducer)
        }
        let spansByRow = highlightedSpans(of: selection, frames: frames, pictures: pictures, cells: cellsOf)
        for (row, spans) in spansByRow where row < buffer.lines.count {
            let cells = cellsOf(row)
            // A picture's cells on this row are tinted, and the text either
            // side of them highlighted as text, each a layer of its own; so is
            // each of a row's spans, where it keeps to more than one text.
            let split = pictures.isEmpty ? [] : spans.map { Self.splitting($0, onRow: row, by: pictures) }
            if spans.count > 1 || split.contains(where: { !$0.tinted.isEmpty }) {
                flush()
                for (index, span) in spans.enumerated() {
                    let (text, tinted) = split.isEmpty ? ([span], []) : split[index]
                    for segment in text {
                        result = result.compositedResolvingOpacity(
                            with: FrameBuffer(lines: [highlighted(segment, of: cells)]),
                            at: (x: segment.lowerBound, y: row), palette: palette, overlayIsPainted: true)
                    }
                    for span in tinted {
                        result = Self.tinting(span, onRow: row, of: result, colour: style.backgroundColor, palette: palette)
                    }
                }
                continue
            }
            let columns = spans[0]
            let line = highlighted(columns, of: cells)
            if let open = band, open.columns == columns, open.top + open.lines.count == row {
                band?.lines.append(line)
            } else {
                flush()
                band = (columns, row, [line])
            }
        }
        flush()
        return result
    }

    /// The share of the selection colour laid over a picture's cells: under
    /// half, so the picture's own glyphs still draw (`Opacity as composition`,
    /// the glyph contest), and enough to read as selected.
    static let pictureTint = 0.45

    /// `columns` of `row` split into what a picture covers and what it does
    /// not: the text segments, left to right, and the picture spans.
    static func splitting(
        _ columns: Range<Int>, onRow row: Int, by pictures: [CellRect]
    ) -> (text: [Range<Int>], tinted: [Range<Int>]) {
        // A loop, not a chain of closures: on Swift 6.4 the chain went over CI's
        // type-check budget.
        var tinted: [Range<Int>] = []
        for picture in pictures where row >= picture.y && row < picture.y + picture.height {
            let span = columns.clamped(to: picture.x..<(picture.x + picture.width))
            if !span.isEmpty { tinted.append(span) }
        }
        tinted.sort { $0.lowerBound < $1.lowerBound }
        guard !tinted.isEmpty else { return ([columns], []) }
        var text: [Range<Int>] = []
        var from = columns.lowerBound
        for span in tinted {
            if span.lowerBound > from { text.append(from..<span.lowerBound) }
            from = max(from, span.upperBound)
        }
        if from < columns.upperBound { text.append(from..<columns.upperBound) }
        return (text, tinted)
    }

    /// `buffer` with the selection colour laid over `span` of `row`, at
    /// ``pictureTint``: the cells keep their glyphs, and their colours move
    /// toward the selection's.
    @MainActor
    static func tinting(
        _ span: Range<Int>, onRow row: Int, of buffer: FrameBuffer, colour: Color?, palette: any Palette
    ) -> FrameBuffer {
        guard let colour, !span.isEmpty else { return buffer }
        var layer = FrameBuffer(lines: [
            ANSIRenderer.colorize(String.spaces(span.count), background: colour.opaqueSpelling)
        ])
        layer.opacityRegions = [
            OpacityRegion(offsetX: 0, offsetY: 0, width: span.count, height: 1, opacity: pictureTint)
        ]
        return buffer.compositedResolvingOpacity(
            with: layer, at: (x: span.lowerBound, y: row), palette: palette, overlayIsPainted: true)
    }
}
