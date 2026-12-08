//  🖥️ TUI — A Terminal UI framework for Swift
//  KittyGraphics+ClassicPlacements.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

// MARK: - Drawing an image at the cursor

extension KittyGraphics {

    // The thin line: `Documentation/Historical/Lists, tables and tabs/Stripes,
    // surfaces and separators.md`, its appendix on thin lines.
    /// The escape that draws image `id` at the cursor, as a **classic**
    /// placement: outside the cell grid, from the cursor cell's top-left
    /// corner, at the image's own pixel size, cropped to the top-left
    /// `sourceWidth` × `sourceHeight` pixels of it.
    ///
    /// The other half of the protocol from ``placement(id:columns:rows:)``,
    /// and NOT a substitute for it. A virtual placement is drawn by cells and
    /// so is clipped, scrolled and covered with them; this one is drawn where
    /// the cursor was when it was sent and stays there until it is deleted —
    /// whatever is drawn over it, whatever scrolls. It is for the one picture
    /// a cell cannot carry: a line thinner than a row, along the boundary
    /// between two. Whoever sends one owns keeping it where it belongs, and deleting it.
    ///
    /// The keys, and why each is spelled:
    ///
    /// - `p` always: the placement's own id, so that ``deletePlacement(id:placement:)``
    ///   can take away exactly this one, and so that sending it again with
    ///   the same `(i, p)` replaces it in place rather than adding a second
    ///   (the spec says without flicker; measured on Ghostty 1.3.1 and iTerm2
    ///   3.7.3 at 60 Hz).
    /// - `x=0,y=0,w,h` and no `c`/`r`: drawn at native size and cropped,
    ///   because hosts disagree on what `c` and `r` do to a picture that does
    ///   not fit them (the spec letterboxes, Ghostty and Konsole stretch), and
    ///   every host read crops.
    /// - `C=1`: the cursor stays where it was. TUI positions every write
    ///   with CUP anyway; this removes the scroll a placement on the bottom row
    ///   would otherwise cause.
    /// - `z`, never 0: iTerm2 draws `z=0` under the text and `z=-1` over a
    ///   cell's fill (its Metal passes; measured on 3.7.3), and the spec
    ///   orders `0` with neither, so a placement that asks for 0 is refused.
    /// - `q=2`, as on every command this framework writes outside the startup
    ///   handshake: an answer would arrive on stdin as typing.
    ///
    /// - Returns: the escape, or `""` for a request the protocol cannot
    ///   express: an id outside `1...maximumImageID`, a placement id of 0
    ///   (the protocol's word for "none"), a non-positive crop, or `z == 0`.
    package static func classicPlacement(
        id: ImageID, placement: UInt32, sourceWidth: Int, sourceHeight: Int, z: Int32
    ) -> String {
        guard id > 0, id <= maximumImageID, placement > 0, sourceWidth > 0, sourceHeight > 0, z != 0
        else { return "" }
        return "\u{1B}_Ga=p,i=\(id),p=\(placement),x=0,y=0,w=\(sourceWidth),h=\(sourceHeight),C=1,z=\(z),q=2\u{1B}\\"
    }

    /// The escape that draws the rectangle `crop` of image `id`'s pixels at
    /// the cursor, as a **classic** placement scaled to
    /// fill `columns` × `rows` cells — the cells of a run of glyphs a picture
    /// is laid under (`PictureUnderTextMarker`).
    ///
    /// Spelled as ``classicPlacement(id:placement:sourceWidth:sourceHeight:z:)``
    /// is — `p` always, `C=1`, `z` never 0, `q=2` — but scaled with `c` and
    /// `r`, which the hosts disagree about only where the crop's shape is not
    /// the cells' (the spec letterboxes, Ghostty stretches): this crop IS the
    /// cells' pixels of a picture laid cell for cell, so its shape is theirs.
    ///
    /// - Returns: the escape, or `""` for a request the protocol cannot
    ///   express, as the other's.
    package static func classicPlacement(
        id: ImageID, placement: UInt32, crop: (x: Int, y: Int, width: Int, height: Int), columns: Int, rows: Int,
        z: Int32
    ) -> String {
        guard id > 0, id <= maximumImageID, placement > 0, crop.x >= 0, crop.y >= 0, crop.width > 0, crop.height > 0,
            columns > 0, rows > 0, z != 0
        else { return "" }
        return "\u{1B}_Ga=p,i=\(id),p=\(placement),x=\(crop.x),y=\(crop.y),w=\(crop.width),h=\(crop.height),"
            + "c=\(columns),r=\(rows),C=1,z=\(z),q=2\u{1B}\\"
    }

    // Measured on both hosts in `Tools/TerminalProbes/hairline_probe.py`'s Q6.
    /// The escape that deletes one placement of image `id`, by its placement
    /// id, and keeps the image's data in the store.
    ///
    /// Lower-case `d=i`, against ``delete(id:)``'s `d=I`: the image is
    /// placed again later without being sent again (measured on both hosts),
    /// so its pixels stay.
    package static func deletePlacement(id: ImageID, placement: UInt32) -> String {
        guard id > 0, id <= maximumImageID, placement > 0 else { return "" }
        return "\u{1B}_Ga=d,d=i,i=\(id),p=\(placement),q=2\u{1B}\\"
    }
}

// MARK: - Whether this terminal draws pictures by classic placement

extension KittyGraphics {

    // See `Terminal graphics protocols.md` §15.
    /// Whether the terminal painting this app's output speaks the Kitty graphics
    /// protocol with no Unicode placeholders, so that a picture's cells become
    /// spaces at the writer and a classic placement draws what they covered.
    /// Published from
    /// `TerminalClient.applyGraphicsSupport()`.
    ///
    /// Everything above the writer goes on making placeholder cells, so a picture
    /// is still clipped, scrolled and composited as cells are. Asked of the
    /// terminal, as ``isSupported`` is. **Defaults to `false`.**
    package static var drawsPicturesByClassicPlacement: Bool {
        get { taskClassicPlacements ?? processClassicPlacements.load(ordering: .relaxed) }
        set { processClassicPlacements.store(newValue, ordering: .relaxed) }
    }

    /// Whether such a host honours a placement's source rectangle: a table, as no
    /// reply shows it. `false` on Warp, measured to draw the whole picture for
    /// every crop. Where it is `false`, a rectangle of a picture is sent as an image
    /// of its own. **Defaults to `true`**, the protocol's word.
    package static var classicPlacementsCrop: Bool {
        get { taskClassicPlacementsCrop ?? processClassicPlacementsCrop.load(ordering: .relaxed) }
        set { processClassicPlacementsCrop.store(newValue, ordering: .relaxed) }
    }

    /// Atomic for the reason ``isSupported`` gives: written during startup and
    /// read by whoever draws after.
    private static let processClassicPlacements = Atomic(false)
    private static let processClassicPlacementsCrop = Atomic(true)

    /// A task-scoped pin, bound by ``withClassicPlacements(_:operation:)``.
    @TaskLocal private static var taskClassicPlacements: Bool?

    /// A task-scoped pin, bound by ``withClassicPlacementsCrop(_:operation:)``.
    @TaskLocal private static var taskClassicPlacementsCrop: Bool?

    /// Runs `operation` with ``classicPlacementsCrop`` pinned on this task only:
    /// tests run in parallel.
    @discardableResult
    package static func withClassicPlacementsCrop<T>(_ crops: Bool, operation: () throws -> T) rethrows -> T {
        try $taskClassicPlacementsCrop.withValue(crops, operation: operation)
    }

    /// Runs `operation` with `drawsPicturesByClassicPlacement` pinned on this
    /// task only: tests run in parallel.
    @discardableResult
    package static func withClassicPlacements<T>(_ drawn: Bool, operation: () throws -> T) rethrows -> T {
        try $taskClassicPlacements.withValue(drawn, operation: operation)
    }
}

// MARK: - Whether this terminal draws a line between rows

extension KittyGraphics {

    // The measured hosts: `Documentation/Terminals/Terminal compatibility
    // survey.md`, "A line on a row boundary".
    /// Whether the terminal painting this app's output draws the line a
    /// `.hairline` list separator is — a classic placement a pixel or two
    /// thick, on the boundary between two rows — published from
    /// `TerminalClient.applyGraphicsSupport()`.
    ///
    /// A different answer from ``isSupported``, which is about VIRTUAL
    /// placements and is asked of the terminal. Nothing asks this one: a host
    /// that answers the handshake `OK` may still draw a classic placement in a
    /// layer the line cannot use (Konsole hides `z<0` under every painted
    /// cell), or in a pixel unit no query reveals (iTerm2 3.7.3). So it is a
    /// table of hosts somebody measured, ANDed with the handshake: Ghostty
    /// today, and only where the terminal reports its cell's pixel size.
    ///
    /// Read by the list as it decides what a separator costs: where this is
    /// `true`, an `.automatic` separator look is a hairline, which takes no
    /// row; elsewhere it is a rule line of its own. **Defaults to `false`**,
    /// so a list renders as it always has wherever nothing answered.
    public static var isHairlineSupported: Bool {
        get { taskHairlineSupported ?? processHairlineSupported.load(ordering: .relaxed) }
        set { processHairlineSupported.store(newValue, ordering: .relaxed) }
    }

    /// Atomic for the reason ``isSupported`` gives: written during startup and
    /// read by whoever draws after.
    private static let processHairlineSupported = Atomic(false)

    /// A task-scoped pin, bound by ``withHairlineSupport(_:operation:)``.
    @TaskLocal private static var taskHairlineSupported: Bool?

    /// Runs `operation` with ``isHairlineSupported`` pinned on this task
    /// only, for the reason `withSupport(_:compression:operation:)` is
    /// task-local: tests run in parallel.
    @discardableResult
    public static func withHairlineSupport<T>(_ supported: Bool, operation: () throws -> T) rethrows -> T {
        try $taskHairlineSupported.withValue(supported, operation: operation)
    }
}
