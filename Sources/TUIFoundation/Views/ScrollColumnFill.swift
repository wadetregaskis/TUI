//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollColumnFill.swift
//
//  SCROLL-FIT's fill engine, its column shape (design B-SCROLLFIT-12): the
//  scroll position is an anchor — a row and the lines of it above the
//  viewport (`ScrollContentAnchor`) — scroll input is walked from it as a
//  delta in row space, and the viewport is filled outward from it, measuring
//  only the rows it reaches. Written once, against the rows a column answers
//  for (`ScrollFillColumn`), so that every column that windows walks alike:
//  the lazy stack's anchored window today (`StackAnchoredWindow.swift`),
//  `List` and `Table` when they are pulled.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The rows of a column, as the fill engine walks them: how many there are,
/// each one's pitch, and each one's key, with the anchor the walk moves.
///
/// A row's pitch is measured when the walk first asks for it and never before:
/// the engine asks only for the rows it reaches, which is what makes a frame
/// O(visible) whatever the row count.
@MainActor
protocol ScrollFillColumn: AnyObject {
    /// How many rows the column holds. O(1): a `ForEach` answers from its
    /// data's count.
    var rowCount: Int { get }

    /// Row `ordinal`'s pitch: its lines and the spacing below it (the last
    /// row has none). A row of no lines has a pitch of 0, no gap after it:
    /// the walk counts rows, not lines, so it progresses over one.
    func pitch(of ordinal: Int) -> Int

    /// The gap in row `ordinal`'s pitch: the lines below it that are the
    /// column's spacing. `0` unless a column says otherwise.
    func gap(after ordinal: Int) -> Int

    /// Row `ordinal`'s stable key, read without building the row.
    func key(at ordinal: Int) -> String?

    /// The first row keyed `key`, by a scan of the keys — Ω(rows), no row
    /// built — or `nil` when no row is.
    func firstOrdinal(forKey key: String) -> Int?

    // "Locating things without drawing them" §5f.
    /// The rows the last frame drew, by key: the ladder an anchor whose row
    /// left the data falls on.
    var ladder: [String: Int] { get }

    /// The pitch a row never measured is priced at: what a jump of more than
    /// four screens lands by.
    var estimatedPitch: Int { get }

    /// `rows` rows never measured, in lines: what a total, a jump's landing
    /// and a far row's place read. Never traps: a `ForEach(0..<Int.max)` of
    /// two-line rows has more lines than `Int` counts, and is held at
    /// ``StackWindowState/estimatedLinesCeiling``.
    func estimatedLines(ofRows rows: Int) -> Int

    /// How many whole rows priced as ``estimatedLines(ofRows:)`` prices
    /// them `lines` lines hold: the row a far jump lands on, so that a
    /// scrollbar dragged to the middle of the total reaches the middle row.
    func estimatedRows(inLines lines: Int) -> Int

    /// The position the walk reads and moves.
    var anchor: ScrollContentAnchor { get }

    /// Whether a scroll of more than four screens is walked row by row as a
    /// short one is, rather than landed by the estimated pitch: for a column
    /// of few rows, whose walk is short and whose average pitch may describe
    /// none of them. `false` unless a column says otherwise.
    var walksJumps: Bool { get }

    /// How many lines row `ordinal` draws past its pitch, over the rows after
    /// it: what a negative gap overlaps. `0` unless a column says otherwise.
    func overlap(of ordinal: Int) -> Int
}

extension ScrollFillColumn {
    var walksJumps: Bool { false }

    func overlap(of ordinal: Int) -> Int { 0 }

    func gap(after ordinal: Int) -> Int { 0 }

    /// Whether row `ordinal` has no lines, and so no gap. Not its pitch
    /// alone: a line and a gap of -1 make a pitch of 0 too.
    private func hasNoLines(_ ordinal: Int) -> Bool { pitch(of: ordinal) == 0 && gap(after: ordinal) == 0 }

    /// The first row with lines below row `ordinal`, or `nil` where every row
    /// there has none, and the column ends at `ordinal` or above it.
    func rowWithLines(below ordinal: Int) -> Int? {
        var row = ordinal + 1
        while row < rowCount, hasNoLines(row) { row += 1 }
        return row < rowCount ? row : nil
    }

    /// The row the column ends at: its last with lines, or the first row where
    /// none has any. The gap in that row's pitch is the column's to leave out:
    /// a row's pitch knows only whether it is the last, and what comes after
    /// this one draws nothing.
    ///
    /// Asked only by a walk that is at the end, as it measures the rows there.
    private var endRow: Int {
        var row = rowCount - 1
        while row > 0, hasNoLines(row) { row -= 1 }
        return row
    }

    /// The lines row `ordinal` and the rows below it take, measured until they
    /// come to `needed` or the column ends: with no gap below the last row that
    /// has lines, where the column ends there.
    func lines(from ordinal: Int, until needed: Int = .max) -> Int {
        var lines = 0
        var gapBelow = 0
        var row = ordinal
        while row < rowCount, lines - gapBelow < needed {
            lines += pitch(of: row)
            if !hasNoLines(row) { gapBelow = gap(after: row) }
            row += 1
        }
        return lines - gapBelow
    }

    func estimatedLines(ofRows rows: Int) -> Int {
        Int.lines(ofRows: rows, pitch: estimatedPitch)
    }

    func estimatedRows(inLines lines: Int) -> Int { lines / estimatedPitch }
}

extension StackWindowState {
    /// The lines a scroll delta may span and still be walked row by row however
    /// short the screen (`advanceAnchor`): about the rows the windowing
    /// threshold builds, each measured once, in the frame that moves that far.
    static let scrollWalkableDelta = 256
}

extension ScrollFillColumn {
    // See Documentation/Layout and scrolling/Scroll anchoring.md §1.1 and §5, and
    // "Locating things without drawing them" §5f (when the anchor disappears).
    /// Re-binds the persisted anchor ordinal to its stable key. The
    /// fast path — the key still lives at the remembered ordinal — is one
    /// key build. On a miss, the key is searched nearby first (data shifts
    /// are usually small), then everywhere (the documented Ω(n) id→ordinal
    /// cost, touching keys only). A key that left the data entirely falls
    /// to the LADDER: last frame's rendered rows, nearest survivor first,
    /// preserving the lines of it hidden (`within`). A dead ladder (the list was
    /// replaced) leaves the clamped index fallback — approximate, and
    /// correct at the ends.
    ///
    /// Only when `holdsRow`: the anchor is a designated row, followed wherever
    /// it goes. Otherwise the ordinal is kept — the position stays where it is
    /// in line coordinates, and an insert above shifts the content down —
    /// unless the row at the top is held this frame, from the memory every
    /// path keeps of it (`rebindingAnchor`).
    func rebindAnchor(holdsRow: Bool) {
        let count = rowCount
        guard count > 0 else { return }
        anchor.ordinal = min(max(0, anchor.ordinal), count - 1)
        guard holdsRow else { return }
        guard let anchorKey = anchor.key else { return }
        guard key(at: anchor.ordinal) != anchorKey else { return }

        if let found = locate(key: anchorKey) {
            anchor.ordinal = found
            return
        }
        // Nearest first, and of the two equally near — the rows either side of
        // a deleted one — the one below, which the delete moved into its place:
        // nothing else moves. Ordered by distance alone, the pair came in the
        // memo's order, which the process's hash seed sets, and which row took
        // the anchor, and so the frame, changed from one run to the next.
        let neighbours = ladder.sorted {
            let distances = (abs($0.value - anchor.ordinal), abs($1.value - anchor.ordinal))
            return distances.0 != distances.1 ? distances.0 < distances.1 : $0.value > $1.value
        }
        for (key, _) in neighbours where key != anchorKey {
            if let found = locate(key: key) {
                anchor.ordinal = found
                anchor.key = key
                return
            }
        }
    }

    /// The ordinal holding `key`: nearby ring search first, then the full
    /// key scan. Never builds a row view.
    private func locate(key: String) -> Int? {
        let count = rowCount
        let origin = anchor.ordinal
        for distance in 0...64 {
            for candidate in [origin - distance, origin + distance]
            where candidate >= 0 && candidate < count {
                if self.key(at: candidate) == key { return candidate }
            }
        }
        return firstOrdinal(forKey: key)
    }

    // FORM-WINDOW-2: a pulled stack's last row drawn a line low.
    /// Applies a scroll offset to the persisted anchor. A big jump seeks by
    /// estimate (O(1), approximate — what a scrollbar drag means); a small
    /// delta walks rows until it is consumed (one line up looks at one row).
    /// Small is within four screens, or — but for a move to the very bottom,
    /// placed from the last row up as any jump there is — within
    /// ``StackWindowState/scrollWalkableDelta`` lines however short the screen: a burst of wheel ticks read in one frame —
    /// sixty lines on a twelve-line screen — is a walked move, and placed by
    /// the running pitch it landed rows away from where the same ticks one at
    /// a time land. A pulled stack walks its column's delta in its own lines,
    /// which its estimate does not share: twenty ticks up from the end of two
    /// stacked stacks landed eighteen rows low, and twenty more on the last
    /// rows again.
    ///
    /// `linesBelow` is what the scroll content draws below this stack — a
    /// section's footer (``ScrollContentWindow/linesBelow``) — which ends the
    /// content where this stack does not.
    ///
    /// `pulled`: the window is a request a column handed down
    /// (``ScrollContentWindow/isPulled``), whose viewport does not end where
    /// the content does, so its top may lie in the lines drawn below this
    /// stack (`linesBelow`: a box's bottom line, a footer), past its last row.
    /// Held to that row's last line as at a scroll view's end, the stack drew
    /// its last row on the line the request named for the box's bottom line,
    /// a line low (a grouped form's section, wheeled up from its end onto a
    /// box's bottom line).
    func advanceAnchor(to offset: Int, viewportHeight: Int, linesBelow: Int, pulled: Bool = false) {
        let count = rowCount
        var anchor = min(self.anchor.ordinal, count - 1)
        var within = self.anchor.within
        let delta = offset.saturatingSubtracting(self.anchor.derivedOffset)
        // In magnitudes: `abs` traps on `Int.min`, a delta a hostile offset makes.
        let screens = UInt(max(0, viewportHeight.saturatingMultiplied(by: 4)))
        let jumps = delta.magnitude > max(screens, UInt(StackWindowState.scrollWalkableDelta))
        // The bottom from more than four screens off, as before the walk
        // grew: an offset at the end is the estimated total's, which a walk
        // of the delta would land by, short of or past the last row.
        if delta.magnitude > screens, let reported = self.anchor.reportedTotal,
            offset.saturatingAdding(viewportHeight) >= reported
        {
            // A jump to the very bottom of what this stack last reported — End,
            // a tail glue re-asserted after the total refined, a scrollbar
            // dragged down — means the LAST rows, whatever the running pitch
            // says. Mapped through the average instead, a tail of rows taller
            // than the rest (groups that grow down the list) lands short: the
            // average the tail itself raised divides the offset into an ordinal
            // far above it, and End showed the last row for a frame and then
            // settled mid-list. So the bottom is placed exactly, from the last
            // row up — the estimate is exact at the endpoints.
            //
            // At this stack's end, which is the viewport's bottom only when
            // nothing is drawn below the stack. A footer fills the viewport's
            // lines past the end: placed at the viewport's bottom, the last row
            // pushed the footer below it, and a jump to the content's end that
            // is not glued (`scrollTo(y:)` past it) stayed there, the footer
            // never shown.
            let pastEnd = min(offset.saturatingAdding(viewportHeight).saturatingSubtracting(reported), linesBelow)
            (anchor, within) = tailAnchor(endingAt: viewportHeight - pastEnd)
        } else if jumps, !walksJumps {
            anchor = min(count - 1, max(0, estimatedRows(inLines: offset)))
            within = max(0, offset.saturatingSubtracting(estimatedLines(ofRows: anchor)))
        } else if delta != 0 {
            within += delta
            while within < 0, anchor > 0 {
                anchor -= 1
                within += pitch(of: anchor)
            }
            if within < 0 { within = 0 }
            while within >= pitch(of: anchor), let next = rowWithLines(below: anchor) {
                within -= pitch(of: anchor)
                anchor = next
            }
        }
        // Past the column's end — a jump into rows of no lines there, or rows
        // under the anchor that lost theirs — the anchor is the row it ends at.
        if hasNoLines(anchor), rowWithLines(below: anchor) == nil {
            let end = endRow
            if end < anchor { within = within.saturatingAdding(pitch(of: end)) }
            anchor = end
        }
        // Clamp against the CURRENT pitch unconditionally — not just on the
        // frames that scrolled. A width change re-wraps rows and shrinks
        // pitches under a stale `within` (a viewport top that was a wrap
        // continuation line no longer exists), and without this the anchor
        // row silently drifts above the viewport on a resize frame whose
        // offset didn't move (§5e: the anchor row is pinned by construction).
        //
        // The last row alone may sit wholly above the viewport, when what is
        // drawn below this stack is taller than the viewport: at the content's
        // end the viewport's top is `linesBelow - viewportHeight` lines past
        // the stack's end. Held to the viewport, the last row's last line rode
        // down with every line scrolled, the footer under it, whose end was
        // never reached.
        //
        // That is the row the column ends at (`endRow`), and where only rows of
        // no lines come after it the gap in its pitch is no line of the column:
        // held in the gap, it showed blank lines past the end.
        let lines = pitch(of: anchor) - gap(after: anchor)
        if within >= lines, rowWithLines(below: anchor) == nil {
            let pastEnd = pulled ? max(0, linesBelow) : max(0, linesBelow - viewportHeight + 1)
            within = min(within, max(0, lines - 1 + pastEnd))
        } else {
            within = min(within, max(0, pitch(of: anchor) - 1))
        }
        // A negative offset is a viewport whose top shows what the scroll
        // content draws above this stack — a section's header
        // (`ScrollContentWindow/linesAbove`) — so the first row sits that many
        // lines down it. Every branch above floors `within` at 0, which would
        // have drawn row 0 at the viewport's top, over the header's lines.
        if offset < 0 {
            anchor = 0
            within = offset
        }
        self.anchor.ordinal = anchor
        self.anchor.within = within
        self.anchor.derivedOffset = offset
    }

    // The correction is "How estimates stay steady", rule 2, in
    // Documentation/Historical/Scrolling/SCROLL-FIT design.md.
    /// Reconciles the offset with the walk's place at the column's top, after
    /// ``advanceAnchor(to:viewportHeight:linesBelow:)``: the offset the
    /// scroll view should take, or `nil` where the two agree or the walk is
    /// not near the top.
    ///
    /// The offset is dead-reckoned in the estimate's lines — a jump lands by
    /// the running pitch, End at the estimated total's end — and the walk
    /// moves the anchor by the rows' own, so nothing else ties offset 0 to
    /// the first row. Under an estimate short of the rows' mean the offset
    /// reached 0 with rows still above, which no key, wheel or Home could then
    /// reach (the scroll view clamps at 0); under one past it the first row
    /// came on top with lines still "above" it, and the scrolls up that
    /// followed moved nothing. The offset is corrected at the edges, by
    /// the rule the top-row hold follows (`rebindingAnchor`):
    ///
    /// - On the first row, the offset is exactly the lines of it hidden.
    /// - At offset 0 with rows above, the offset is the lines above: walked
    ///   up by their exact pitches for as far as a walked scroll would go
    ///   (``StackWindowState/scrollWalkableDelta``), and priced at the running pitch past
    ///   that. The scrolls up that follow walk on to the first row.
    ///
    /// A negative offset shows what is drawn above the column (a section's
    /// header), where `advanceAnchor` puts the first row itself.
    func reconciledTopOffset(at offset: Int) -> Int? {
        guard offset >= 0 else { return nil }
        let ordinal = anchor.ordinal
        let lines: Int
        if ordinal == 0 {
            lines = anchor.within
        } else {
            guard offset == 0 else { return nil }
            var row = ordinal
            var above = 0
            while row > 0, ordinal - row < StackWindowState.scrollWalkableDelta, above <= StackWindowState.scrollWalkableDelta {
                row -= 1
                above += pitch(of: row)
            }
            lines = above.saturatingAdding(estimatedLines(ofRows: row)).saturatingAdding(anchor.within)
        }
        guard lines != offset else { return nil }
        anchor.derivedOffset = lines
        return lines
    }

    /// The anchor that puts the last row's bottom `line` lines below the
    /// viewport's top — at its bottom, or above a footer — walking up from the
    /// last row by exact pitches until those lines are covered: the row
    /// reached and how many of its lines sit above the viewport's top. At or
    /// above the top (`line <= 0`, a footer taller than the viewport) that is
    /// the last row, wholly above it. O(the rows one viewport shows).
    func tailAnchor(endingAt line: Int) -> (ordinal: Int, within: Int) {
        let tail = tail(covering: line)
        return (tail.ordinal, max(0, tail.covered - line))
    }

    /// The rows from the column's end up that cover `line` lines, or all of
    /// them: the topmost, and the lines they take, with no gap below the last.
    private func tail(covering line: Int) -> (ordinal: Int, covered: Int) {
        var ordinal = endRow
        var covered = pitch(of: ordinal) - gap(after: ordinal)
        while covered < line, ordinal > 0 {
            ordinal -= 1
            covered += pitch(of: ordinal)
        }
        return (ordinal, covered)
    }

    /// Fills outward from the anchor: the anchor row sits exactly at
    /// (offset − offsetWithin); rows below fill until the viewport plus one
    /// margin row is covered; one margin row above (when it fits the
    /// absolute space). Returns the placements plus the deepest ordinal
    /// reached and the y just below it (the estimated-suffix base).
    func fill(window: ScrollContentWindow) -> (placed: [(ordinal: Int, y: Int)], last: Int, bottomY: Int) {
        let count = rowCount
        let anchor = self.anchor.ordinal
        let anchorY = window.offset - self.anchor.within
        var placed: [(ordinal: Int, y: Int)] = []
        var y = anchorY
        var ordinal = anchor
        let windowBottom = window.offset + window.viewportHeight
        while ordinal < count, y < windowBottom {
            placed.append((ordinal, y))
            y += pitch(of: ordinal)
            ordinal += 1
        }
        if ordinal < count {
            placed.append((ordinal, y))  // bottom margin row
            y += pitch(of: ordinal)
            ordinal += 1
            // And, near the end, the rows after it where none has lines, so
            // that the column is seen to end here: priced as rows still below,
            // they were lines to scroll to, and nothing there. A long run of
            // them is not walked to its end at every frame.
            if count - ordinal <= StackWindowState.scrollWalkableDelta, rowWithLines(below: ordinal - 1) == nil {
                while ordinal < count {
                    placed.append((ordinal, y))
                    ordinal += 1
                }
            }
        }
        // The gap in the pitch of the row the column ends at is not below it:
        // neither the end nor the rows of no lines after it are a gap down.
        if ordinal == count {
            let end = endRow
            let gap = gap(after: end)
            y -= gap
            for index in placed.indices where placed[index].ordinal > end { placed[index].y -= gap }
        }
        let last = placed.last?.ordinal ?? anchor
        // Fill upward from the anchor, covering the viewport top plus one
        // margin row for scroll-up reveal. With the implicit top anchor
        // (`anchor.within >= 0`, so `anchorY <= offset`) the anchor is
        // already the top-visible row, and this places exactly ONE row — the
        // margin above it — as the single-margin version did. A DESIGNATED row
        // held BELOW the top (`anchor.within < 0`, `anchorY > offset`)
        // also draws the now-visible rows between the top and the anchor.
        var upperY = anchorY
        var above = anchor - 1
        var reachedTop = anchorY <= window.offset
        while above >= 0 {
            let aboveY = upperY - pitch(of: above)
            if aboveY < 0 { break }  // absolute-space floor (full-height buffer)
            placed.append((above, aboveY))
            upperY = aboveY
            // Just placed the one margin row above the top, unless a negative gap
            // has it reaching down past the top, over the rows after it: then it
            // shows, and so may the one above.
            if reachedTop {
                let (pitch, overlap) = (pitch(of: above), overlap(of: above))
                if overlap == 0 || pitch <= 0 || aboveY + pitch + overlap <= window.offset { break }
            }
            if aboveY <= window.offset { reachedTop = true }  // this row IS the top-visible one
            above -= 1
        }
        return (placed, last, y)
    }

    /// Places the anchor for a request that counts from this column's top or
    /// end (``ScrollContentWindow/edge``) rather than its own position — a
    /// column above has just moved its anchor in, or fills to this column from
    /// the row above or below — and sets the position to match, so the walk
    /// that follows moves from there and the request is the position's from
    /// then on.
    ///
    /// From the top, the anchor is the first row with nothing hidden, at
    /// position 0, and the walk to the offset is exact up to four screens in
    /// (`advanceAnchor`). From the end, the rows are walked up from the last by
    /// their exact pitches until they cover the lines between the viewport's
    /// top and the column's end, and the position puts that end at the
    /// column's end as last reported, or, before any report, at the rows the
    /// walk covered plus the rows above them (``estimatedEnd(covered:above:)``)
    /// — the column's own lines need not start at its first row's top, but
    /// must hold every row the walk measured — or, when every row fits below
    /// the viewport's top, puts the first row's top where the rows end it.
    func enter(edgeOf window: inout ScrollContentWindow) {
        switch window.edge {
        case .position:
            return
        case .top:
            anchor.ordinal = 0
            anchor.key = key(at: 0)
            anchor.within = 0
            anchor.derivedOffset = 0
        case .end:
            let line = -window.offset
            let (ordinal, covered) = tail(covering: line)
            anchor.ordinal = ordinal
            anchor.key = key(at: ordinal)
            if ordinal == 0, covered <= line {
                anchor.within = 0
                window.offset = covered - line
            } else {
                anchor.within = covered - line
                let end = anchor.reportedTotal ?? estimatedEnd(covered: covered, above: ordinal)
                window.offset = max(end, covered) - line
            }
            anchor.derivedOffset = window.offset
        }
        window.edge = .position
    }

    /// The column's end in its own lines, first entered from below: the
    /// `covered` lines of the rows the walk measured up from the last, below
    /// the `above` rows it did not reach — each measured, in a column that
    /// walks its jumps (a few rows, of heights an average does not describe),
    /// else priced at the running pitch, which the walk has just refined.
    ///
    /// Read after the walk, not before it, as the callers once worked it out
    /// (`count × estimatedPitch`): the end is where the column's lines put its
    /// top, and a column above takes a pulled child's end as its height, so a
    /// short end moved every line above it. A lazy stack entered from below on
    /// its first draw priced every row at the one-line floor, its spacing left
    /// out (280 rows at spacing 2 ended at 278 lines, not 838); the next frame,
    /// drawn by uniform arithmetic in exact lines, read the position the walk
    /// had answered in those short lines, and Page Up from the end landed 187
    /// rows up. And a column of a header over such a stack, priced after the
    /// walk at its average, ended twice as far down as it does.
    private func estimatedEnd(covered: Int, above: Int) -> Int {
        guard walksJumps else { return covered.saturatingAdding(estimatedLines(ofRows: above)) }
        return (0..<above).reduce(covered) { $0 + pitch(of: $1) }
    }
}
