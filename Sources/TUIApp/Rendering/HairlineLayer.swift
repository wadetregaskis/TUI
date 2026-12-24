//  🖥️ TUI — A Terminal UI framework for Swift
//  HairlineLayer.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - The lines between rows, as the terminal holds them

// Probe: `Tools/TerminalProbes/hairline_probe.py`.
/// The lines a `.hairline` list separator draws, kept in step with the
/// terminal: one Kitty classic placement per run of marked cells the diff
/// writer found in the frame (``HairlineMarker``), placed along the top edge of
/// those cells, a pixel or two thick, outside the cell grid.
///
/// ## What it keeps
///
/// A placement stays on screen until it is deleted — nothing the writer draws
/// over it, and nothing a resize does, takes it away (Ghostty 1.3.1 and iTerm2
/// 3.7.3). So this keeps a model of
/// what the terminal holds, row by row, and each frame sends only the
/// difference: a placement for a run that is new or has moved, a delete for
/// one that has gone. A frame whose runs did not change sends nothing, and a
/// frame on a host not drawing lines never reaches here.
///
/// Where a placement moves with the cells it lies on (Ghostty), a band of rows
/// the writer scrolls takes its lines along: ``follow(_:)`` moves the model as
/// the terminal moves them, and the frame then sends what is different.
///
/// ## The strips
///
/// One picture per colour, the width of the screen and the line's thickness,
/// sent once and cropped per run (`w`) — so a run of any width is one ~60-byte
/// placement, and a page of separators in the border's colour is one
/// transmission. Ids from a range of their own at the top of the id space,
/// below the startup handshake's two, which ``TerminalImageStore`` (counting up
/// from 1) does not reach.
///
/// A strip is sent again:
///
/// - after ``invalidate()`` — a resize, a resumed suspend, anything after which
///   the terminal's screen is not what this model says. Every strip is deleted
///   with its placements (`d=I`), and the frame after places every run afresh.
///   Ghostty frees a strip on `ESC[2J` and on leaving the alternate screen,
///   so it has to be sent again there anyway.
/// - when it was left with no placement. A frame that takes a colour's last
///   line away deletes its strip too (`d=I`), rather than keep pixels nobody
///   shows: a terminal running out of room deletes the images that have no
///   placement first (the spec's quota rule), and a placement of an evicted
///   strip under `q=2` is a line that silently never appears. It also frees
///   the colour's slot.
@MainActor
final class HairlineLayer {

    /// What the strips and the crops are measured against: the cell's size in
    /// the terminal's pixels, and the screen's width in cells.
    struct Geometry: Equatable {
        var cellWidth: Int
        var cellHeight: Int
        var columns: Int

        /// The line's thickness: about a point — 2 px on a Retina Ghostty's
        /// 34-pixel cell, 1 on a 16-pixel one. The probe's rule, kept.
        var thickness: Int { max(1, cellHeight / 17) }
    }

    /// The z-index every line is placed at: above the glyphs on Ghostty, where
    /// `z=-1` does not show over every fill; below them elsewhere, where the
    /// spec puts `z=-1` (iTerm2 3.7.3 showed it on every fill). Never 0.
    let z: Int32

    init(z: Int32) {
        self.z = z == 0 ? -1 : z
    }

    /// The z for `program` — see ``z``.
    static func z(for program: TerminalClient.Program) -> Int32 {
        program == .ghostty ? 1 : -1
    }

    /// One colour's strip.
    private struct Strip {
        let id: KittyGraphics.ImageID
        /// Whether it has been sent: a strip is made the frame it is first
        /// placed, and sent before that frame's hold.
        var isSent = false
        /// How many placements of it are on screen.
        var placements = 0
    }

    /// The strips, by colour (``HairlineMarker/Run/ink``).
    private var strips: [UInt32: Strip] = [:]

    /// Moves on whenever a strip is made or deleted: what a `SIGQUIT`'s debt
    /// is spelled again for (``owedDeletes``, `Terminal.oweFarewell`), so a
    /// frame that changed no strip costs one integer compare.
    private(set) var stripGeneration = 0

    /// The first id the strips take, counting down: below the handshake's
    /// placement and compression probes.
    static let firstStripID: KittyGraphics.ImageID = KittyGraphics.maximumImageID - 2

    /// How many colours can have a strip at once. A run in a colour past them
    /// draws no line — a list's separators are the border's colour and a
    /// handful of tints, not a gradient.
    static let maximumStrips = 16

    /// How many runs one row can hold.
    static let maximumRunsPerRow = 255

    /// A run the terminal holds, and the id it was placed by. The id is the
    /// run's own and says nothing of its row, as a band that moves takes the
    /// placement to another.
    private struct Held {
        var run: HairlineMarker.Run
        var placement: UInt32
    }

    /// The runs the terminal holds, row by row — what the last frame placed.
    /// A run in a colour no strip was free for is a hole (`nil`): it placed
    /// nothing, and keeps its place so that every run after it on the row is
    /// still compared with the one it was.
    private var placed: [[Held?]] = []

    /// The placement ids let go of, to be used again before a new one is made.
    private var freePlacements: [UInt32] = []

    /// The next placement id never used. From 1: `p=0` is the protocol's
    /// "none".
    private var nextPlacement: UInt32 = 1

    /// The runs the frame being written is to show, from
    /// ``prepare(rows:geometry:compressed:)`` until ``place(on:startRow:)``;
    /// `nil` between frames.
    private var wanted: [[HairlineMarker.Run]]?

    /// The geometry the strips and placements were made for.
    private var geometry: Geometry?

    /// Whether the terminal's screen may no longer be what ``placed`` says.
    private var isInvalid = false

    /// What the frame owes the screen, as ``place(on:startRow:)`` finds it.
    private var deletes: [(id: KittyGraphics.ImageID, placement: UInt32)] = []
    private var places: [(row: Int, run: HairlineMarker.Run, id: KittyGraphics.ImageID, placement: UInt32)] = []

    /// Whether the layer has nothing on screen and nothing owed — the state a
    /// host not drawing lines never leaves.
    var isIdle: Bool { placed.isEmpty && strips.isEmpty && !isInvalid }

    /// Forgets what is on screen: the next frame deletes every strip, with its
    /// placements, and places every run again.
    func invalidate() {
        guard !strips.isEmpty || !placed.isEmpty else { return }
        isInvalid = true
    }

    /// Takes the runs this frame is to show, `rows`, one entry per screen row
    /// in screen order, and returns what must go BEFORE the frame's
    /// synchronized hold: the deletes an invalidation owes and the strips to
    /// send. Both draw nothing, and a strip can be large enough to outlast a
    /// hold, as the run loop's own image transmissions are.
    ///
    /// What is to be placed and deleted is worked out in
    /// ``place(on:startRow:)``, as a band of rows may move first
    /// (``follow(_:)``).
    ///
    /// - Parameters:
    ///   - rows: The runs the writer found on each row of the frame.
    ///   - geometry: The cell's pixel size and the screen's width, this frame.
    ///   - compressed: Whether the terminal takes a strip deflated (`o=z`).
    func prepare(rows: [[HairlineMarker.Run]], geometry: Geometry, compressed: Bool) -> String {
        var out = ""
        if let previous = self.geometry, previous != geometry { isInvalid = !strips.isEmpty || !placed.isEmpty }
        self.geometry = geometry
        if isInvalid {
            out += forgetEverything()
            isInvalid = false
        }
        wanted = rows

        // The strips first shown this frame, sent before it, in the order of
        // their colours, so that the bytes do not hang on a dictionary's order.
        // Rows that show what they did have their strips already.
        for row in rows.indices where !holds(rows[row], onRow: row) {
            for run in rows[row].prefix(Self.maximumRunsPerRow) { _ = stripID(for: run.ink) }
        }
        for (ink, strip) in strips.sorted(by: { $0.key < $1.key }) where !strip.isSent {
            out += Self.transmit(strip: strip.id, ink: ink, geometry: geometry, compressed: compressed)
            strips[ink]?.isSent = true
        }
        return out
    }

    /// Whether the terminal holds just `runs` on `row`.
    private func holds(_ runs: [HairlineMarker.Run], onRow row: Int) -> Bool {
        let held = row < placed.count ? placed[row] : []
        return held.count == min(runs.count, Self.maximumRunsPerRow)
            && zip(held, runs).allSatisfy { $0?.run == $1 }
    }

    /// About what one placement sends, with the move to its cell, and one delete.
    private static let placementBytes = 70
    private static let deleteBytes = 32

    /// How many more bytes this frame's lines take if `plan` moves the rows
    /// they lie on than if every row stays, which the planner, reading cells,
    /// doesn't see. Negative where it saves some.
    ///
    /// Lines a fixed number of rows apart, moved by as many, are where the
    /// frame wants them already: moving the rows then costs a delete for each
    /// that leaves and a placement for each that comes, where staying put
    /// costs nothing.
    func extraBytes(moving plan: ScrollPlan) -> Int {
        guard let wanted, plan.columns == nil else { return 0 }
        let band = plan.top...plan.bottom
        func held(_ row: Int) -> [Held?] { row < placed.count ? placed[row] : [] }
        func owed(_ held: [Held?], _ row: Int) -> Int {
            let new = row < wanted.count ? wanted[row] : []
            guard !(held.count == new.count && zip(held, new).allSatisfy { $0?.run == $1 }) else { return 0 }
            return new.isEmpty ? held.count * Self.deleteBytes : new.count * Self.placementBytes
        }
        var extra = 0
        for row in band {
            let source = row + plan.by
            extra += owed(band.contains(source) ? held(source) : [], row) - owed(held(row), row)
            if !band.contains(row - plan.by) { extra += held(row).count * Self.deleteBytes }
        }
        return extra
    }

    // Probe: `Tools/TerminalProbes/scroll_region_probe.py`.
    /// Moves the model with a band of rows about to move on the terminal, on a
    /// host whose placements move with their cells, and returns what to write
    /// first: a delete for each line that would leave the band, rather than
    /// trust every version of the host to drop it.
    ///
    /// Between ``prepare(rows:geometry:compressed:)`` and
    /// ``place(on:startRow:)``, inside the hold.
    ///
    /// - Parameter plan: The move. Whole rows only: a line across the edge of a
    ///   narrower band would stay.
    func follow(_ plan: ScrollPlan) -> String {
        guard plan.columns == nil, !placed.isEmpty else { return "" }
        let band = plan.top...plan.bottom
        let before = placed
        if placed.count <= plan.bottom {
            placed += Array(repeating: [], count: plan.bottom + 1 - placed.count)
        }
        var out = ""
        for row in band {
            if row < before.count, !band.contains(row - plan.by) {
                for case let held? in before[row] {
                    guard let id = letGo(of: held) else { continue }
                    out += KittyGraphics.deletePlacement(id: id, placement: held.placement)
                }
            }
            let source = row + plan.by
            placed[row] = band.contains(source) && source < before.count ? before[source] : []
        }
        trimPlaced()
        return out
    }

    /// Takes `held` off its strip's count and frees its id.
    ///
    /// - Returns: The strip it was placed from.
    private func letGo(of held: Held) -> KittyGraphics.ImageID? {
        guard let strip = strips[held.run.ink] else { return nil }
        strips[held.run.ink]?.placements -= 1
        freePlacements.append(held.placement)
        return strip.id
    }

    /// Drops the empty rows at the end of ``placed``.
    private func trimPlaced() {
        while let last = placed.last, last.isEmpty { placed.removeLast() }
    }

    /// Notes what `row` owes the terminal to show `new`: its deletes and
    /// placements, and the strips' counts.
    private func owe(row: Int, showing new: [HairlineMarker.Run]) {
        let old = placed[row]
        var kept: [Held?] = []
        for index in 0..<max(old.count, new.count) {
            let before = index < old.count ? old[index] : nil
            let after = index < new.count ? new[index] : nil
            if let before, before.run == after {
                kept.append(before)
                continue
            }
            // A run that moved in the same colour is placed again by the
            // same `(i, p)`, which replaces it; one whose colour changed is
            // another strip's, so the old one goes first.
            let replaces = before != nil && before?.run.ink == after?.ink
            if let before, !replaces, let id = letGo(of: before) { deletes.append((id, before.placement)) }
            guard let after else { continue }
            // Past the strips: no line, and a hole where it would be, so the
            // runs after it are still compared with the ones they were.
            guard let id = stripID(for: after.ink) else {
                kept.append(nil)
                continue
            }
            let held = Held(run: after, placement: (replaces ? before?.placement : nil) ?? newPlacement())
            if !replaces { strips[after.ink]?.placements += 1 }
            places.append((row, after, id, held.placement))
            kept.append(held)
        }
        while let last = kept.last, last == nil { kept.removeLast() }
        placed[row] = kept
    }

    /// An id no placement on screen has.
    private func newPlacement() -> UInt32 {
        if let freed = freePlacements.popLast() { return freed }
        defer { nextPlacement += 1 }
        return nextPlacement
    }

    /// Writes the deletes and placements the frame owes, against what the
    /// terminal holds now, inside the frame's hold, each placement after a
    /// move to its run's first cell. Once: a frame that prepared nothing
    /// writes nothing.
    ///
    /// - Returns: Whether it moved the cursor.
    @discardableResult
    func place(on terminal: any TerminalProtocol, startRow: Int) -> Bool {
        guard let rows = wanted else { return false }
        wanted = nil
        deletes.removeAll(keepingCapacity: true)
        places.removeAll(keepingCapacity: true)
        if placed.count < rows.count { placed += Array(repeating: [], count: rows.count - placed.count) }
        for row in placed.indices {
            let new = row < rows.count ? rows[row] : []
            if !holds(new, onRow: row) { owe(row: row, showing: Array(new.prefix(Self.maximumRunsPerRow))) }
        }
        trimPlaced()

        // The deletes first: a placement may take an id one of them frees.
        for delete in deletes {
            terminal.write(KittyGraphics.deletePlacement(id: delete.id, placement: delete.placement))
        }
        // A strip left with no placement goes, pixels and slot (see the type's
        // documentation), after its last placement. Sorted, as the strips sent are.
        for (ink, strip) in strips.sorted(by: { $0.key < $1.key }) where strip.placements <= 0 {
            terminal.write(KittyGraphics.delete(id: strip.id))
            strips[ink] = nil
            stripGeneration &+= 1
        }
        guard let geometry, !places.isEmpty else { return false }
        for place in places {
            terminal.moveCursor(toRow: startRow + place.row, column: place.run.column + 1)
            terminal.write(
                KittyGraphics.classicPlacement(
                    id: place.id, placement: place.placement,
                    sourceWidth: place.run.width * geometry.cellWidth, sourceHeight: geometry.thickness, z: z))
        }
        return true
    }

    // Q8.
    /// What the terminal is owed before the app lets go of it — a suspend, a
    /// quit: every strip deleted with its placements, which on iTerm2 would
    /// otherwise stay on the shell's screen. Forgets them, so the first
    /// frame after a resume sends what it places.
    func farewell() -> String {
        let out = forgetEverything()
        isInvalid = false
        return out
    }

    // Q8.
    /// What ``farewell()`` would write now, without forgetting anything: a
    /// delete for every strip, with its placements. What a `SIGQUIT` owes for
    /// the hairlines (`Terminal.quitFarewell`), which skips the quit's
    /// teardown: on iTerm2 a strip left on the alternate screen shows on the
    /// shell's. At most ``maximumStrips`` deletes.
    var owedDeletes: String {
        var out = ""
        for strip in strips.values.sorted(by: { $0.id > $1.id }) {
            out += KittyGraphics.delete(id: strip.id)
        }
        return out
    }

    /// Deletes every strip and its placements, and forgets them all.
    private func forgetEverything() -> String {
        let out = owedDeletes
        if !strips.isEmpty { stripGeneration &+= 1 }
        strips.removeAll()
        placed.removeAll()
        freePlacements.removeAll()
        nextPlacement = 1
        wanted = nil
        return out
    }

    /// The strip `ink` is drawn with, given one if it has none and a slot is
    /// free; `nil` when every slot is taken.
    private func stripID(for ink: UInt32) -> KittyGraphics.ImageID? {
        if let strip = strips[ink] { return strip.id }
        let taken = Set(strips.values.map(\.id))
        for slot in 0..<Self.maximumStrips {
            let id = Self.firstStripID - KittyGraphics.ImageID(slot)
            guard !taken.contains(id) else { continue }
            strips[ink] = Strip(id: id)
            stripGeneration &+= 1
            return id
        }
        return nil
    }

    /// The strip for `ink`: the screen's width in pixels by the line's
    /// thickness, in that one colour, opaque.
    static func transmit(
        strip id: KittyGraphics.ImageID, ink: UInt32, geometry: Geometry, compressed: Bool
    ) -> String {
        let width = max(1, geometry.columns * geometry.cellWidth)
        let height = geometry.thickness
        let pixel: [UInt8] = [
            UInt8(truncatingIfNeeded: ink >> 16), UInt8(truncatingIfNeeded: ink >> 8), UInt8(truncatingIfNeeded: ink),
        ]
        var pixels: [UInt8] = []
        pixels.reserveCapacity(width * height * 3)
        for _ in 0..<(width * height) { pixels += pixel }
        return KittyGraphics.transmit(
            pixels: pixels, format: .rgb, width: width, height: height, id: id, compressed: compressed)
    }
}
