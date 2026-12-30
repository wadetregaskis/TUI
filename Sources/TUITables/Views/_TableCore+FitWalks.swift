//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+FitWalks.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Kept `.fit` walks

    /// The width a `.fit` column needs, answered from its kept record
    /// (``_TableFitRecord``) where that can be done exactly, and walking only
    /// what it cannot: nothing for rows already read, the new rows for a
    /// collection that only grew, the changed ones for one edited in place
    /// (``_TableFitRecord/changedRows(in:count:)``), and every row for one that
    /// lost, gained or reordered rows — so a removed widest row narrows the
    /// column, as a walk would.
    ///
    /// What ``fitWidth(of:cappedAt:context:)`` asks on a miss of its render
    /// cache entry, under the same observation and lease, which holds what
    /// the record's walks observed (``_TableFitRecord/use(in:)``).
    func keptFitWidth(
        of column: _TableColumnSpec<Value>, cappedAt cap: Int?, signature: AnyEquatableBox?,
        context: RenderContext
    ) -> Int {
        let header = fitHeaderWidth(of: column, context: context)
        var walk = _TableFitWalk()
        guard let signature, let records = fitRecords(context) else {
            walkFitCells(of: column, continuing: &walk, header: header, cappedAt: cap, context: context)
            return max(header, walk.widest)
        }
        let place = column.place
        let probeWidth = column.laysOutItsOwnLines ? cap ?? context.availableWidth : nil
        let wraps = column.laysOutItsOwnLines && column.lineLimit > 1
        let count = data.count
        // What an extension files: the prefix as checked as the challenge left
        // it, and the leases of the walks that read it.
        var inheritedVerification: Int?
        var inheritedLeases: [ObservationLease] = []
        let disclosesOutline = outline != nil && column.declarationIndex == allColumns.first?.declarationIndex
        if var record = records.columns[place], record.isCurrent(in: context),
            record.isLaidOutAlike(at: probeWidth, wraps: wraps, disclosesOutline: disclosesOutline),
            record.source == _TableFitSource(valueKeyPath: column.valueKeyPath, cellFormat: column.cellFormat),
            record.answers(header: header, cap: cap)
        {
            var whole = record.covered == count && record.rows == signature
            var changed: [Int] = []
            // Not a column that draws an outline's triangles: a row's cell
            // there is as wide as its depth, which its value does not say.
            if !whole, !disclosesOutline, let rows = record.changedRows(in: signature, count: count) {
                (whole, changed) = (true, rows)
            }
            if whole || (record.covered <= count && signature.extends(record.rows)) {
                // The drawn rows only when the collection did not move: a
                // collection that grew has its new rows walked below.
                let drawn = whole ? records.drawn : 0..<0
                if challengeFitRecord(
                    &record, of: column, drawn: drawn, changed: changed, header: header, cappedAt: cap, context: context)
                {
                    if !changed.isEmpty { record.rows = signature }
                    records.columns[place] = record
                    record.use(in: context)
                    if whole { return max(header, record.widest) }
                    walk = _TableFitWalk(
                        widest: record.widest, widestOrdinal: record.widestOrdinal, runnerUp: record.runnerUp,
                        walked: record.covered)
                    inheritedVerification = record.verifiedGeneration
                    inheritedLeases = record.walkLeases + [record.challengeLease].compactMap { $0 }
                } else {
                    // Falsified, so gone: kept, it would only be challenged again.
                    records.columns[place] = nil
                }
            }
        }

        let leaseMark = context.renderCache?.leases.beginComputation()
        let keepable = readingNothingVolatile(context) {
            walkFitCells(of: column, continuing: &walk, header: header, cappedAt: cap, context: $0)
        }
        let walkLease = context.renderCache?.leases.endComputation(leaseMark)
        // A walk the cap stopped knows a lower bound, not a maximum; one that
        // read something that moves on its own, or under an environment that
        // cannot be compared, knows a maximum for this frame only.
        if keepable, !walk.stopped, !context.environment.hasUncomparableEnvironmentValue {
            records.columns[place] = _TableFitRecord(
                rows: signature, covered: walk.walked, probeWidth: probeWidth, wraps: wraps,
                disclosesOutline: disclosesOutline,
                source: _TableFitSource(valueKeyPath: column.valueKeyPath, cellFormat: column.cellFormat),
                widest: walk.widest, widestOrdinal: walk.widestOrdinal, runnerUp: walk.runnerUp,
                widthGeneration: TerminalWidthTraits.generation,
                measureGeneration: context.generationIgnoringIdealWidth,
                clearGeneration: context.renderCache?.clearGeneration ?? 0,
                verifiedGeneration: inheritedVerification ?? (context.renderCache?.sizeClearGeneration ?? 0),
                walkLeases: inheritedLeases + [walkLease].compactMap { $0 },
                challengeLease: nil)
        }
        return max(header, walk.widest)
    }

    /// Reads again, after a size clear the record has not seen — a write
    /// somewhere above the table — the row that decided its maximum and, for
    /// an unchanged collection, the rows the last frame drew: `ContentWidthRecord`'s
    /// challenge (`_VStackCore.challenge`), whose reasoning and residue this
    /// shares. `true`, with the record moved to what was read, when the
    /// maximum is still known exactly; `false` when only a walk can say.
    ///
    /// And after an edit in place the rows it `changed`, whether or not
    /// anything was cleared: every other row is at most the runner-up, so the
    /// widest of those read is the widest of all wherever it is at least that.
    /// Not where the widest row was not edited and is another width: something
    /// every cell may draw from has changed with the rows, and an edit that
    /// walked them all used to put that right. What they read is held with the
    /// walks' leases, not the challenge's, which the next challenge, reading
    /// other rows, lets go.
    private func challengeFitRecord(
        _ record: inout _TableFitRecord, of column: _TableColumnSpec<Value>, drawn: Range<Int>, changed: [Int],
        header: Int, cappedAt cap: Int?, context: RenderContext
    ) -> Bool {
        guard !changed.isEmpty || record.verifiedGeneration != (context.renderCache?.sizeClearGeneration ?? 0)
        else { return true }
        // What this challenge reads lives under a lease of its own, which the
        // record keeps once the challenge answers — replacing the last one's.
        let leaseMark = context.renderCache?.leases.beginComputation()
        var leaseTaken = false
        defer {
            if !leaseTaken { _ = context.renderCache?.leases.endComputation(leaseMark) }
        }
        let limit = cap ?? Int.max
        let reach = min(record.covered, data.count)
        let widestOrdinal = record.widestOrdinal
        var read = _TableFitWalk(runnerUp: record.runnerUp)
        var known = true
        let keepable = readingNothingVolatile(context) { context in
            // Every row read here is known exactly; every other row is at most
            // the runner-up, on the challenge's premise that it did not move.
            // The changed rows are few, and in order.
            var ordinals = drawn.clamped(to: 0..<reach).filter { $0 != widestOrdinal && !changed.contains($0) }
            ordinals += changed.filter { $0 != widestOrdinal }
            if let widestOrdinal {
                guard widestOrdinal < data.count else { return known = false }
                ordinals.insert(widestOrdinal, at: 0)
            }
            readFitCells(of: column, at: ordinals, cappedAt: cap, context: context) { ordinal, width in
                guard max(header, width) < limit else {
                    known = false
                    return false
                }
                // The widest row, not among those edited, and another width: what the
                // cells draw from besides their rows has changed, for rows not read too.
                if !changed.isEmpty, ordinal == widestOrdinal, width != record.widest, !changed.contains(ordinal) {
                    known = false
                    return false
                }
                read.note(width, at: ordinal)
                return true
            }
        }
        // Narrower than the bound on the rows NOT read: one of them may be the
        // widest now, and only a walk can say which.
        guard known, read.widestOrdinal == nil || read.widest >= record.runnerUp else { return false }
        // A changed row whose cell moves on its own, or was read under an
        // environment that cannot be compared, is known for this frame only.
        guard changed.isEmpty || (keepable && !context.environment.hasUncomparableEnvironmentValue) else { return false }
        leaseTaken = true
        let lease = context.renderCache?.leases.endComputation(leaseMark)
        if !changed.isEmpty, let lease {
            record.walkLeases.append(lease)
            record.challengeLease = nil
        } else {
            record.challengeLease = lease
        }
        record.widest = read.widest
        record.widestOrdinal = read.widestOrdinal
        record.runnerUp = read.runnerUp
        // Read AFTER the cells: a clear a read itself caused is one this
        // answer reflects.
        if keepable, !context.environment.hasUncomparableEnvironmentValue {
            record.verifiedGeneration = context.renderCache?.sizeClearGeneration ?? 0
        }
        return true
    }

    /// Runs `read` under a volatile-read tracker — the pass's, or one of its
    /// own where the pass has none — and answers whether it read nothing that
    /// moves on its own, so what it found may be kept past this frame.
    private func readingNothingVolatile(_ context: RenderContext, _ read: (RenderContext) -> Void) -> Bool {
        if let tracker = context.environment.volatileReadTracker {
            let before = tracker.cacheUnsafeCount
            read(context)
            return tracker.cacheUnsafeCount == before
        }
        let tracker = VolatileReadTracker()
        context.withVolatileReadTracker(tracker) { read($0) }
        return tracker.cacheUnsafeCount == 0
    }

    /// This table's `.fit` records, made where there are none yet — `nil`
    /// outside a pass with state and a cache — and emptied when a cell closure
    /// read an `@Observable` that has since changed: the walks' scopes report
    /// at this table's identity, and the change may be in a row no challenge
    /// reads.
    ///
    /// Made from a measure too: every field in it is derived from the rows,
    /// the case `StackContentWidth.swift`'s "Why rung 3 may be written from a
    /// measure" sets out.
    func fitRecords(_ context: RenderContext) -> _TableFitRecords? {
        guard let storage = context.stateStorage, let cache = context.renderCache else { return nil }
        let records = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.fitRecords),
            default: _TableFitRecords()
        ).value
        if cache.link.takeObservedChange(forReportAt: context.identity) { records.columns.removeAll() }
        return records
    }

    /// A cell's width in cells: its widest line when it arrived laid out.
    static func widestLine(of value: String, laidOut: Bool) -> Int {
        guard laidOut, value.containsLineFeed else { return value.strippedLength }
        return value.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).strippedLength }.max() ?? 0
    }
}
