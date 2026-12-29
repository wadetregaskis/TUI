//  🖥️ TUI — A Terminal UI framework for Swift
//  RowRefusalMemory.swift
//
//  What a list's rows refused — `.deleteDisabled()`, `.moveDisabled()`,
//  `.selectionDisabled()` — kept from frame to frame by row id.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// What a list keeps a row's refusals under from one frame to the next: its
/// row id where it has one, which follows the row wherever the data moves it,
/// and otherwise its place, which is all a row the selection cannot name has.
enum RowRefusalKey: Hashable {
    /// A row with a row id (its selection value).
    case id(AnyHashable)
    /// A row with none, at this list row.
    case place(Int)
}

// Owner's ruling O-04 (2026-11-21): keep refusals across frames by row id.
// Hunt findings LISTS-1 and LISTS-2: the off-screen refusals this fixed.
/// The refusals a `List`'s rows reported as they drew, kept across frames by
/// row id, so that only a row no frame has drawn is unknown.
///
/// A row reports what it refuses only as it renders (``RowEditRestrictions``
/// explains why it cannot be read off the row's structure), and the list
/// draws only its window. Rebuilt from each frame's rows alone, the list
/// forgot a locked row the moment it scrolled away: Delete removed a
/// `.deleteDisabled()` row whose cursor row had been wheeled out of sight, and
/// Select All selected the `.selectionDisabled()` rows off screen. Kept
/// here, a refusal stands until its row
/// draws again without reporting it, or leaves the data.
///
/// Only refusing rows are kept, so a list whose rows refuse nothing keeps
/// nothing and pays nothing for it.
struct RowRefusalMemory {
    /// Each refusing row, by key, with the list row it was last found at.
    private var entries: [RowRefusalKey: (row: Int, refusals: RowRefusals)] = [:]

    /// Off-screen rows already probed during the current anchored span that
    /// refused nothing, keyed by row key to the row index they were verified
    /// at. Cleared whenever the anchor changes/clears or the row count changes.
    private var probedClean: [RowRefusalKey: Int] = [:]

    /// The row count of the frame last settled: a row kept by its place is
    /// another row once the count changes.
    private var rowCount = 0

    /// How many times something may have been forgotten, or a refusal
    /// learned: while it stands, a row learned to refuse nothing is known to,
    /// where it was, and no refusal is kept that was not.
    private(set) var changes = 0

    /// Whether any row's refusal is kept.
    var keepsAny: Bool { !entries.isEmpty }

    /// The list rows refusing deletion.
    private(set) var deleteDisabled: Set<Int> = []
    /// The list rows refusing to be moved.
    private(set) var moveDisabled: Set<Int> = []
    /// The list rows refusing to be selected.
    private(set) var selectionDisabled: Set<Int> = []

    /// Whether a refusal is kept under `key`: what lets a bulk key skip a row
    /// it already knows refuses.
    func keeps(_ key: RowRefusalKey) -> Bool { entries[key] != nil }

    /// Whether `key` at `row` already has a known answer (either a kept refusal
    /// or a clean probe at this same row during the current anchored span).
    func isKnown(_ key: RowRefusalKey, at row: Int) -> Bool {
        entries[key] != nil || probedClean[key] == row
    }

    /// Drops the probed-clean cache when the anchored span ends or moves.
    mutating func clearProbedClean() {
        guard !probedClean.isEmpty else { return }
        probedClean.removeAll()
        changes += 1
    }

    /// Settles what is known after a frame: each kept row is found again among
    /// `count` rows (by its key, where the data moved it) or dropped with the
    /// data that held it; a kept row that `hasRendered` without a report is
    /// forgotten; and every row that reported is kept with what it reported.
    ///
    /// - Parameters:
    ///   - count: The frame's row count.
    ///   - reports: What the rows that drew reported, by list row.
    ///   - keyAt: The key of the row at a list row.
    ///   - hasRendered: Whether the row at a list row drew this frame.
    mutating func settle(
        count: Int, reports: [Int: RowRefusals], keyAt: (Int) -> RowRefusalKey, hasRendered: (Int) -> Bool
    ) {
        defer { rowCount = count }
        if count != rowCount { clearProbedClean() }
        // The list that refuses nothing, which is nearly every list: nothing
        // to find, nothing to drop.
        guard !entries.isEmpty || !reports.isEmpty else { return }
        changes += 1
        if count != rowCount { entries = entries.filter { if case .place = $0.key { false } else { true } } }
        relocate(count: count, keyAt: keyAt)
        for (key, entry) in entries where reports[entry.row] == nil && hasRendered(entry.row) {
            entries[key] = nil
        }
        // From the last row up, so that of two rows given one id it is the
        // first that is kept, not whichever the dictionary has last.
        for (row, refusals) in reports.sorted(by: { $0.key > $1.key }) {
            let key = keyAt(row)
            entries[key] = (row, refusals)
            probedClean[key] = nil
        }
        publish()
    }

    /// Keeps what the row at `row`, keyed `key`, was just found to refuse —
    /// by a probe the key that acts on it asked for — or records it as clean
    /// for the current anchored span. The sets change only at the ``publish()``
    /// that follows: a key learns thousands of rows at once.
    mutating func learn(_ refusals: RowRefusals, key: RowRefusalKey, row: Int) {
        if refusals.isEmpty {
            entries[key] = nil
            probedClean[key] = row
        } else {
            entries[key] = (row, refusals)
            probedClean[key] = nil
            changes += 1
        }
    }

    /// Finds each kept row whose key no longer names the row it was at,
    /// in one walk of the rows, and drops the ones the data no longer holds.
    private mutating func relocate(count: Int, keyAt: (Int) -> RowRefusalKey) {
        var lost = Set(entries.compactMap { key, entry in entry.row < count && keyAt(entry.row) == key ? nil : key })
        guard !lost.isEmpty else { return }
        var found: [RowRefusalKey: Int] = [:]
        for row in 0..<count {
            let key = keyAt(row)
            guard lost.remove(key) != nil else { continue }
            found[key] = row
            if lost.isEmpty { break }
        }
        for key in lost { entries[key] = nil }
        for (key, row) in found { entries[key]?.row = row }
    }

    /// The three sets the handler reads, from the kept rows.
    mutating func publish() {
        var delete = Set<Int>()
        var move = Set<Int>()
        var selection = Set<Int>()
        for entry in entries.values {
            if entry.refusals.contains(.delete) { delete.insert(entry.row) }
            if entry.refusals.contains(.move) { move.insert(entry.row) }
            if entry.refusals.contains(.selection) { selection.insert(entry.row) }
        }
        (deleteDisabled, moveDisabled, selectionDisabled) = (delete, move, selection)
    }
}
