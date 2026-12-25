//  🖥️ TUI — A Terminal UI framework for Swift
//  ASCIIPalette+SearchIndex.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUIStyling

// MARK: - Answering exactly, without walking every entry

extension ASCIIPalette {

    /// For every cell of the perceptually-spaced 5-bit grid, the entries that
    /// can be the nearest to SOME colour inside that cell — so a search over
    /// them is the exact search, over a handful of entries instead of all of
    /// them.
    ///
    /// ## Why a second structure beside the quantisation table
    ///
    /// ``quantisationTable()`` answers per cell and is right wherever a cell
    /// lies inside one entry's region; on a boundary cell it falls back to the
    /// full walk, and for ``ansi256`` it does not even do that, because 240
    /// entries leave two thirds of the cells on a boundary and the fallback
    /// would have cost most of what the table saved. That is the pixel path's
    /// trade, documented there, and it accepts a percent of near-boundary
    /// disagreements for a lookup that is one load.
    ///
    /// The glyph path never took that trade — it wanted the exact answer and
    /// paid a full walk per cell for it: 240 OKLab distances a cell, which the
    /// profile of the half-block renderer showed to be most of a frame once
    /// the colour spelling was fixed (513 ns a cell at `.ansi256`, 606 at a
    /// 256-shade palette). This index gives the exact answer at a fraction of
    /// that, and the table's boundary fallback can use it too.
    ///
    /// ## How it is exact
    ///
    /// For a cell with centre `c` and every colour in it within `r` of `c`
    /// (in OKLab), let `n` be the entry nearest `c`. For any colour `p` in the
    /// cell, its nearest entry `m` satisfies
    /// `|m − c| ≤ |m − p| + r ≤ |n − p| + r ≤ |n − c| + 2r`. So every entry
    /// within `|n − c| + 2r` of the centre is a candidate and no other entry
    /// can win anywhere in the cell. The radius is the farthest of the cell's
    /// eight sRGB corners from its centre in OKLab, widened by a tenth for the
    /// curvature a bucket has between its corners; widening only ever ADDS
    /// candidates, so it costs a distance or two and never an answer.
    ///
    /// Ties resolve as the walk resolves them — the lowest index among the
    /// equally near — because the candidates are kept in index order and
    /// compared with the same strict `<`. ``PaletteSearchIndexTests`` checks
    /// the index against the walk over every cell corner and a broad sample
    /// of the gamut, for the two large built-in palettes and an adaptive one.
    final class SearchIndex: Sendable {
        /// `offsets[cell]..<offsets[cell + 1]` indexes `candidates`.
        private let offsets: [Int32]
        private let candidates: [UInt8]
        /// The entries the index was built over, for the distance walk.
        private let entries: [Entry]

        init(entries: [Entry]) {
            self.entries = entries
            let span = 1 << ASCIIPalette.quantisationBits
            let cells = ASCIIPalette.quantisationCells
            var offsets = [Int32](repeating: 0, count: cells + 1)
            var candidates: [UInt8] = []
            candidates.reserveCapacity(cells * 3)
            // The byte range each bucket covers, for the cell corners.
            var first = [Int](repeating: -1, count: span)
            var last = [Int](repeating: 0, count: span)
            for value in 0...255 {
                let bucket = Int(ASCIIPalette.quantisationBucket[value])
                if first[bucket] < 0 { first[bucket] = value }
                last[bucket] = value
            }
            var distances = [Double](repeating: 0, count: entries.count)
            for red in 0..<span {
                for green in 0..<span {
                    for blue in 0..<span {
                        let cell = (red << (2 * ASCIIPalette.quantisationBits)) | (green << ASCIIPalette.quantisationBits) | blue
                        // A bucket no byte falls in — the perceptual spacing
                        // leaves a few — is a cell no pixel can land in, so it
                        // gets no candidates rather than a corner it lacks.
                        guard first[red] >= 0, first[green] >= 0, first[blue] >= 0 else {
                            offsets[cell + 1] = Int32(candidates.count)
                            continue
                        }
                        let centre = Color.oklab(
                            red: ASCIIPalette.quantisationRepresentative[red],
                            green: ASCIIPalette.quantisationRepresentative[green],
                            blue: ASCIIPalette.quantisationRepresentative[blue])
                        // The cell's reach: its farthest corner from the centre.
                        var radius = 0.0
                        for corner in 0..<8 {
                            let lab = Color.oklab(
                                red: UInt8(corner & 1 == 0 ? first[red] : last[red]),
                                green: UInt8(corner & 2 == 0 ? first[green] : last[green]),
                                blue: UInt8(corner & 4 == 0 ? first[blue] : last[blue]))
                            let dl = lab.l - centre.l, da = lab.a - centre.a, db = lab.b - centre.b
                            radius = max(radius, (dl * dl + da * da + db * db).squareRoot())
                        }
                        radius = radius * 1.1 + 1e-6
                        let reach = Self.measure(from: centre, to: entries, into: &distances) + 2 * radius
                        Self.append(within: reach, of: distances, to: &candidates)
                        offsets[cell + 1] = Int32(candidates.count)
                    }
                }
            }
            self.offsets = offsets
            self.candidates = candidates
        }

        /// Writes each entry's distance from `centre` into `distances`, and
        /// returns the least of them.
        ///
        /// This and ``append(within:of:to:)`` are the build's inner loops, run
        /// once per entry per cell — 32,768 cells by ``ansi256``'s 240 entries,
        /// eight million times each. Written over buffer pointers with plain
        /// `while` loops, not `enumerated()` and a `where` clause: optimised
        /// the two compile to the same code, but a DEBUG build runs generic
        /// iterators unspecialised, a metadata lookup and a witness call a
        /// step, and that made the build two seconds of the first frame that
        /// drew a picture at 256 colours (the Colors page's photograph, which
        /// the PTY smoke's xterm-256color opens second: 2.0 s alone, 3 to 5 s
        /// on a loaded machine, against a 10 s limit). The arithmetic is the
        /// same expression in the same order, so every distance, and so every
        /// candidate list, is the one the iterators built
        /// (`PaletteSearchIndexTests`).
        private static func measure(
            from centre: (l: Double, a: Double, b: Double), to entries: [Entry], into distances: inout [Double]
        ) -> Double {
            var nearest = Double.infinity
            entries.withUnsafeBufferPointer { entries in
                distances.withUnsafeMutableBufferPointer { distances in
                    var index = 0
                    let count = entries.count
                    while index < count {
                        let entry = unsafe entries[index]
                        let dl = centre.l - entry.lightness, da = centre.a - entry.a, db = centre.b - entry.b
                        let distance = (dl * dl + da * da + db * db).squareRoot()
                        unsafe distances[index] = distance
                        if distance < nearest { nearest = distance }
                        index += 1
                    }
                }
            }
            return nearest
        }

        /// Appends, in index order, every entry whose distance in `distances`
        /// is within `reach`. See ``measure(from:to:into:)`` for why it is
        /// written as it is.
        private static func append(within reach: Double, of distances: [Double], to candidates: inout [UInt8]) {
            distances.withUnsafeBufferPointer { distances in
                var index = 0
                let count = distances.count
                while index < count {
                    if unsafe distances[index] <= reach { candidates.append(UInt8(index)) }
                    index += 1
                }
            }
        }

        /// How many candidates the index holds in all — a diagnostic, and
        /// what the tests use to say the lists are short.
        var candidateCount: Int { candidates.count }

        /// The exact nearest entry to `pixel`: the walk, over the cell's
        /// candidates only.
        @inline(__always)
        func nearestIndex(to pixel: RGBA) -> Int {
            let cell = ASCIIPalette.quantisationCell(for: pixel)
            let target = Color.oklab(red: pixel.r, green: pixel.g, blue: pixel.b)
            var best = 0
            var bestDistance = Double.infinity
            offsets.withUnsafeBufferPointer { offsets in
                candidates.withUnsafeBufferPointer { candidates in
                    entries.withUnsafeBufferPointer { entries in
                        var position = unsafe Int(offsets[cell])
                        let end = unsafe Int(offsets[cell + 1])
                        while position < end {
                            let index = unsafe Int(candidates[position])
                            let entry = unsafe entries[index]
                            let dl = target.l - entry.lightness
                            let da = target.a - entry.a
                            let db = target.b - entry.b
                            let distance = dl * dl + da * da + db * db
                            if distance < bestDistance {
                                bestDistance = distance
                                best = index
                            }
                            position += 1
                        }
                    }
                }
            }
            return best
        }
    }

    /// Palettes with more entries than this search through an index; the
    /// rest walk. Sixteen entries walk in about the time a bucket lookup and
    /// two candidates take, and ``ansi16`` is exactly sixteen.
    static let indexedEntryThreshold = 16

    /// This palette's index, built on first use and shared by every palette
    /// whose entries measure the same — so a `.shades(256)` made afresh each
    /// frame does not build one each frame, and every copy of one palette
    /// shares one.
    /// `nil` for a palette with more entries than a byte can name, exactly as
    /// ``quantisationTable()`` declines one and for the same reason: the
    /// candidate lists store an entry index in a `UInt8`, so building an index
    /// for the 257th entry trapped on `UInt8(index)` — on the FIRST pixel
    /// looked up, taking the app with it. Those palettes take the exact walk
    /// instead, which is what the index is measured against.
    var searchIndex: SearchIndex? {
        guard entries.count <= Self.indexableEntryLimit else { return nil }
        return search.index(for: self)
    }

    /// Minimum lookup count before a picture-derived adaptive palette pays to
    /// build a 32,768-cell search index instead of walking entries linearly.
    static let derivedIndexLookupThreshold = 25_000

    /// The index ``nearestIndex(to:)`` will actually consult, or `nil` where it
    /// consults none — what a loop asking per cell or per pixel resolves ONCE
    /// and hands to `nearestIndex(to:using:)`.
    ///
    /// Not ``searchIndex``, which is the lazy BUILDER: that one builds an index
    /// for any palette a byte can index, so reading it for a three-entry
    /// palette would build 32,768 cells of candidate lists the search will
    /// never look at. The two gates — a ramp searches nothing, and a palette at
    /// or below ``indexedEntryThreshold`` walks faster than it can look a
    /// bucket up — live here so that no loop has to restate them, and so that
    /// resolving costs the handle's lock once instead of once a cell.
    var consultedSearchIndex: SearchIndex? {
        guard mapping == .nearestColor, entries.count > Self.indexedEntryThreshold else { return nil }
        return searchIndex
    }

    /// ``consultedSearchIndex`` for a caller that knows it will make `lookups`
    /// queries: uses an already-cached index if present, otherwise skips
    /// building a 32,768-cell index for a picture-derived adaptive palette when
    /// walking is cheaper than building.
    func consultedSearchIndex(forLookups lookups: Int) -> SearchIndex? {
        guard mapping == .nearestColor, entries.count > Self.indexedEntryThreshold else { return nil }
        guard entries.count <= Self.indexableEntryLimit else { return nil }
        if let cached = search.cachedIndex(for: self) { return cached }
        if isDerived, lookups < Self.derivedIndexLookupThreshold { return nil }
        return searchIndex
    }

    /// The per-instance memo, and the process-wide cache behind it.
    ///
    /// A reference held by every copy of the palette, so the first search
    /// pays a hash of the entries (once per palette instance) and every later
    /// one pays a lock. The cache behind it is keyed by the entries' RGB and
    /// keeps the last few, the way `Color.quantisedRamp` keeps ramps.
    final class SearchIndexHandle: Sendable {
        private let index = Mutex<SearchIndex?>(nil)

        func cachedIndex(for palette: ASCIIPalette) -> SearchIndex? {
            index.withLock { index in
                if let index { return index }
                guard let cached = SearchIndexCache.cachedIndex(for: palette.entries) else { return nil }
                index = cached
                return cached
            }
        }

        func index(for palette: ASCIIPalette) -> SearchIndex {
            index.withLock { index in
                if let index { return index }
                let built = SearchIndexCache.index(for: palette.entries)
                index = built
                return built
            }
        }
    }

    // Allowed under the owner's ruling SINGLETON-CACHES (2026-10-23).
    /// The process-wide store behind every palette's index.
    ///
    /// A static, and not a singleton in the sense of the project's "No
    /// Singletons" rule: it is a
    /// private, bounded memo of a pure function of the entries' RGB, and
    /// nothing outside it can tell a hit from a miss, so there is nothing for
    /// an app or a test to inject. A cache that held anything observable would
    /// not qualify.
    enum SearchIndexCache {
        /// One palette's index, built once, by whichever thread asks first.
        private final class Slot: Sendable {
            let index = Mutex<SearchIndex?>(nil)
        }

        private struct State {
            var slots: [[UInt32]: Slot] = [:]
            var order: [[UInt32]] = []
        }

        private static let state = Mutex(State())
        private static let capacity = 8

        /// The index of `entries`, built the first time they are asked for: it
        /// is pure, and two threads asking at once should not both pay for it.
        ///
        /// Built under the lock of its own slot, never under the store's. The
        /// store's lock is held only to find a slot, so a thread asking for an
        /// index already built — or for another palette's — does not wait for a
        /// build; only a thread asking for the very index being built waits,
        /// for the one build it would otherwise make itself. Built under the
        /// store's lock, as it was, a build — tens of milliseconds optimised,
        /// seconds not — held up every lookup of every palette, and a picture
        /// converted on the cooperative pool parked a pool thread behind a
        /// palette it did not use (`PaletteSearchIndexStoreTests`).
        ///
        /// Keyed by what each entry MEASURES, its RGB packed into a `UInt32`,
        /// not by the colours as written.
        ///
        /// An index is a function of the entries alone: each one's OKLab is
        /// computed from its RGB (`ASCIIPalette.entry(for:)`, the only place an
        /// entry is made), and the index stores nothing else. The colours are
        /// NOT a function of the entries, and that is the hole this closes. A
        /// slot entry measures as the colour the terminal reported for it, or
        /// as xterm's value while it has reported none, so one list of colours
        /// made before a report and again after is two palettes with different
        /// entries and equal colours. Keyed by the colours, the second was
        /// searched through the first's index, which carries the first's entries,
        /// and answered as the terminal it no longer was: measured, (220, 0, 0)
        /// took slot 1 on Apple Terminal "Basic" where its own walk takes slot 9.
        ///
        /// Two palettes spelled differently that measure the same now share an
        /// index, which is right for the same reason: they search identically.
        /// Returns an already-built index for `entries` without triggering a build.
        static func cachedIndex(for entries: [Entry]) -> SearchIndex? {
            let key = entries.map { UInt32($0.rgba.r) << 16 | UInt32($0.rgba.g) << 8 | UInt32($0.rgba.b) }
            let slot = state.withLock { $0.slots[key] }
            return slot?.index.withLock { $0 }
        }

        static func index(
            for entries: [Entry], build: ([Entry]) -> SearchIndex = { SearchIndex(entries: $0) }
        ) -> SearchIndex {
            let key = entries.map { UInt32($0.rgba.r) << 16 | UInt32($0.rgba.g) << 8 | UInt32($0.rgba.b) }
            let slot = state.withLock { state in
                if let slot = state.slots[key] { return slot }
                let slot = Slot()
                state.slots[key] = slot
                state.order.append(key)
                if state.order.count > capacity {
                    // A thread holding an evicted slot still gets its index.
                    state.slots.removeValue(forKey: state.order.removeFirst())
                }
                return slot
            }
            return slot.index.withLock { index in
                if let index { return index }
                let built = build(entries)
                index = built
                return built
            }
        }
    }
}
