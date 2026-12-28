//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+ModalVeil.swift
//
//  The page behind a sheet or an alert: all of it still there, every glyph
//  and colour, faded toward the overlay colour, and inert.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

extension FrameBuffer {
    // The owner, 2026-10-28, from a comparison of 50%, 35% and 25%, with and without colour
    // taken out; half was still a little bright.
    /// How much of the page a modal leaves showing: each cell's colours go
    /// this far from the overlay colour back toward their own (after
    /// ``modalVeilSaturation`` has taken colour out of them). A quarter: with
    /// the colour taken out, the page's borders, bars and text still read on a
    /// careful look, and nothing on it competes with the modal's own colours.
    /// Half was still a little bright.
    @usableFromInline package static let modalVeilOpacity = 0.25

    /// How much of its colour each of the page's colours keeps behind a modal,
    /// before it is faded by ``modalVeilOpacity``: 40%, so it recedes without
    /// going darker, toward the grey it reads as (Rec. 709, as
    /// `.saturation(_:)` takes colour out).
    @usableFromInline package static let modalVeilSaturation = 0.4

    /// What the veil does to a picture's pixels: ``modalVeilSaturation``'s
    /// colour taken out, then mixed toward `scrim` as ``modalVeilOpacity``
    /// veils a colour, in linear light (`Color.compositing(_:over:)`).
    package static func modalVeilTransform(toward scrim: (red: UInt8, green: UInt8, blue: UInt8)) -> ImageTransform {
        ImageTransform(greying: 1 - modalVeilSaturation).followed(
            by: ImageTransform(blurs: false, toward: scrim, fraction: 1 - modalVeilOpacity, linearLight: true))
    }

    // The owner, 2026-10-25: keep the page mostly the same, but plainly deactivated and
    // inaccessible.
    // Not public. Could be public if a presentation of an app's own needs to veil the page behind it as a sheet
    // does.
    /// The backdrop behind a modal: this page's colours muted to
    /// ``modalVeilSaturation`` and faded to ``modalVeilOpacity`` over `scrim`,
    /// every glyph kept, and nothing on it reachable.
    ///
    /// What a sheet or an alert covers stays what it was, visibly deactivated:
    /// pictures drawn in text cells, charts, coloured text and borders all
    /// keep their shapes, and their colours move toward `scrim`: the page
    /// stays mostly the same, but plainly deactivated and inaccessible. The
    /// flatten that did this before
    /// (``dimmedAsBackdrop(foreground:background:)``) redrew every row as text
    /// in two colours, and dropped block and line glyphs as ornaments, so a
    /// picture drawn in blocks, or a bar, came out as blank cells. It still
    /// draws `.dimmed()`, which asks for exactly that look.
    ///
    /// The fade is a rewrite of the colours each row names, as `.saturation`
    /// and the other colour effects rewrite them (`SGRColorRewrite`): each
    /// colour moves to `saturated(keeping: modalVeilSaturation)` and then
    /// `compositing(modalVeilOpacity, over: scrim)`, the blend the opacity
    /// resolution makes, and every glyph and attribute stays. A
    /// row starts in the veiled default colours, and every reset restates
    /// them, so text in the terminal's own colours fades too. A run (a
    /// spinner, a pulse) is rewritten frame by frame with its row, so the page
    /// keeps moving. A row holding a terminal-graphics picture is passed over:
    /// its foreground is the image's id, not a colour. Where the scrim is the
    /// terminal's own background, not yet reported, there is nothing to blend
    /// toward, and the page is drawn faint (SGR 2) instead, restated after
    /// every escape that ends it: a reset, and the SGR 22 that closes a bold
    /// run (a table's bold cell).
    ///
    /// Not the opacity resolution itself, which this first was: a region over
    /// the whole page resolved cell by cell, contests and all, every frame a
    /// sheet was up, made a frame with a sheet open 40-60% dearer (Stress
    /// `session/notes` +39.9%, `session/inbox-sheet` +62.5%), for an answer
    /// that is one colour mapping. Every cell here is over nothing, so no
    /// contest can arise, and a page names few colours, so each is blended once.
    ///
    /// The page's own translucent views are resolved first, against `surface`,
    /// the colour they were drawn over, so a fade in the page is spent against
    /// the page rather than the scrim.
    ///
    /// Hit-test regions are dropped, as the flatten dropped them: the page is
    /// inert while the modal is up. Pending overlays ride through, since
    /// anything still to be drawn above the backdrop must not vanish.
    ///
    /// - Parameters:
    ///   - scrim: The colour the page fades toward: the palette's overlay
    ///     background.
    ///   - surface: The page's own background, which its translucent views
    ///     were drawn over, and what its default background means.
    ///   - palette: Resolves the colours.
    /// - Returns: The veiled page.
    @usableFromInline
    package func veiledAsBackdrop(by scrim: Color, surface: Color, palette: any Palette) -> FrameBuffer {
        veiledAsBackdrop(by: scrim, surface: surface, palette: palette, images: nil)
    }

    /// ``veiledAsBackdrop(by:surface:palette:)`` knowing the pictures the app has
    /// put in the terminal: a picture on the page draws a copy of itself veiled as
    /// the page's colours are, toward `scrim` in linear light
    /// (`OpacityBlend+Pictures.swift`), where without them it keeps its own
    /// brightness. What the screen root runs.
    ///
    /// - Parameter rows: What this veil made of each row the last time it was
    ///   drawn, to answer a row that has not changed from without rewriting it,
    ///   and to keep this one's for the next frame (``OpacityRowReuse``). `nil`
    ///   rewrites every row.
    package func veiledAsBackdrop(
        by scrim: Color, surface: Color, palette: any Palette, images: TerminalImageStore?,
        reusing rows: OpacityRowReuse? = nil
    ) -> FrameBuffer {
        guard !isEmpty else { return self }
        let scrim = scrim.resolve(with: palette).opaqueSpelling
        let surface = surface.resolve(with: palette)
        let ink = palette.foreground.resolve(with: palette)
        var page = opacityRegions.isEmpty ? self : resolvingOpacity(surface: surface, palette: palette, images: images)
        var veil = Veil(scrim: scrim)
        let depth = ColorDepth.current
        // Where the scrim has no RGB (the terminal's own background, not yet
        // reported) nothing can be blended toward it: the page is drawn faint
        // (SGR 2) instead, which every terminal can do without knowing its
        // colours.
        let faint = scrim.rgbComponents == nil
        let pictureTransform = scrim.rgbComponents.map { Self.modalVeilTransform(toward: $0) }
        let veiledInk = faint ? ink : veil.legible(ink, over: surface, depth: depth)
        let inkCodes = faint ? ["2"] : veiledInk.foregroundCodes(depth: depth)
        let fieldCodes = faint ? [] : veil[surface].backgroundCodes(depth: depth)
        let lineDefaults = "\u{1B}[" + (inkCodes + fieldCodes).joined(separator: ";") + "m"
        let frameDefaults = "\u{1B}[" + inkCodes.joined(separator: ";") + "m"
        // A row and a run's records of what is under it start in the veiled
        // defaults, field included. A run's frame does not: it is spliced into
        // its row, and a field it does not name is the row's (its records), so
        // stating one would draw the frame on it instead.
        func veiled(_ line: String, startingWith defaults: String?, afterAReset restated: String) -> String {
            let drawsPictures = KittyGraphics.containsPlaceholder(line)
            // A picture's cells name the image in their foreground: without the
            // store there is nothing to veil them with, so the row keeps its own.
            guard !drawsPictures || (images != nil && !faint) else { return line }
            var result = defaults ?? ""
            // Where the row draws a picture, the ink in force, to read each
            // picture cell's image by.
            var state = SGRState()
            var active = Veil.LineState(foreground: ink, background: surface, emittedForeground: veiledInk)
            // While inside a run of placeholder cells from one image, its derived
            // copy's foreground SGR is already active, so subsequent cells append
            // their placeholder glyph directly and restore the row's ink once at
            // the end of the run rather than after every cell.
            var activePictureSource: SGRState.Colour?
            func endPictureRun() {
                guard activePictureSource != nil else { return }
                activePictureSource = nil
                // Put the row's ink back once for whatever follows the run:
                // its ink alone, since the picture left the row's veiled field
                // in force.
                let ink = state.settingBackground(nil)
                result += "\u{1B}[39m" + ink.rendered
            }
            result.reserveCapacity(line.utf8.count + restated.utf8.count * 2)
            line.forEachANSISegment { segment in
                switch segment {
                case .visible(let character):
                    if drawsPictures, let images, let pictureTransform,
                        character.unicodeScalars.first == .terminalImagePlaceholder,
                        let foreground = state.foregroundColour
                    {
                        if activePictureSource == foreground {
                            result.append(character)
                        } else if let copyID = Self.veiledPictureCopyID(
                            character, ink: foreground, transform: pictureTransform, store: images)
                        {
                            // The store's own id: 24 bits, as the cell's foreground can name.
                            assert(copyID <= KittyGraphics.maximumImageID, "a veiled copy's id is past 24 bits")
                            result += KittyGraphics.idForeground(copyID)
                            result.append(character)
                            activePictureSource = foreground
                        } else {
                            endPictureRun()
                            result.append(character)
                        }
                    } else {
                        endPictureRun()
                        result.append(character)
                    }
                // A rendered line's escape segment, not a colour: the rule
                // matches `.ansi(` wherever it is written.
                // swiftlint:disable:next framework_colour_literal
                case .ansi(let sequence, _):
                    endPictureRun()
                    if drawsPictures { state.apply(sequence) }
                    result += veil.rewriting(
                        sequence, state: &active, defaultForeground: ink, defaultBackground: surface,
                        faint: faint, defaults: defaults, afterAReset: restated, fieldCodes: fieldCodes, depth: depth,
                        keepsUnderline: drawsPictures)
                }
                return true
            }
            endPictureRun()
            return result
        }
        let row = { (line: String) in veiled(line, startingWith: lineDefaults, afterAReset: lineDefaults) }
        var lines = page.lines
        if let rows {
            // A row's rewrite reads its line and these alone (the scrim decides
            // `faint`, and with the ink, the surface and the depth every escape
            // above), but for a picture's cells, which the reuse never keeps.
            rows.rewritingEvery(
                &lines,
                under: OpacityRowReuse.Inputs(
                    surface: surface, defaultForeground: ink, statingTheSurface: false,
                    fillingStatedTerminalField: false, scrim: scrim),
                with: row)
        } else {
            lines = lines.map(row)
        }
        page = page.replacingLines(
            lines, width: page.width, uniformWidth: page.linesAreUniformWidth, lineWidths: page.lineWidths)
        // As `restyleRuns` does, but with the frame's rewrite apart from the
        // records'.
        page.animatedCells = page.animatedCells.map { run in
            let style = run.groundStyle
            let frames = run.frames.map {
                veiled(style.map($0.restatingGroundStyle) ?? $0, startingWith: faint ? frameDefaults : nil,
                       afterAReset: frameDefaults)
            }
            return run.replacingFrames(frames, alpha: run.alpha).paintingGround(row)
        }
        page.hitTestRegions = []
        page.overlays = overlays
        return page
    }
}

extension FrameBuffer {
    /// The derived image ID drawing a veiled copy of the picture `character`
    /// names in `ink`, or `nil` where `character` is no picture's.
    fileprivate static func veiledPictureCopyID(
        _ character: Character, ink: SGRState.Colour, transform: ImageTransform, store: TerminalImageStore
    ) -> KittyGraphics.ImageID? {
        // A pattern reading the ink's channels, not a colour this draws with.
        // swiftlint:disable:next framework_colour_literal
        guard case .rgb(let red, let green, let blue) = ink,
            let picture = KittyGraphics.placeholderCell(
                character, foreground: (UInt8(clamping: red), UInt8(clamping: green), UInt8(clamping: blue)))
        else { return nil }
        return store.derived(picture, by: transform)?.id
    }
}

/// Each colour a page names, veiled: blended once, then looked up. A page names
/// a few dozen colours over thousands of cells.
private struct Veil {
    struct LineState {
        var foreground: Color
        var background: Color
        var emittedForeground: Color
    }

    private struct Pair: Hashable {
        let foreground: Color
        let background: Color
        let depth: ColorDepth
    }

    let scrim: Color
    private var memo: [Color: Color] = [:]
    private var pairMemo: [Pair: Color] = [:]

    init(scrim: Color) { self.scrim = scrim }

    /// A state with faint (SGR 2) in force and nothing else: what a faint row's
    /// escape is folded into, to see whether it leaves faint on.
    private static let faintAlone: SGRState = {
        var state = SGRState()
        state.apply("\u{1B}[2m")
        return state
    }()

    subscript(colour: Color) -> Color {
        mutating get {
            if let known = memo[colour] { return known }
            let veiled = colour.saturated(keeping: FrameBuffer.modalVeilSaturation)
                .compositing(FrameBuffer.modalVeilOpacity, over: scrim).opaqueSpelling
            memo[colour] = veiled
            return veiled
        }
    }

    /// Rewrites `sequence`, tracking the active foreground and background in
    /// `state` and restating defaults after a reset.
    mutating func rewriting(  // swiftlint:disable:this function_parameter_count
        _ sequence: String, state: inout LineState, defaultForeground ink: Color, defaultBackground surface: Color,
        faint: Bool, defaults: String?, afterAReset restated: String, fieldCodes: [String], depth: ColorDepth,
        keepsUnderline: Bool
    ) -> String {
        guard !faint else {
            // Faint is restated after whatever the row's escape does to it, read
            // as `SGRState` reads it: a reset clears it, and so does SGR 22
            // (normal intensity), which ends a bold run — a table's
            // `ESC[22;39m` — and takes faint with it. Not a colour reading,
            // which saw only the reset and let the rest of such a row draw at
            // full strength behind the modal. Not the table's to change either:
            // 22 is how any row says "bold off", an app's own text included.
            var state = Self.faintAlone
            state.apply(sequence)
            return state.isFaint ? sequence : sequence + restated
        }
        var setsForeground = false
        var setsBackground = false
        SGRColorRewrite.readingColors(sequence) { slot, color in
            switch slot {
            case .reset:
                state = LineState(foreground: ink, background: surface, emittedForeground: state.emittedForeground)
                setsForeground = false
                setsBackground = false
            case .foreground:
                state.foreground = color ?? ink
                setsForeground = true
            case .background:
                state.background = color ?? surface
                setsBackground = true
            case .underline:
                break
            }
        }
        var reset = false
        var newlyEmittedForeground: Color?
        let background = state.background
        var result = SGRColorRewrite.rewritingSGR(
            sequence, defaultForeground: ink, defaultBackground: surface, keepsUnderline: keepsUnderline,
            transform: { self.legible($0, over: background, depth: depth) },
            emitted: { slot, color in
                switch slot {
                case .reset: reset = true
                case .foreground: newlyEmittedForeground = color
                case .background, .underline: break
                }
            })
        if let newlyEmittedForeground {
            state.emittedForeground = newlyEmittedForeground
        }
        if reset, !setsForeground, !setsBackground {
            result += restated
            state.emittedForeground = legible(ink, over: surface, depth: depth)
        } else if setsBackground, !setsForeground {
            let adjusted = legible(state.foreground, over: background, depth: depth)
            if reset || adjusted != state.emittedForeground {
                let codes = adjusted.foregroundCodes(depth: depth)
                if !codes.isEmpty { result += "\u{1B}[" + codes.joined(separator: ";") + "m" }
                state.emittedForeground = adjusted
            }
        } else if reset, setsForeground, !setsBackground, defaults != nil, !fieldCodes.isEmpty {
            result += "\u{1B}[" + fieldCodes.joined(separator: ";") + "m"
        }
        return result
    }

    /// `colour` veiled over `background` so that when the two were distinct at
    /// `depth` before veiling, they do not quantise to the same entry after it
    /// (e.g. a button's label and face both landing on the darkest cube entry of
    /// their hue at 256 colours).
    mutating func legible(_ colour: Color, over background: Color, depth: ColorDepth) -> Color {
        let veiled = self[colour]
        guard depth == .palette256 || depth == .basic16 else { return veiled }
        let key = Pair(foreground: colour, background: background, depth: depth)
        if let known = pairMemo[key] { return known }
        let shownBg = self[background].downsampled(to: depth)
        guard veiled.downsampled(to: depth) == shownBg,
            colour.downsampled(to: depth) != background.downsampled(to: depth)
        else {
            pairMemo[key] = veiled
            return veiled
        }
        let muted = colour.saturated(keeping: FrameBuffer.modalVeilSaturation)
        for step in 1...16 {
            let alpha = FrameBuffer.modalVeilOpacity + (1 - FrameBuffer.modalVeilOpacity) * Double(step) / 16
            let candidate = muted.compositing(alpha, over: scrim).opaqueSpelling
            if candidate.downsampled(to: depth) != shownBg {
                pairMemo[key] = candidate
                return candidate
            }
        }
        for step in 1...16 {
            let candidate = colour.compositing(Double(step) / 16, over: muted).opaqueSpelling
            if candidate.downsampled(to: depth) != shownBg {
                pairMemo[key] = candidate
                return candidate
            }
        }
        pairMemo[key] = colour
        return colour
    }
}
