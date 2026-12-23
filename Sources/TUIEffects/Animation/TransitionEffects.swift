//  🖥️ TUI — A Terminal UI framework for Swift
//  TransitionEffects.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIStyling
import TUIView

/// What a transition draws on one frame, and where it stands relative to the
/// slot the view will end up in.
///
/// The displacement is zero for every phase from 0 to 1: the view is arriving,
/// part of it is outside its slot, and the slot is what clips it. Past 1 a
/// spring has carried it BEYOND its home, which is a picture the slot cannot
/// hold — see ``TransitionPicture/slotBuffer()``.
struct TransitionPicture {
    /// The cells, in the slot's own coordinates.
    var buffer: FrameBuffer
    /// How far right of the slot the picture stands.
    var dx: Int = 0
    /// How far below the slot the picture stands.
    var dy: Int = 0
}

extension AnyTransition.Effect {
    /// The buffer as it looks when the view is `phase` present — `1` fully
    /// there, `0` gone, and (for a spring) more than `1` while it is past its
    /// target on the way back.
    ///
    /// Every effect keeps the buffer's SHAPE. A transition that changed its
    /// size would reflow the page on each frame, which is both expensive and
    /// the wrong picture: the slot is already the size it will end up, and what
    /// moves is what is drawn in it.
    ///
    /// ## Which clamps are real
    ///
    /// `0` is a floor for every effect: below it there is nothing to draw less
    /// of.
    ///
    /// `1` is a ceiling for two of them, and for reasons that are properties of
    /// the effect rather than of the transition. ``AnyTransition/opacity`` has
    /// nowhere to go past fully opaque. ``AnyTransition/scale`` uncovers the
    /// buffer from an anchor, and the buffer IS the slot: a factor above 1
    /// computes a negative origin for a reveal wider than the thing it is
    /// revealing.
    ///
    /// For ``AnyTransition/move(edge:)`` and ``AnyTransition/offset(x:y:)`` the
    /// ceiling was arbitrary — `away = 1 - phase` goes negative on its own and
    /// produces exactly the overshoot the spring asked for — so those two let
    /// the curve through and report the displacement instead of drawing it,
    /// which is what lets the caller float it clear of the slot.
    @MainActor
    func apply(to buffer: FrameBuffer, phase: Double, context: RenderContext)
        -> TransitionPicture
    {
        let present = max(0, phase)
        switch self {
        case .identity:
            return TransitionPicture(buffer: buffer)
        case .opacity:
            let opaque = min(1, present)
            guard opaque < 1 else { return TransitionPicture(buffer: buffer) }
            return TransitionPicture(buffer: Self.faded(buffer, by: opaque, context: context))
        case .move(let edge):
            let away = 1 - present
            switch edge {
            case .leading:
                return Self.moved(buffer, dx: -Self.scaled(buffer.width, away), dy: 0, away: away)
            case .trailing:
                return Self.moved(buffer, dx: Self.scaled(buffer.width, away), dy: 0, away: away)
            case .top:
                return Self.moved(buffer, dx: 0, dy: -Self.scaled(buffer.height, away), away: away)
            case .bottom:
                return Self.moved(buffer, dx: 0, dy: Self.scaled(buffer.height, away), away: away)
            }
        case .offset(let x, let y):
            let away = 1 - present
            // Held as `View.offset(x:y:)` holds its lengths: `.offset(x: .max)`
            // ("far off screen") trapped `scaled`, and two such offsets merged
            // below overflowed their sum (CONC-9).
            return Self.moved(
                buffer, dx: Self.scaled(x.heldToStatedLength, away), dy: Self.scaled(y.heldToStatedLength, away),
                away: away)
        case .scale(let factor, let anchor):
            // From `factor` of the view at no presence to all of it at full;
            // never more than all of it — see `AnyTransition.scale(scale:anchor:)`.
            let grown = min(1, max(0, factor + (1 - factor) * present))
            guard grown < 1 else { return TransitionPicture(buffer: buffer) }
            return TransitionPicture(buffer: Self.revealed(buffer, by: grown, anchor: anchor))
        case .combined(let first, let second):
            let inner = first.apply(to: buffer, phase: phase, context: context)
            var outer = second.apply(to: inner.buffer, phase: phase, context: context)
            // Displacements ADD, and each effect applies its own cells to the
            // picture as it comes: `.move.combined(with: .opacity)` past phase 1
            // has to fade the buffer the move is standing beside, not the empty
            // slot it left. That is the whole reason this returns a picture and
            // a displacement rather than a buffer with the move already drawn.
            outer.dx += inner.dx
            outer.dy += inner.dy
            return outer
        }
    }

    // Probe: Tools/SwiftUIProbes/Transitions/tr5.out T18 to T20 (an interrupted
    // arrival's values taken to the removal's end).
    /// The view leaving, `presence` present on the way out, having arrived
    /// `arrived` of the way by now: a removal that interrupted its arrival,
    /// which runs on beneath it as SwiftUI's does (``TransitionClock``).
    ///
    /// SwiftUI takes each value a transition sets from wherever the arrival
    /// has it to where the removal ends (measured), so for each effect:
    ///
    /// - one the insertion and the removal both make — a symmetric
    ///   transition's, or `.push`'s fade — is `arrived × presence` present:
    ///   the arrival's value taken to the removal's end;
    /// - one the removal alone makes starts from nothing, as it would have,
    ///   and is `presence` present;
    /// - one the insertion alone makes is taken from where the arrival has it
    ///   to nothing, `1 − presence × (1 − arrived)` present.
    ///
    /// So `.push(from: .trailing)` removed 30% in carries on from 70% off the
    /// trailing side towards the leading one, its fade from 0.3, where taking
    /// the removal's own effect to the arrival's phase jumped it to 70% off the
    /// leading side. A view that had arrived plays the removal as it is.
    ///
    /// Displacements add, as SwiftUI's offsets do, and are drawn once: the
    /// insertion's and the removal's moves pull opposite ways, and drawing one
    /// after the other would clip what the first pushed past the slot.
    @MainActor
    static func leaving(
        _ buffer: FrameBuffer, insertion: Self, removal: Self, presence: Double, arrived: Double,
        context: RenderContext
    ) -> TransitionPicture {
        guard arrived < 1 else { return removal.apply(to: buffer, phase: presence, context: context) }
        guard insertion != removal else {
            return removal.apply(to: buffer, phase: presence * arrived, context: context)
        }
        var insertionOnly = insertion.leaves
        var steps: [(effect: Self, phase: Double)] = []
        for leaf in removal.leaves {
            if let shared = insertionOnly.firstIndex(of: leaf) {
                insertionOnly.remove(at: shared)
                steps.append((leaf, presence * arrived))
            } else {
                steps.append((leaf, presence))
            }
        }
        let unwinding: Double = 1 - presence * (1 - arrived)
        steps += insertionOnly.map { ($0, unwinding) }

        var drawn = buffer
        var (dx, dy) = (0, 0)
        for (effect, phase) in steps {
            let away = 1 - max(0, phase)
            switch effect {
            case .move(let edge):
                switch edge {
                case .leading: dx -= scaled(buffer.width, away)
                case .trailing: dx += scaled(buffer.width, away)
                case .top: dy -= scaled(buffer.height, away)
                case .bottom: dy += scaled(buffer.height, away)
                }
            case .offset(let x, let y):
                dx += scaled(x.heldToStatedLength, away)
                dy += scaled(y.heldToStatedLength, away)
            default:
                drawn = effect.apply(to: drawn, phase: phase, context: context).buffer
            }
        }
        return TransitionPicture(buffer: translated(drawn, dx: dx, dy: dy))
    }

    /// The effects this one is made of, in the order they apply, leaving out
    /// any that does nothing.
    private var leaves: [Self] {
        switch self {
        case .identity: []
        case .combined(let first, let second): first.leaves + second.leaves
        default: [self]
        }
    }

    /// The view moved by `(dx, dy)`: WITHIN its slot while it is arriving, and
    /// standing outside the slot once the spring has carried it past home.
    ///
    /// The two are the same gesture and cannot be the same drawing. Arriving,
    /// the slot is a window the view slides into and what is still outside is
    /// clipped — the view has no claim on a neighbour's cells until it gets
    /// there. Overshooting, EVERY cell is outside: `away` is small, so the
    /// picture is a cell or two clear of a slot it entirely fills, and clipping
    /// it to the slot would erase exactly the cells the unclamped curve added.
    /// Measured from `Animation.spring(duration:bounce:)`: bounce 0.3 (which is
    /// `.bouncy`) peaks at 1.046, one cell of twenty — but bounce 0.9 peaks at
    /// 1.729, fifteen of twenty, which drawn in the slot is a wipe.
    private static func moved(_ buffer: FrameBuffer, dx: Int, dy: Int, away: Double)
        -> TransitionPicture
    {
        guard away < 0 else {
            return TransitionPicture(buffer: translated(buffer, dx: dx, dy: dy))
        }
        return TransitionPicture(buffer: buffer, dx: dx, dy: dy)
    }

    /// `extent` scaled by `fraction`, a phase a custom animation may take
    /// anywhere: `Int(cells:)`, so no fraction traps.
    private static func scaled(_ extent: Int, _ fraction: Double) -> Int {
        Int(cells: (Double(extent) * fraction).rounded())
    }
}

// MARK: - Standing outside the slot

extension TransitionPicture {
    /// The buffer to hand back to the layout: the picture itself while it sits
    /// in its slot, or an empty footprint with the picture drawn past it once
    /// it does not (``FrameBuffer/drawnPastSlot(width:height:offsetX:offsetY:)``,
    /// whose doc comment says how such a picture is drawn: at the view's own
    /// place in the stacking order, only the cells it paints, its hit regions
    /// with it, and never slid back on screen).
    @MainActor
    func slotBuffer() -> FrameBuffer {
        guard dx != 0 || dy != 0 else { return buffer }
        return buffer.drawnPastSlot(width: buffer.width, height: buffer.height, offsetX: dx, offsetY: dy)
    }
}

// MARK: - The effects themselves

extension AnyTransition.Effect {
    /// Blends every colour the buffer names toward the background — the same
    /// fade ``View/opacity(_:)`` performs, and for the same reason: a terminal
    /// cell has no alpha, so the only thing that can dissolve is the colour.
    /// Over the terminal's page before it has reported it, that is a cut at ½
    /// in the glyphs as well, as it is there (`OpacityFade`).
    ///
    /// The buffer's runs are faded by the same rewrite: every frame, and what the
    /// containers inside the transition painted beneath them
    /// (`FrameBuffer.restyleRuns`). A transition renders on the view-animation
    /// lattice, every 2 ticks, and a run's tick that falls between two renders is
    /// replayed onto the frame the last one left, so the frames have to be what
    /// that render faded. A `.dots` spinner steps every 7 ticks, and four of its
    /// steps in a one-second transition were replayed at full strength, on its
    /// unfaded field, in a view half faded out.
    @MainActor
    private static func faded(
        _ buffer: FrameBuffer, by factor: Double, context: RenderContext
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let surface = palette.background.resolve(with: palette)
        let defaultForeground = palette.foreground.resolve(with: palette)
        func fading(_ line: String) -> String {
            OpacityFade.fading(line, by: factor, over: surface, defaultForeground: defaultForeground)
        }
        // At the buffer's own width, which its lines need not spell: a view
        // drawn displaced (`.offset`) leaves an empty footprint of its size
        // in flow, and measured from its empty lines it was nothing wide, so
        // an overlay centring it put its picture half its width aside for
        // every frame of the fade (the Materials clip's toast, 2026-10-29).
        var faded = buffer.replacingLines(buffer.lines.map(fading), width: buffer.width)
        faded.restyleRuns(fading)
        // What it draws past its slot — an `.offset` child, a matched view
        // carried from another's frame, the cells a move has carried past the
        // slot's edge — is its own drawing, displaced, and fades with it, as
        // SwiftUI's does (measured, `Tools/SwiftUIProbes/Transitions/tr3.out`
        // T15): marked as `.opacity(_:)` marks it, since where a layer lands is
        // where what is behind it is known.
        if !buffer.overlays.isEmpty { faded.overlays = OpacityFading.fadingOverlays(buffer.overlays, by: factor) }
        return faded
    }

    // History: the layers stayed put until 2026-10-29, so a toast offset into
    // place and moved in from the bottom appeared where it ended, unmoved, and
    // a blank box of its size was drawn where it was laid out (the Materials clip).
    /// The buffer moved by whole cells within its own frame, with whatever
    /// slides past the edge clipped and the vacated cells blank — and what it
    /// draws past its frame (an `.offset` child's picture, its layers) moved
    /// with it, by the same cells.
    ///
    /// A buffer that draws nothing in flow — the empty footprint a view drawn
    /// displaced leaves — keeps its empty lines: blanked to the width, they
    /// painted out whatever the footprint stood over, and the moving picture
    /// is all in its layers, which move with it.
    private static func translated(_ buffer: FrameBuffer, dx: Int, dy: Int) -> FrameBuffer {
        guard dx != 0 || dy != 0 else { return buffer }
        let width = buffer.width
        // Its layers move with it, drawn past the frame anyway, and the hit
        // regions they carry ride inside them. So does what is said of its
        // cells: the runs a spinner's steps are drawn from between two
        // renders, and the regions `.opacity(_:)` leaves to fade by, cut to
        // the frame as the lines are. Where the view is clicked and measured
        // stays its slot.
        func withLayersMoved(_ lines: [String]) -> FrameBuffer {
            var result = buffer.replacingLines(lines, width: width)
            result.overlays = buffer.shiftedOverlays(byX: dx, y: dy)
            result.animatedCells = buffer.animatedCells.compactMap {
                $0.shifted(byX: dx, y: dy).clipped(toCanvasColumns: width, rows: lines.count)
            }
            result.opacityRegions = buffer.opacityRegions.compactMap {
                $0.shifted(byX: dx, y: dy).clipped(toColumns: 0..<max(0, width), rows: 0..<lines.count)
            }
            return result
        }
        if buffer.lines.allSatisfy(\.isEmpty) { return withLayersMoved(buffer.lines) }
        let blank = String.spaces(max(0, width))
        var moved: [String] = []
        moved.reserveCapacity(buffer.lines.count)

        for row in buffer.lines.indices {
            let source = row - dy
            guard source >= 0, source < buffer.lines.count else {
                moved.append(blank)
                continue
            }
            let line = buffer.lines[source].padToVisibleWidth(width)
            moved.append(shifted(line, by: dx, within: width, blank: blank))
        }
        return withLayersMoved(moved)
    }

    /// One line moved sideways within `width`.
    private static func shifted(
        _ line: String, by dx: Int, within width: Int, blank: String
    ) -> String {
        guard dx != 0 else { return line }
        guard abs(dx) < width else { return blank }
        if dx > 0 {
            let kept = line.ansiAwareSlice(visibleStart: 0, visibleCount: width - dx)
            return (String.spaces(dx) + kept).padToVisibleWidth(width)
        }
        let dropped = -dx
        return line.ansiAwareSlice(visibleStart: dropped, visibleCount: width - dropped)
            .padToVisibleWidth(width)
    }

    /// The buffer revealed from `anchor`, a whole cell at a time.
    ///
    /// SwiftUI scales; a terminal cannot. There is no sub-cell rendering to
    /// shrink, so what this does instead is uncover the view from its anchor —
    /// which reads as the same gesture and is exact rather than approximate.
    private static func revealed(
        _ buffer: FrameBuffer, by factor: Double, anchor: UnitPoint
    ) -> FrameBuffer {
        let width = buffer.width
        // A footprint that draws nothing in flow stays one, as in `translated`.
        guard !buffer.lines.allSatisfy(\.isEmpty) else { return buffer }
        let height = buffer.lines.count
        let shownWidth = Int(cells: (Double(width) * factor).rounded())
        let shownHeight = Int(cells: (Double(height) * factor).rounded())
        // Held inside the slot: an anchor outside the unit square is legal
        // (`.scale(scale: 0.5, anchor: UnitPoint(x: 3, y: 0.5))`), and drew
        // rows wider than the buffer said it was; a NaN one trapped `Int(_:)`
        // (STYLE-11). Such an anchor reveals from the edge nearest it.
        let originX = min(max(0, Int(cells: (Double(width - shownWidth) * anchor.x).rounded())), width - shownWidth)
        let originY = min(max(0, Int(cells: (Double(height - shownHeight) * anchor.y).rounded())), height - shownHeight)
        let blank = String.spaces(max(0, width))

        var revealed: [String] = []
        revealed.reserveCapacity(height)
        for row in 0..<height {
            guard row >= originY, row < originY + shownHeight, shownWidth > 0 else {
                revealed.append(blank)
                continue
            }
            let line = buffer.lines[row].padToVisibleWidth(width)
            let kept = line.ansiAwareSlice(visibleStart: originX, visibleCount: shownWidth)
            revealed.append(
                (String.spaces(originX) + kept).padToVisibleWidth(width))
        }
        var result = buffer.replacingLines(revealed, width: width)
        // Nothing is said of cells it hasn't uncovered, as in `translated`.
        let columns = originX..<(originX + max(0, shownWidth))
        let rows = originY..<(originY + max(0, shownHeight))
        result.animatedCells = buffer.animatedCells.compactMap {
            rows.contains($0.offsetY) ? $0.clipped(toColumns: columns) : nil
        }
        result.opacityRegions = buffer.opacityRegions.compactMap { $0.clipped(toColumns: columns, rows: rows) }
        return result
    }
}
