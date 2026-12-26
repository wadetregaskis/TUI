//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityRowReuse.swift
//
//  The rows the screen root's opacity resolution rebuilt, kept for the next
//  frame: a row whose line and claims are what they were comes out as it did,
//  so it is not taken apart and blended again. `Opacity as composition.md` §115.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

// `Documentation/…/Opacity as composition.md`, §116 (veils) and §117 (splices).
/// What the screen root's opacity resolution made of each row last frame, for a
/// frame that draws the same row again.
///
/// A rebuilt row is a function of its line, the claims covering it, and what the
/// blend reads besides: the surface and the terminal's ink it was resolved
/// against, the two flags that say how a field is stated, the colour depth, the
/// terminal's reported colours, its width traits and whether hairlines are drawn
/// (``Inputs``). At the root nothing else reaches it: there is nothing behind the
/// buffer, so there is no destination row to read and no frost to average. So
/// where the line and the claims are equal to the ones kept, and the inputs are
/// the ones in force, the kept answer is exactly the one a rebuild would give.
///
/// The one exception is a row drawing a picture whose blend asks the image store
/// for a mixed copy of the picture (`OpacityBlend+Pictures.swift`), which the
/// store keeps track of: such a row is rebuilt every frame and never kept. A
/// row drawing a picture whose claims ask for no copy — a canvas's clear cells
/// handed back beside its picture's — is kept as any other is: its rebuild
/// asked the store nothing (``TerminalImageStore/copyQuestions``).
///
/// What it saves is the whole of a row's rebuild: taking the line apart into
/// cells, blending them, spelling the span and splicing it back. A page that
/// carries a claim to the root on every frame (a `Color.clear` under a
/// `TimelineView`, a faded label beside a ticking clock) paid that for every
/// covered row of every frame, changed or not: 38% of a frame of `app-shapes`'s
/// `game-loop`, whose board moves once a second.
///
/// Owned by the run loop's diff writer, and dropped with the rest of its caches
/// when the writer forgets what it drew: one instance for one app's screen,
/// never shared. Where a layer is up the page is resolved before it is drawn
/// over, by the overlay compositing, which keeps its rows the same way in an
/// instance of its own, and its modals' veils theirs (``OverlayRowReuse``):
/// a veil is a rewrite of every row that reads nothing of the row but
/// its line, so it keys on the line alone (``rewritingEvery(_:under:with:)``). And
/// each painted layer's splice into the rows below it keeps the pieces it cut each
/// row into, keyed on the row's line and how wide the layer's line on it is
/// (``splicing(_:layer:under:with:)``).
package final class OpacityRowReuse {

    /// Everything a rebuilt row reads besides its line and the claims over it.
    struct Inputs: Equatable {
        var surface: Color
        var defaultForeground: Color
        var statingTheSurface: Bool
        var fillingStatedTerminalField: Bool
        /// The colour a modal's veil moves the page toward, for the rows a veil
        /// rewrote (``rewritingEvery(_:under:with:)``); `nil` for a resolution's.
        var scrim: Color?
        /// Where a layer's lines went into the rows below them and how, for the rows
        /// a layer's splice made (``splicing(_:layer:under:with:)``); `nil` for a
        /// resolution's and a veil's.
        var splice: Splice?
        /// Horizontal offset of the layer relative to the destination behind it,
        /// when resolving over a non-empty destination (`nil` when resolving
        /// over nothing).
        var destinationShift: Int?
        // Read by the blend from where they are kept for the whole process, so
        // taken here, as the blend will find them.
        var depth = ColorDepth.current
        var terminalColours = TerminalColors.current
        var widths = TerminalWidthTraits.current
        var hairlines = KittyGraphics.isHairlineSupported
    }

    /// What a painted layer's splice reads besides a row's line and the width of
    /// the layer's line on it
    /// (`FrameBuffer.composited(with:at:overlayIsPainted:terminalForeground:composingRows:)`):
    /// the column the layer's lines go in at and the width every row is padded to.
    struct Splice: Equatable {
        var column: Int
        var width: Int
    }

    /// What a row was made into.
    enum Answer {
        /// A rebuilt line; `nil` where the line was left as it was.
        case line(String?)
        /// The row's line cut round the layer's line on it (or only padded, where
        /// the layer has none there), for a splice: joined round whatever the layer
        /// draws there now, which the pieces do not read.
        case pieces(OverlayRowPieces)
    }

    /// One row as the resolution found it, and what it made of it.
    struct Row {
        var line: String
        var covering: [OpacityRegion]
        /// How wide the layer's line spliced over it is, for a splice's row; `nil`
        /// for every other row, and for a splice's row the layer does not reach.
        var layerWidth: Int?
        /// The destination line behind this row when resolving over a non-empty
        /// destination; `nil` otherwise.
        var behindLine: String?
        var answer: Answer
    }

    private var inputs: Inputs?
    private var rows: [Row?] = []
    /// Cached per-row buckets for the last `claims` array passed to ``rebuild``,
    /// avoiding repeated O(rows × claims) scans on still or partially changed frames.
    private var lastClaims: [OpacityRegion]?
    private var lastBuckets: [[OpacityRegion]?]?
    /// Each row's cells that leave their field to the page, for the line it was
    /// last asked of (``columnsLeavingFieldToPage(row:line:width:)``).
    private var leftToPage: [LeftToPage?] = []

    /// A line's cells that leave their field to a fill, as last worked out.
    private struct LeftToPage {
        var line: String
        var columns: [Bool]
    }

    /// The runs each row's repeating fades were built into at the last resolution, by
    /// row, and the ones this resolution has kept or built so far.
    private var lastCycles: [Int: CyclingRow] = [:]
    private var cycles: [Int: CyclingRow] = [:]

    /// A row's repeating fades as they were built, and all that building them read
    /// besides ``inputs``.
    private struct CyclingRow {
        var line: String
        /// The claims on the row, the drawn instant left out where the frames do not
        /// read it (``withoutTheInstant(_:)``).
        var covering: [OpacityRegion]
        /// The row's other runs, which fold in.
        var folded: [AnimatedCellRun]
        var built: [AnimatedCellRun]
    }

    package init() {}

    /// Rebuilds each of `lines` that `claims` cover with `rebuild`, or with what it
    /// made of the same line under the same claims last time.
    ///
    /// - Parameters:
    ///   - lines: The buffer's lines, each replaced by its rebuild where it has one.
    ///   - claims: Every claim the resolution spends on them.
    ///   - inputs: What the rebuild reads besides; a row kept under other ones is
    ///     not used, and none is kept past them.
    ///   - images: The store a row drawing a picture asks for its copies, or
    ///     `nil` where there is none: then no such row is kept.
    ///   - rebuild: A row's rebuild, from its index, its line and the claims
    ///     covering it, or `nil` where it leaves the line alone.
    /// Buckets `claims` by the rows they span in a single O(claims + spannedRows)
    /// pass, preserving each row's claim order.
    static func bucketClaims(_ claims: [OpacityRegion], rowCount: Int) -> [[OpacityRegion]?] {
        var buckets = [[OpacityRegion]?](repeating: nil, count: rowCount)
        for claim in claims {
            let start = max(0, claim.offsetY)
            let end = min(rowCount, claim.offsetY + claim.height)
            guard start < end else { continue }
            for row in start..<end {
                if buckets[row] == nil {
                    buckets[row] = [claim]
                } else {
                    buckets[row]?.append(claim)
                }
            }
        }
        return buckets
    }

    /// Visits each row in `rows` covered by at least one claim, bucketing once
    /// when `claims.count > 8` to avoid O(rows × claims) scans.
    static func forEachCoveredRow(
        in rows: Range<Int>, claims: [OpacityRegion], _ body: (Int, [OpacityRegion]) -> Void
    ) {
        if claims.count > 8 {
            let buckets = bucketClaims(claims, rowCount: rows.upperBound)
            for row in rows {
                if let covering = buckets[row] { body(row, covering) }
            }
            return
        }
        for row in rows {
            let covering = claims.filter { $0.spans(row: row) }
            if !covering.isEmpty { body(row, covering) }
        }
    }

    func rebuild(
        _ lines: inout [String], claims: [OpacityRegion], under inputs: Inputs, images: TerminalImageStore?,
        with rebuild: (Int, String, [OpacityRegion]) -> String?
    ) {
        rebuildRows(
            &lines, claims: claims, under: inputs, images: images,
            behind: { _ in nil }, rejectsCycling: false, with: rebuild)
    }

    /// Rebuilds each covered row of `lines` against its destination row behind
    /// it (`behind`), reusing rows whose layer line, destination line, claims,
    /// and `inputs` match the previous pass. Rows with cycling fades or image
    /// placeholders (on either side, when the store was consulted) are not kept.
    func rebuildOverDestination(
        _ lines: inout [String], behind: (Int) -> String, claims: [OpacityRegion], under inputs: Inputs,
        images: TerminalImageStore?, with rebuild: (Int, String, [OpacityRegion]) -> String?
    ) {
        rebuildRows(
            &lines, claims: claims, under: inputs, images: images,
            behind: { .some(behind($0)) }, rejectsCycling: true, with: rebuild)
    }

    private func rebuildRows(
        _ lines: inout [String], claims: [OpacityRegion], under inputs: Inputs, images: TerminalImageStore?,
        behind: (Int) -> String?, rejectsCycling: Bool,
        with rebuild: (Int, String, [OpacityRegion]) -> String?
    ) {
        if claims.count > 8 {
            let buckets: [[OpacityRegion]?]
            if let cached = lastBuckets, cached.count == lines.count, lastClaims == claims {
                buckets = cached
            } else {
                buckets = Self.bucketClaims(claims, rowCount: lines.count)
                lastClaims = claims
                lastBuckets = buckets
            }
            keeping(
                &lines, under: inputs,
                covering: { buckets[$0] },
                behind: behind, rejectsCycling: rejectsCycling,
                pictureQuestions: images.map { images in { images.copyQuestions } },
                with: { row, line, covering, _ in .line(rebuild(row, line, covering)) })
            return
        }
        lastClaims = nil
        lastBuckets = nil
        keeping(
            &lines, under: inputs,
            covering: { row in
                let covering = claims.filter { $0.spans(row: row) }
                return covering.isEmpty ? nil : covering
            },
            behind: behind, rejectsCycling: rejectsCycling,
            pictureQuestions: images.map { images in { images.copyQuestions } },
            with: { row, line, covering, _ in .line(rebuild(row, line, covering)) })
    }

    /// Rewrites every one of `lines` with `rewrite`, or with what it made of the
    /// same line last time: a modal's veil (``FrameBuffer/veiledAsBackdrop(by:surface:palette:images:reusing:)``),
    /// which reads nothing of a row but its line and `inputs`, the scrim among
    /// them.
    ///
    /// - Parameters:
    ///   - lines: The buffer's lines, each replaced by its rewrite where it has one.
    ///   - inputs: What the rewrite reads besides; a row kept under other ones is
    ///     not used, and none is kept past them.
    ///   - rewrite: A row's rewrite, or `nil` where it leaves the line alone.
    func rewritingEvery(_ lines: inout [String], under inputs: Inputs, with rewrite: (String) -> String?) {
        keeping(&lines, under: inputs, covering: { _ in [] }, with: { _, line, _, _ in .line(rewrite(line)) })
    }

    /// Splices a painted layer's line into each of `lines` it is on, between the
    /// pieces `pieces` cuts the row's line into, or the ones it cut from the same
    /// line for a layer line as wide last time: a layer's splice into the rows below
    /// it (`FrameBuffer.compositedResolvingOpacity`). The pieces read nothing of a
    /// row but its line, how wide the layer's line on it is, and `inputs`, the
    /// splice's column and width among them; the layer's line itself is put between
    /// them afresh every time, so a layer whose lines change over rows that do not
    /// (a list scrolled in a sheet over the veiled page) still keeps every row's cut.
    ///
    /// - Parameters:
    ///   - lines: The lines below the layer, each replaced by its composed row.
    ///   - layer: The layer's line on a row, or `nil` where it has none there.
    ///   - inputs: What the pieces read besides; a row kept under other ones is
    ///     not used, and none is kept past them.
    ///   - pieces: A row's pieces, from its line and the width of the layer's line
    ///     on it (`nil` where the layer has none there).
    func splicing(
        _ lines: inout [String], layer: (Int) -> String?, under inputs: Inputs,
        with pieces: (String, Int?) -> OverlayRowPieces
    ) {
        keeping(
            &lines, under: inputs, covering: { _ in [] }, layer: layer,
            with: { _, line, _, layerWidth in .pieces(pieces(line, layerWidth)) })
    }

    /// Rebuilds each of `lines` that `covering` gives claims for (`nil` leaves a
    /// row alone, kept or not), keyed on its line, those claims and the width of the
    /// layer's line on it: what every use of the reuse shares.
    ///
    /// `pictureQuestions` counts what the rebuilds ask the image store
    /// (``TerminalImageStore/copyQuestions``): a row drawing a picture is kept
    /// where its rebuild asked nothing. `nil` keeps no such row.
    private func keeping(
        _ lines: inout [String], under inputs: Inputs, covering claimsOn: (Int) -> [OpacityRegion]?,
        layer layerOn: (Int) -> String? = { _ in nil },
        behind behindOn: (Int) -> String? = { _ in nil },
        rejectsCycling: Bool = false,
        pictureQuestions: (() -> Int)? = nil,
        with rebuild: (Int, String, [OpacityRegion], Int?) -> Answer
    ) {
        if inputs != self.inputs {
            self.inputs = inputs
            rows = []
            lastCycles = [:]
            cycles = [:]
        }
        if rows.count > lines.count { rows.removeLast(rows.count - lines.count) }
        for row in lines.indices {
            let line = lines[row]
            guard let covering = claimsOn(row) else { continue }
            let layerLine = layerOn(row)
            let layerWidth = layerLine?.strippedLength
            let behindLine = behindOn(row)
            let isCycling = rejectsCycling && covering.contains { $0.cycle != nil }
            func apply(_ answer: Answer) {
                switch answer {
                case .line(let rebuilt): if let rebuilt { lines[row] = rebuilt }
                case .pieces(let pieces): lines[row] = pieces.joined(around: layerLine ?? "")
                }
            }
            if !isCycling, rows.indices.contains(row), let kept = rows[row], kept.line == line,
                kept.layerWidth == layerWidth, kept.behindLine == behindLine, kept.covering == covering
            {
                apply(kept.answer)
                continue
            }
            let asked = pictureQuestions?()
            let answer = rebuild(row, line, covering, layerWidth)
            apply(answer)
            if isCycling {
                if rows.indices.contains(row) { rows[row] = nil }
                continue
            }
            // A picture's blend may ask the store for a copy of it, which a kept
            // answer would not: such a row is rebuilt every frame. (Nothing of a
            // layer's line is kept, so a picture in it is drawn afresh as it is.)
            let askedNothing = asked != nil && asked == pictureQuestions?()
            let hasPicture =
                line.unicodeScalars.contains(.terminalImagePlaceholder)
                || (behindLine?.unicodeScalars.contains(.terminalImagePlaceholder) ?? false)
            guard askedNothing || !hasPicture else {
                if rows.indices.contains(row) { rows[row] = nil }
                continue
            }
            if rows.count <= row { rows.append(contentsOf: repeatElement(nil, count: row + 1 - rows.count)) }
            rows[row] = Row(
                line: line, covering: covering, layerWidth: layerWidth, behindLine: behindLine, answer: answer)
        }
    }

    /// Starts a resolution's repeating fades: a row it does not ask of is forgotten.
    func beginCyclingRuns() {
        lastCycles = cycles
        cycles = [:]
    }

    /// The runs that row `row`'s repeating fades replay as: built by `build`, or what
    /// it built last time for the same line, claims and runs folded in, which is all
    /// it reads besides the inputs the rows were just rebuilt under. Every frame of the
    /// cycle is in them, so the instant the page is drawn at makes no difference.
    ///
    /// A row drawing a picture is built every time, as its line is.
    func cyclingRuns(
        on row: Int, line: String, covering: [OpacityRegion], folding folded: [AnimatedCellRun],
        building build: () -> [AnimatedCellRun]
    ) -> [AnimatedCellRun] {
        let covering = Self.withoutTheInstant(covering)
        if let last = lastCycles[row], last.line == line, last.covering == covering, last.folded == folded {
            cycles[row] = last
            return last.built
        }
        let built = build()
        if !line.unicodeScalars.contains(.terminalImagePlaceholder) {
            cycles[row] = CyclingRow(line: line, covering: covering, folded: folded, built: built)
        }
        return built
    }

    /// `covering` with no `opacity` in the claims whose cycle gives every frame its own.
    /// Where the row's cycles differ in length or clock, a frame may hold a claim at the
    /// instant it was drawn at, so then nothing is left out.
    private static func withoutTheInstant(_ covering: [OpacityRegion]) -> [OpacityRegion] {
        let cycling = covering.compactMap(\.cycle).filter { $0.phases.count >= 2 }
        guard let first = cycling.first,
            cycling.allSatisfy({ $0.phases.count == first.phases.count && $0.clock == first.clock })
        else { return covering }
        return covering.map { region in
            guard let cycle = region.cycle, cycle.phases.count >= 2 else { return region }
            var region = region
            region.opacity = 1
            return region
        }
    }

    // Profiled (Stress app-shapes/pixel-timeline-hover, 200 × 50, release):
    // asked afresh of every row of a canvas whose rows had not changed, this was
    // a third of the frame.
    /// For each of the first `width` columns of `line`, the screen's row `row`,
    /// whether it leaves its field to the page the writer fills under it
    /// (`String.columnsLeavingFieldToPainter(width:)`), or the answer for the
    /// same line last time. It reads nothing but the line and `width`.
    func columnsLeavingFieldToPage(row: Int, line: String, width: Int) -> [Bool] {
        if leftToPage.indices.contains(row), let kept = leftToPage[row], kept.columns.count == width, kept.line == line {
            return kept.columns
        }
        let columns = line.columnsLeavingFieldToPainter(width: width)
        if leftToPage.count <= row {
            leftToPage.append(contentsOf: repeatElement(nil, count: row + 1 - leftToPage.count))
        }
        leftToPage[row] = LeftToPage(line: line, columns: columns)
        return columns
    }

    /// Forgets every row.
    package func removeAll() {
        inputs = nil
        rows = []
        leftToPage = []
        lastCycles = [:]
        cycles = [:]
    }
}
