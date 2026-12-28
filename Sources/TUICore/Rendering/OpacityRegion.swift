//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityRegion.swift
//
//  A rectangle of a buffer that is drawn at less than full opacity, carried
//  alongside the lines until something knows what is behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

// See Documentation/Colour and styling/Opacity as composition.md.
// Not public. Could be public, with a public way to attach regions to a buffer, if a view that draws its own
// cells needs translucent cells.
/// A rectangle of cells to be drawn at `opacity`, in its buffer's own
/// coordinates.
///
/// ## Why a region rather than a property of the buffer
///
/// A view with `.opacity(_:)` renders to a buffer, and that buffer is then
/// appended into a stack — `appendVertically` copies its LINES into a larger
/// buffer and nothing else. Anything the faded buffer knew about itself dies
/// there, and a stack sits between the faded view and its destination in very
/// nearly every real tree:
///
/// ```swift
/// ZStack {
///     Color.red
///     VStack { Text("x").opacity(0.5) }   // one stack, and the fade is lost
/// }
/// ```
///
/// So opacity travels the way every other claim about particular cells travels
/// here — as a rectangle that each combining operation shifts, exactly like
/// ``AnimatedCellRun`` and `HitTestRegion`. By the time the buffer reaches
/// something that knows what is underneath, the region still says which cells
/// it meant.
///
/// ## Why it is not resolved earlier
///
/// Because a colour cannot be faded toward a surface the view cannot see. The
/// render-time fade this replaces had to guess, and guessed the app
/// background — right over nothing, wrong over any sibling that painted.
@usableFromInline
package struct OpacityRegion: Equatable, Sendable {
    /// The region's left edge, in its buffer's coordinates.
    @usableFromInline package var offsetX: Int

    /// The region's top edge, in its buffer's coordinates.
    @usableFromInline package var offsetY: Int

    /// How many cells wide.
    @usableFromInline package var width: Int

    /// How many rows tall.
    @usableFromInline package var height: Int

    /// How opaque, `0` through `1`. A region at `1` is the identity and should
    /// not be emitted at all.
    ///
    /// When `cycle` is present this is the phase the lines were DRAWN at —
    /// `cycle.phases[step]` — not some other value the animation passes
    /// through. The replay indexes the frames by tick and splices without
    /// consulting the view, so a picture drawn at any other value would be
    /// repainted on the very next tick.
    @usableFromInline package var opacity: Double

    /// How opaque the INK in these cells is, beyond whatever ``opacity`` says
    /// about the layer as a whole. 1 when no colour asked for less.
    ///
    /// A translucent `Color` used as a FOREGROUND. Kept apart from ``opacity``
    /// because they are different claims, not different amounts of one: a layer
    /// at 0.3 is 30% *present*, so its glyph competes with whatever is behind it
    /// and the ½ rule decides; ink at 0.3 is faint text that is definitely
    /// drawn. The same number, two questions. Folding them would make
    /// `Text(…).foregroundStyle(.red.opacity(0.3))` vanish rather than fade.
    ///
    /// They compose by multiplication at the blend, so
    /// `.foregroundStyle(.red.opacity(0.5)).opacity(0.5)` is ink at 0.25 inside
    /// a layer contest at 0.5.
    @usableFromInline package var inkOpacity: Double

    /// How opaque the FIELD painted in these cells is, beyond ``opacity``. 1
    /// when no colour asked for less.
    ///
    /// A translucent `Color` used as a background, or as a view.
    @usableFromInline package var fieldOpacity: Double

    /// The whole of a repeating fade, when this region is one.
    ///
    /// A fade that never ends would otherwise cost a render pass for as long
    /// as the view is on screen. It need not: every phase is the same cells in
    /// different colours, so whatever resolves this region can resolve it once
    /// per phase and hand the run loop the lot as ``AnimatedCellRun``s.
    ///
    /// It has to travel with the region rather than be computed by the view,
    /// because the phases cannot be coloured until what is BEHIND the region is
    /// known — which is the same reason the region exists.
    package var cycle: OpacityCycle?

    // Why the two are told apart: `Opacity as composition.md` §105.
    /// Where this is a PAINTER's claim on the translucent field it put under content it
    /// did not draw — a `.background`, a list row's fill — which of that field's two
    /// places it is about; `nil` for every other claim: a layer's fade, a colour's own
    /// alpha, a painter's content's fades.
    ///
    /// A painter's field and its content share each cell, one above the other, and a
    /// line holds one field per cell. Folded as one claim, the content's fade scaled the
    /// field too — a label faded to 0.3 inside `.background(blue.opacity(0.5))` drew a
    /// dark patch of the fill the size of the label — and the fill's alpha scaled a field
    /// the content stated itself: a red badge inside the same fill came out half red.
    /// Told apart, the resolution composites the painter's field first and the content
    /// over it.
    package var fieldUnderContent: FieldUnderContent?

    /// How these cells' colours combine with what is behind them
    /// (``View/blendMode(_:)``): ``BlendMode/normal`` for every claim but a
    /// blend mode's.
    ///
    /// On the region for the reason the alpha is: what is behind is known only
    /// where the buffer lands. A mode at full opacity is still a claim — a
    /// multiply at 1 is all of the effect — so ``isTranslucent`` counts it.
    @usableFromInline package var blendMode: BlendMode

    // Owner ruling O5-FROSTED (b).
    /// How what is behind these cells is frosted as they are laid over it — its
    /// glyphs dropped, and each cell, where the frost averages, the average of
    /// its neighbourhood's colours — as a material's are (`Paint.frosted`). `nil`
    /// for every claim but a material's
    /// translucent field.
    @usableFromInline package var frost: Frost?

    /// Whether what is behind these cells is frosted at all (``frost``).
    @usableFromInline package var frosts: Bool { frost != nil }

    /// Whether these cells' alphas blend in linear light rather than encoded
    /// sRGB: set by a composite inside a `drawingGroup(colorMode: .linear)` on
    /// the claims it spends there, just before it spends them
    /// (`compositeCarryingClaimsOverNothing`). A claim that leaves the group
    /// unspent lands on what is outside it, which blends encoded, as SwiftUI
    /// composites a drawing group's image into the window.
    @usableFromInline package var blendsInLinearLight = false

    package init(
        offsetX: Int, offsetY: Int, width: Int, height: Int, opacity: Double,
        inkOpacity: Double = 1, fieldOpacity: Double = 1,
        cycle: OpacityCycle? = nil, fieldUnderContent: FieldUnderContent? = nil,
        blendMode: BlendMode = .normal, frost: Frost? = nil
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.width = width
        self.height = height
        // Clamped with the constant first, as `Color.opacity(_:)` clamps: that
        // order folds a NaN to the low end, the only answer available.
        // (`min(max(x, 0), 1)`, which this said, kept the NaN: Swift's `max`
        // answers its first argument when the comparison is false.)
        self.opacity = min(1, max(0, opacity))
        self.inkOpacity = min(1, max(0, inkOpacity))
        self.fieldOpacity = min(1, max(0, fieldOpacity))
        self.cycle = cycle
        self.fieldUnderContent = fieldUnderContent
        self.blendMode = blendMode
        self.frost = frost
    }

    /// Whether this region says anything at all — the test that decides whether
    /// it is worth resolving.
    ///
    /// All three channels, because any one of them under 1 is a claim, and a
    /// blend mode, which is a claim at any opacity. A region
    /// at `opacity: 1, inkOpacity: 0.5` is translucent INK at full layer
    /// strength, and dropping it would make a faded colour work inside a `ZStack`
    /// and render opaque on a plain page — the worst shape of bug, because the
    /// plain page is the common case.
    @usableFromInline package var isTranslucent: Bool {
        opacity < 1 || inkOpacity < 1 || fieldOpacity < 1 || blendMode != .normal
    }

    /// This region moved by `(x, y)` — what a combining operation applies when
    /// it places the buffer somewhere.
    @usableFromInline
    package func shifted(byX x: Int, y: Int) -> Self {
        var copy = self
        copy.offsetX += x
        copy.offsetY += y
        return copy
    }

    /// The part of this region inside `columns` × `rows`, or `nil` when none of
    /// it is.
    ///
    /// The trim a CLIPPING CONTAINER performs — a scroll window, a
    /// `clamped(toWidth:height:)` at a container edge, a list row. A region
    /// names cells that are IN the buffer carrying it, so when the container
    /// keeps only some of those cells the claim has to be cut to them: left
    /// whole it goes on naming columns and rows that now belong to a sibling,
    /// and the root reads the alpha of those cells off it.
    ///
    /// The mirror of `HitTestRegion.clipped(toColumns:rows:)`, and deliberately
    /// WITHOUT its `topClip` / `leftClip` accumulators: those exist so a mouse
    /// handler is handed points measured from where its region really BEGAN, and
    /// nothing localises a point against an opacity region — so there is nothing
    /// here for a trim to lose, and shifting and clipping commute freely.
    ///
    /// The ranges are in the carrying buffer's own coordinates and nothing is
    /// re-based, so a caller clipping to a box that does not start at the origin
    /// passes that box's ranges and shifts afterwards (see ``shifted(byX:y:)``).
    ///
    /// - Parameters:
    ///   - columns: The surviving column range.
    ///   - rows: The surviving row range.
    /// - Returns: The trimmed region, `self` when it was already inside, or
    ///   `nil` when nothing of it survives.
    @usableFromInline
    package func clipped(toColumns columns: Range<Int>, rows: Range<Int>) -> Self? {
        let left = Swift.max(offsetX, columns.lowerBound)
        let right = Swift.min(offsetX + width, columns.upperBound)
        let top = Swift.max(offsetY, rows.lowerBound)
        let bottom = Swift.min(offsetY + height, rows.upperBound)
        guard right > left, bottom > top else { return nil }
        guard left != offsetX || top != offsetY || right != offsetX + width
            || bottom != offsetY + height
        else { return self }
        // A copy rather than a fresh value: `opacity` and `cycle` are the whole
        // point of the region, and the initializer would re-clamp the first.
        var trimmed = self
        trimmed.offsetX = left
        trimmed.offsetY = top
        trimmed.width = right - left
        trimmed.height = bottom - top
        return trimmed
    }

    /// Whether `row` falls inside this region, at any column.
    ///
    /// The resolution walks rows and asks this first: a buffer of forty rows
    /// with one faded row in it should cost one row's work, not forty.
    @usableFromInline
    package func spans(row: Int) -> Bool {
        row >= offsetY && row < offsetY + height
    }

    /// Whether `(column, row)` is inside this region.
    @usableFromInline
    package func contains(column: Int, row: Int) -> Bool {
        column >= offsetX && column < offsetX + width
            && row >= offsetY && row < offsetY + height
    }
}

extension OpacityRegion {
    // See `Opacity as composition.md` §111.
    // Not public. Could be public with `OpacityRegion`.
    /// How a material's translucent field frosts what is behind it
    /// (``OpacityRegion/frost``).
    ///
    /// A blur, as a cell grid can have one: the glyphs behind are dropped
    /// either way, and an averaging frost then gives each cell the mean of the
    /// colours in a box around it. The reach is in CELLS, and a cell is about
    /// twice as tall as it is wide, so a box about as tall as it is wide
    /// reaches about twice as many columns as rows.
    @usableFromInline
    package enum Frost: Hashable, Sendable {
        /// The glyphs dropped, each field kept as it is: nothing averaged.
        case droppingGlyphs

        /// The glyphs dropped and each cell the average of the cells
        /// `columns` either side of it and `rows` above and below — a box
        /// `2 × columns + 1` wide and `2 × rows + 1` tall.
        ///
        /// Where a picture the terminal draws is behind, what is behind is
        /// frosted as one picture of `pixelsAcross` × `pixelsDown` pixels a
        /// cell (`MaterialFrostResolution`).
        case averaging(columns: UInt8, rows: UInt8, pixelsAcross: UInt8 = 2, pixelsDown: UInt8 = 4)
    }
}

/// Which place of a painter's translucent field a claim is about
/// (``OpacityRegion/fieldUnderContent``).
package enum FieldUnderContent: Hashable, Sendable {
    /// The field the cell shows: the content leaves the cell's field to the painter,
    /// so the line spells the painter's colour there, and the claim's alpha is that
    /// field's and nothing else's.
    case shown

    /// Beneath a field the content states itself, which the line spells in the
    /// painter's place: the painter's colour, as the background escape it painted,
    /// and the claim's alpha is what it lets through under the content's field.
    case beneath(String)
}

/// A repeating opacity animation, laid out as the values it passes through.
///
/// Indexed the way ``AnimatedCellRun/frames`` is — by `tick % count` — so the
/// run built from it replays in step with every other run on the same clock.
///
/// Read a phase through ``phase(atStep:)``, not from `phases` alone: those are
/// the animation's own values, and ``scale`` is what the fades and masks
/// around the claim multiply into them.
package struct OpacityCycle: Equatable, Sendable {
    /// The animation's own value at each point of the cycle, in order, before
    /// ``scale``.
    ///
    /// Shared, not copied, by every claim a fade hands its cycle to: each claim
    /// inside a repeating fade carries it (`OpacityFading`), and a scaled copy
    /// per claim would be an array per claim per render (a ramp claims per
    /// cell) and an array walk per `OpacityRegion ==` and per row-reuse key.
    /// One buffer makes two claims' cycles equal at the array's identity check.
    package var phases: [Double]

    /// What every phase is multiplied by: the product of the fades and masks
    /// this cycle has been carried out through (``scaled(by:)``) and, for a
    /// claim of its own inside a repeating fade, that claim's own alpha. 1 on
    /// the fade's own rectangle.
    package var scale: Double

    /// The clock that advances them.
    package var clock: AnimationClock

    package init(phases: [Double], scale: Double = 1, clock: AnimationClock) {
        self.phases = phases
        self.scale = scale
        self.clock = clock
    }

    /// The opacity at `step`, wrapping as a run's frames do.
    package func phase(atStep step: Int) -> Double {
        phases[step % phases.count] * scale
    }

    /// This cycle with every phase scaled — what nesting one fade inside
    /// another does. See ``OpacityRegion``. The phases are shared, not copied.
    package func scaled(by factor: Double) -> Self {
        var scaled = self
        scaled.scale *= factor
        return scaled
    }
}

extension OpacityRegion {
    /// This region with a rectangle removed — the 0 to 4 regions covering what
    /// remains, each keeping this region's alpha and cycle.
    ///
    /// A region names cells of the buffer it rides on. When a composite
    /// REPLACES some of those cells, the claim on them must go with them —
    /// left in place it would fade whatever the new content put there, which
    /// was never under the fade. Subtraction rather than any bookkeeping of
    /// layers: the remainder is still just rectangles over cells that ARE the
    /// faded view's.
    @usableFromInline
    package func subtracting(columns: Range<Int>, rows: Range<Int>) -> [OpacityRegion] {
        let myRows = offsetY..<(offsetY + height)
        let myColumns = offsetX..<(offsetX + width)
        let hitRowStart = Swift.max(myRows.lowerBound, rows.lowerBound)
        let hitRowEnd = Swift.min(myRows.upperBound, rows.upperBound)
        let hitColumnStart = Swift.max(myColumns.lowerBound, columns.lowerBound)
        let hitColumnEnd = Swift.min(myColumns.upperBound, columns.upperBound)
        guard hitRowStart < hitRowEnd, hitColumnStart < hitColumnEnd else { return [self] }
        let hitRows = hitRowStart..<hitRowEnd
        let hitColumns = hitColumnStart..<hitColumnEnd

        var pieces: [OpacityRegion] = []
        func keep(x: Int, y: Int, width: Int, height: Int) {
            guard width > 0, height > 0 else { return }
            var piece = self
            piece.offsetX = x
            piece.offsetY = y
            piece.width = width
            piece.height = height
            pieces.append(piece)
        }
        // Above and below the hole, full width; beside it, only its rows.
        keep(
            x: myColumns.lowerBound, y: myRows.lowerBound,
            width: myColumns.count, height: hitRows.lowerBound - myRows.lowerBound)
        keep(
            x: myColumns.lowerBound, y: hitRows.upperBound,
            width: myColumns.count, height: myRows.upperBound - hitRows.upperBound)
        keep(
            x: myColumns.lowerBound, y: hitRows.lowerBound,
            width: hitColumns.lowerBound - myColumns.lowerBound, height: hitRows.count)
        keep(
            x: hitColumns.upperBound, y: hitRows.lowerBound,
            width: myColumns.upperBound - hitColumns.upperBound, height: hitRows.count)
        return pieces
    }
}
