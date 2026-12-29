//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalGraphicsSupport.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - Whether this terminal draws pictures

extension TerminalClient {

    /// What the startup handshake was told, or `nil` if it never ran — no
    /// terminal, an answer already forced, or a host measured to print APC.
    ///
    /// Deliberately determined by a live handshake rather than a static host
    /// table.
    ///
    /// Kept because "never asked" and "asked, and told no" are different
    /// facts about a terminal and a diagnostic has to be able to tell them
    /// apart — ``graphicsSupported`` collapses both to `false`, which is right
    /// for rendering and useless for reporting. Read-only: the way to change
    /// the answer is ``graphicsSupport``.
    @MainActor package private(set) static var detectedGraphics: Bool?

    /// What the handshake said to its second question — whether a deflated
    /// transmission (`o=z`) is understood — or `nil` if it never ran.
    ///
    /// Asked in the same exchange as ``detectedGraphics`` and kept apart
    /// from it, because a host can draw placements and still not take them
    /// compressed; the two are separate facts about a terminal, reported
    /// separately.
    @MainActor package private(set) static var detectedGraphicsCompression: Bool?

    /// What the handshake said to its third question — whether the terminal
    /// places a picture at the cursor, as a Kitty classic placement — or `nil`
    /// if it never ran.
    @MainActor static var detectedClassicPlacements: Bool?
    /// What the handshake made of adding a frame to a picture, or `nil` if it never ran.
    @MainActor static var detectedGraphicsPlayback: Bool?
    /// What the handshake made of drawing over part of a picture, or `nil` if it never ran.
    @MainActor static var detectedPictureEdits: Bool?

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_GRAPHICS`, since only they can see a wrong yes.
    // An app writes `.terminalGraphics(false)`.
    /// Force the answer for the terminal in front of you, whatever was
    /// detected.
    ///
    /// `true` is for a terminal that supports placements but could not be
    /// asked — the handshake is skipped inside a host known to print APC, and
    /// under a multiplexer that swallows it. `false` turns pictures off for a
    /// terminal that has them. An app that wants the glyph renderer's look
    /// writes `.terminalGraphics(false)` instead.
    ///
    /// `nil` (the default) means "use the handshake", unless `TUI_GRAPHICS`
    /// is set — `1` for on, `0` for off — which is how a user answers for
    /// their own terminal without the application knowing anything about it,
    /// and how the round trip is skipped entirely.
    @MainActor package static var graphicsSupport: Bool? {
        didSet {
            guard graphicsSupport != oldValue else { return }
            applyGraphicsSupport()
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_GRAPHICS_COMPRESSION`, since only they can see a wrong yes.
    /// Force whether transmissions are deflated, whatever was detected.
    ///
    /// The same three-way ladder as ``graphicsSupport`` — this, then
    /// `TUI_GRAPHICS_COMPRESSION` (`1` or `0`), then the handshake — and
    /// it can only ever turn compression ON where pictures are on at all and
    /// a zlib was found: `true` on a host with no `libz` still sends raw
    /// pixels, because there is nothing to deflate with. Off is the answer to
    /// give a terminal that acknowledged the probe and then drew nothing.
    @MainActor static var graphicsCompressionSupport: Bool? {
        didSet {
            guard graphicsCompressionSupport != oldValue else { return }
            applyGraphicsSupport()
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_GRAPHICS_PLAYBACK`, since only they can see a wrong yes.
    /// Force whether a picture's frames are handed to the terminal to play, where
    /// pictures go by placeholders.
    @MainActor static var graphicsPlaybackSupport: Bool? {
        didSet {
            guard graphicsPlaybackSupport != oldValue else { return }
            applyGraphicsSupport()
        }
    }

    /// Publishes ``graphicsSupported`` to
    /// ``KittyGraphics/isSupported``, which is what the render path
    /// actually reads.
    ///
    /// The twin of ``applyHyperlinkSupport()``, for the same reason: the
    /// question is answered here, on the main actor, where the terminal can be
    /// asked; the answer is read from a render path that cannot ask anything.
    @MainActor
    package static func applyGraphicsSupport() {
        let sixel = sixelInUse
        KittyGraphics.drawsPicturesBySixel = sixel
        KittyGraphics.sixelStripRegisters =
            sixel ? sixelStripRegisters(profile: current.profile.id, registers: detectedSixelRegisters) : nil
        KittyGraphics.isSupported = graphicsSupported
        KittyGraphics.isCompressionSupported = graphicsCompressionSupported && !sixel
        KittyGraphics.isHairlineSupported = hairlinesSupported && !sixel
        // Sixel builds on the classic path: cells become marks at the writer, and the
        // store keeps a picture's own pixels.
        let classic = (graphicsSupported && classicPlacementsInUse) || sixel
        KittyGraphics.drawsPicturesByClassicPlacement = classic
        KittyGraphics.classicPlacementsCrop = !sixel && classicPlacementsCrop(program: current.program)
        // The two layers name their placements alike, so one image's could
        // collide, and a host with no placeholders stands a glyph on the average
        // colour as a host with neither does.
        KittyGraphics.isPictureUnderTextSupported = picturesUnderTextSupported && !classic
        KittyGraphics.playsFramesItself = graphicsPlaybackSupported && !classic
        KittyGraphics.editsPictures = pictureEditsSupported && !classic
    }

    /// Whether this terminal's pictures are drawn by classic placements: see
    /// ``classicPlacementsInUse(override:environment:detectedPlacement:detectedClassic:)``.
    @MainActor static var classicPlacementsInUse: Bool {
        classicPlacementsInUse(
            override: graphicsSupport, environment: ProcessInfo.processInfo.environment,
            detectedPlacement: detectedGraphics, detectedClassic: detectedClassicPlacements)
    }

    /// Whether pictures go by classic placement, posed on its inputs: the
    /// override's `false`, then `TUI_GRAPHICS` (`classic` to ask for them on any
    /// host, `1` and `0` for no classic placement), then the handshake: a host
    /// that placed one and has no virtual placement. Placeholders win where
    /// there are both, since a picture made of cells is what a terminal clips,
    /// covers and scrolls by itself.
    static func classicPlacementsInUse(
        override: Bool?, environment: [String: String], detectedPlacement: Bool?, detectedClassic: Bool?
    ) -> Bool {
        if override == false { return false }
        switch environment["TUI_GRAPHICS"] {
        case "classic": return true
        case "1", "0", "sixel": return false
        default: return detectedPlacement != true && detectedClassic == true
        }
    }

    /// Whether `program` honours a classic placement's source rectangle: every
    /// host but Warp, measured to draw the whole picture for every crop. No
    /// reply shows it, so it is a table; a host not in it takes the protocol's word.
    static func classicPlacementsCrop(program: Program) -> Bool {
        program != .warp
    }

    // WezTerm 20240203 and xterm 414 measured 2026-12-29 (`sixel_strip_probe.py`).
    /// How many colour registers a picture's strips have to fit, or `nil` where a Sixel picture is sent whole.
    ///
    /// Strips are for a host measured to put one Sixel picture against the next with no gap, overlap or change of
    /// colour, known by its profile's `id`, and only once it has said how many `registers` it has: a person can give
    /// xterm fewer.
    static func sixelStripRegisters(profile id: String, registers: Int?) -> Int? {
        ["wezterm", "xterm"].contains(id) ? registers : nil
    }

    // Not public. Could be public, or better an environment value, if an app needs to know whether pictures
    // will draw before it lays out.
    /// Whether the terminal painting this app's output draws pictures — the
    /// override, then the environment, then the handshake, whichever kind of
    /// placement it said yes to.
    ///
    /// Unlike ``hyperlinksSupported`` this does **not** read through
    /// ``effective``, so ``simulated`` does not change it. Simulating Apple
    /// Terminal is a statement about which compensations to emit; it is not a
    /// claim that the terminal actually in front of the user has stopped being
    /// able to draw. The override is how a diagnostic turns pictures off.
    @MainActor package static var graphicsSupported: Bool {
        graphicsSupported(
            override: graphicsSupport, environment: ProcessInfo.processInfo.environment,
            detected: detectedPictures) || sixelInUse
    }

    /// What the handshake said to either question, or `nil` if it never ran.
    @MainActor static var detectedPictures: Bool? {
        detectedGraphics.map { $0 || detectedClassicPlacements == true }
    }

    /// The ladder behind ``graphicsSupported``, posed on its inputs — the
    /// shape `ColorDepth.detect(environment:)` has — so it can be asked without
    /// setting anything a whole process reads. It takes no program, which is
    /// the asymmetry with `hyperlinksSupported(override:environment:program:)`
    /// described above.
    static func graphicsSupported(
        override: Bool?, environment: [String: String], detected: Bool?
    ) -> Bool {
        if let override { return override }
        switch environment["TUI_GRAPHICS"] {
        case "1", "classic", "sixel": return true
        case "0": return false
        default: return detected ?? false
        }
    }

    /// Whether transmissions to this terminal are deflated: pictures at all,
    /// then the override, the environment, the handshake — and a system zlib
    /// available to deflate them.
    @MainActor package static var graphicsCompressionSupported: Bool {
        guard graphicsSupported, SystemZlib.isAvailable else { return false }
        if let graphicsCompressionSupport { return graphicsCompressionSupport }
        switch ProcessInfo.processInfo.environment["TUI_GRAPHICS_COMPRESSION"] {
        case "1": return true
        case "0": return false
        default: return detectedGraphicsCompression ?? false
        }
    }

    // See `Terminal compatibility survey.md`.
    /// Whether the handshake's answer is taken for playing frames, or only an
    /// explicit `TUI_GRAPHICS_PLAYBACK=1` or ``graphicsPlaybackSupport`` turns it on.
    ///
    /// `false` until someone has seen it draw: Ghostty 1.4.0 adds the frame and says
    /// which, and its source plays them, but an `OK` has misled this project before
    /// and nobody has looked at the pixels.
    /// Seeing panels B, C and F of `animation_probe.py` move on Ghostty is what would
    /// change this line.
    static let playbackTrustsHandshake = false

    /// Whether an animated picture's frames are handed to the terminal to play:
    /// pictures at all, then the override, `TUI_GRAPHICS_PLAYBACK` (`1` or `0`),
    /// then the handshake (where enabled).
    ///
    /// Off with `0` is the answer to give a terminal that said so and then drew
    /// nothing, as ``graphicsCompressionSupport`` has it.
    @MainActor package static var graphicsPlaybackSupported: Bool {
        graphicsPlaybackSupported(
            pictures: graphicsSupported, override: graphicsPlaybackSupport,
            environment: ProcessInfo.processInfo.environment,
            detected: playbackTrustsHandshake ? detectedGraphicsPlayback : false)
    }

    /// The ladder behind ``graphicsPlaybackSupported``, posed on its inputs.
    static func graphicsPlaybackSupported(
        pictures: Bool, override: Bool?, environment: [String: String], detected: Bool?
    ) -> Bool {
        guard pictures else { return false }
        if let override { return override }
        switch environment["TUI_GRAPHICS_PLAYBACK"] {
        case "1": return true
        case "0": return false
        default: return detected ?? false
        }
    }

    // The survey's "Kitty graphics animation" has what each terminal answers, and what is
    // and isn't known of what it draws.
    /// Whether the handshake's answer is taken for editing a picture where it stands, or
    /// only an explicit `TUI_GRAPHICS_EDITS=1` turns it on.
    ///
    /// `true` since `picture_edit_probe.py`'s card has been seen right on Ghostty's screen:
    /// an edit the terminal acknowledges and doesn't draw would be a picture that is wrong
    /// and stays so.
    static let pictureEditsTrustHandshake = true

    /// Whether part of a picture the terminal holds is changed where it stands rather than
    /// sent again as a new one: pictures at all, then `TUI_GRAPHICS_EDITS` (`1` or `0`),
    /// then the handshake, once ``pictureEditsTrustHandshake`` lets it.
    @MainActor static var pictureEditsSupported: Bool {
        pictureEditsSupported(
            pictures: graphicsSupported, environment: ProcessInfo.processInfo.environment,
            detected: pictureEditsTrustHandshake ? detectedPictureEdits : false)
    }

    /// The ladder behind ``pictureEditsSupported``, posed on its inputs.
    static func pictureEditsSupported(pictures: Bool, environment: [String: String], detected: Bool?) -> Bool {
        guard pictures else { return false }
        switch environment["TUI_GRAPHICS_EDITS"] {
        case "1": return true
        case "0": return false
        default: return detected ?? false
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_HAIRLINES`, since only they can see a wrong yes.
    // An app writes `.listSeparatorStyle(_:)`.
    /// Force whether `.hairline` list separators are drawn, whatever the
    /// measured table says: `true` to try them on a host nobody has measured
    /// (kitty, WezTerm) or one left out (iTerm2, whose pixel unit is unknown),
    /// `false` to keep a list's separators the rule lines of their own they
    /// are everywhere else.
    ///
    /// The same three-way ladder as ``graphicsSupport``: this, then
    /// `TUI_HAIRLINES` (`1` or `0`), then the table of measured hosts.
    @MainActor static var hairlineSupport: Bool? {
        didSet {
            guard hairlineSupport != oldValue else { return }
            applyGraphicsSupport()
        }
    }

    /// Whether the terminal reported its cell's size in pixels when the app
    /// started, which a hairline's crop is counted in. `nil` until asked.
    @MainActor package private(set) static var detectedCellPixels: Bool?

    /// Whether this terminal draws `.hairline` list separators — a Kitty
    /// classic placement along the boundary between two rows, taking no row —
    /// the override, then the environment, then the hosts measured to draw one.
    ///
    /// Read through ``TerminalClient/current`` rather than ``effective``, as
    /// ``graphicsSupported`` is: a simulated host changes the compensations,
    /// not what the terminal in front of the user can draw.
    @MainActor package static var hairlinesSupported: Bool {
        hairlinesSupported(
            override: hairlineSupport, environment: ProcessInfo.processInfo.environment,
            graphics: graphicsSupported, program: current.program, reportsCellPixels: detectedCellPixels ?? false)
    }

    // Measured 2026-10-08. See `Documentation/Terminals/Terminal compatibility survey.md`.
    /// The ladder behind ``hairlinesSupported``, posed on its inputs.
    ///
    /// The table is ONE host: Ghostty, measured on 1.3.1 to draw the line on
    /// the boundary, keep it through every rewrite TUI sends, delete it by
    /// id and hold it still at 60 Hz (`hairline_probe.py`). And
    /// only where the startup handshake said it places pictures, so a Ghostty
    /// that has them turned off is left alone, and where the terminal reported
    /// its cell's pixels, which the line's length is counted in. iTerm2 3.7.3
    /// drew the line too, in a pixel unit no query revealed, so a line there
    /// ends short of its row; kitty and WezTerm are unmeasured; Konsole hides
    /// the layer the line needs. Each is one `TUI_HAIRLINES=1` away from
    /// being tried.
    static func hairlinesSupported(
        override: Bool?, environment: [String: String], graphics: Bool, program: Program,
        reportsCellPixels: Bool
    ) -> Bool {
        if let override { return override }
        switch environment["TUI_HAIRLINES"] {
        case "1": return true
        case "0": return false
        default: return graphics && program == .ghostty && reportsCellPixels
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_PICTURES_UNDER_TEXT`, since only they can see a wrong yes.
    /// Force whether a glyph over a frosted picture stands on the picture,
    /// laid under the text by a Kitty classic placement, whatever the measured
    /// table says: `true` to try it on a host nobody has measured (kitty),
    /// `false` for the average-colour cells everywhere.
    ///
    /// The same ladder as ``hairlineSupport``: this, then
    /// `TUI_PICTURES_UNDER_TEXT` (`1` or `0`), then the measured hosts.
    @MainActor static var pictureUnderTextSupport: Bool? {
        didSet {
            guard pictureUnderTextSupport != oldValue else { return }
            applyGraphicsSupport()
        }
    }

    /// Whether this terminal draws a picture under a glyph — the override,
    /// then the environment, then the hosts measured to draw one.
    @MainActor package static var picturesUnderTextSupported: Bool {
        picturesUnderTextSupported(
            override: pictureUnderTextSupport, environment: ProcessInfo.processInfo.environment,
            graphics: graphicsSupported, program: current.program)
    }

    // Measured 2026-10-26; see "Terminal graphics protocols" §14.5.
    /// The ladder behind ``picturesUnderTextSupported``, posed on its inputs.
    ///
    /// The table is ONE host: Ghostty, measured on 1.3.1 to draw a classic
    /// placement at `z=-1` below the glyphs and above a cell's default field
    /// (`frost_over_image_card.py`'s panel D), and only where the
    /// startup handshake said it places pictures at all. iTerm2 3.7.6 refuses
    /// the placement and orders `z` otherwise; kitty is unmeasured.
    static func picturesUnderTextSupported(
        override: Bool?, environment: [String: String], graphics: Bool, program: Program
    ) -> Bool {
        if let override { return override }
        switch environment["TUI_PICTURES_UNDER_TEXT"] {
        case "1": return true
        case "0": return false
        default: return graphics && program == .ghostty
        }
    }

    /// Runs the startup handshake, if its answer is not already known, and
    /// publishes the result.
    ///
    /// Skips the round trip whenever something has already decided — an
    /// override, or `TUI_GRAPHICS` — because the exchange costs a terminal
    /// round trip at startup and there is no reason to pay it for an answer
    /// nobody will read.
    ///
    /// - Parameter terminal: the terminal to ask. It owns stdin and the raw
    ///   mode the reply depends on.
    @MainActor
    static func detectGraphics(using terminal: Terminal) {
        defer { applyGraphicsSupport() }
        detectedCellPixels = terminal.cellPixelSize() != nil
        guard graphicsSupport == nil else { return }
        let forced = ProcessInfo.processInfo.environment["TUI_GRAPHICS"]
        guard forced != "0" else { return }
        if forced != "1", forced != "classic", forced != "sixel" {
            let answers = terminal.queryGraphicsSupport()
            detectedGraphics = answers.placement
            detectedGraphicsCompression = answers.compression
            detectedClassicPlacements = answers.classicPlacement
            detectedGraphicsPlayback = answers.framePlayback
            detectedPictureEdits = answers.pictureEdits
        }
        // A host the person named was not asked who it is, so not this either:
        // asked here, and only of one with no Kitty, so that one with Kitty pays
        // nothing.
        if detectedPictures == false, current.primaryDeviceAttributes == nil, !TerminalHost.isTmux {
            detectedPrimaryAttributes = terminal.queryPrimaryAttributes()
        }
        // Only of a host that will draw by it, so no other pays a round trip.
        if sixelInUse { (detectedSixelRegisters, detectedSixelCell) = terminal.querySixelGeometry() }
    }
}
