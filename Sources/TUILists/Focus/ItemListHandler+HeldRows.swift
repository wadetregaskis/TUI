//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+HeldRows.swift
//
//  The rows in hand, kept in hand when the rows change under them. A move is
//  remembered by offsets (`RowReorder`), and a keyboard move stays open for
//  as long as its user thinks about it: a row arriving above from a feed or a
//  sync left every offset on the row before, so Return moved a row nobody
//  had picked up. The cursor, the top row and an anchor already follow their
//  rows by name through a change (`ItemListHandler+CursorRow.swift`); this is
//  the same for a move.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

extension ItemListHandler {
    /// The row a landing slot stands beside, and where that row was: what a
    /// slot is found by once the rows have changed. A slot is numbered with
    /// the rows in hand taken out, so it is a place between two rows, and it
    /// stays before the row it was drawn before; the slot after the last row
    /// stays after that one, so a row arriving at the end goes below it.
    enum SlotMark {
        case before(RowName, at: Int)
        case after(RowName, at: Int)
        /// No slot, a slot beside a row with no name, or one remembered for a
        /// slot the user has moved since.
        case unknown
    }

    /// What the last frame knew of the rows in hand.
    struct HeldRowsMemory {
        /// The move as that frame drew it: the names are of its offsets.
        let reorder: RowReorder
        /// The rows in hand, in the order of their offsets.
        let names: [RowName]
        /// The row the landing slot stood beside.
        let slot: SlotMark
        /// The row beside the place the rows were picked up from, where a
        /// live move has taken them from it and a cancel takes them back.
        let home: SlotMark

        /// Whether `reorder` still holds the rows the names were read from,
        /// at the offsets they were read at.
        func names(areOf reorder: RowReorder) -> Bool {
            self.reorder.held == reorder.held && self.reorder.grabbedOffset == reorder.grabbedOffset
                && self.reorder.currentOffset == reorder.currentOffset
        }
    }

    /// The offset of the row a slot numbered with `held` taken out stands
    /// before: the `slot`-th row not in hand, which is past the rows for the
    /// slot after the last. One pass over the rows in hand, not over the list
    /// (``reorderInsertionOffset(forSlot:removed:)`` counts every row).
    private func rowOffset(beforeSlot slot: Int, removed held: IndexSet) -> Int {
        var offset = slot
        for index in held {
            guard index <= offset else { break }
            offset += 1
        }
        return offset
    }

    private func mark(ofSlot slot: Int?, removed held: IndexSet) -> SlotMark {
        guard let slot else { return .unknown }
        let next = rowOffset(beforeSlot: slot, removed: held)
        if next < itemCount {
            return rowName(at: next).map { .before($0, at: next) } ?? .unknown
        }
        guard slot > 0 else { return .unknown }
        let last = rowOffset(beforeSlot: slot - 1, removed: held)
        return rowName(at: last).map { .after($0, at: last) } ?? .unknown
    }

    private func stands(_ mark: SlotMark) -> Bool {
        switch mark {
        case .before(let name, let index), .after(let name, let index): rowName(at: index) == name
        case .unknown: true
        }
    }

    /// The slot `mark` names among the rows as they are, numbered with
    /// `held` taken out; `nil` where it names none, or its row has gone.
    private func slot(of mark: SlotMark, removed held: IndexSet) -> Int? {
        switch mark {
        case .before(let name, let index):
            return self.index(ofName: name, near: index).map { reorderClosedUpIndex($0, removed: held) }
        case .after(let name, let index):
            return self.index(ofName: name, near: index).map { reorderClosedUpIndex($0, removed: held) + 1 }
        case .unknown:
            return nil
        }
    }

    /// Finds the rows in hand again, by name, when the rows changed under
    /// them since the last frame, and numbers the move by where they are
    /// now: the rows, the place they came from and the landing slot. Render
    /// pass only, beside ``followCursorRow(from:ownMovePending:)``.
    ///
    /// Only for a move whose offsets are the ones the names were read at. A
    /// step of a live move numbers the rows where it has sent them, and they
    /// may not be there yet (an `onMove` that moves them later): the names
    /// wait until a frame finds them there
    /// (``rememberHeldRows(ownMovePending:)``), so a move of the list's own
    /// is never taken for a change under it.
    ///
    /// A row in hand that has left the data ends the move, and nothing is
    /// moved: there is no saying where the rest were meant to go without it.
    ///
    /// Costs three name reads and the slots' on a frame whose rows did not
    /// change, however many rows are in hand: the first, the last and the
    /// one picked up stand for the rest, which are looked for only once one
    /// of those has moved.
    func followHeldRows() {
        guard let memory = heldRowsMemory, let reorder, memory.names(areOf: reorder),
            memory.names.count == reorder.held.count, reorder.primaryRank < memory.names.count
        else { return }
        let offsets = Array(reorder.held)
        let slotIsRemembered = memory.reorder.targetOffset == reorder.targetOffset
        let slotMark: SlotMark = slotIsRemembered ? memory.slot : .unknown
        let probes: Set<Int> = [0, reorder.primaryRank, offsets.count - 1]
        let inPlace = probes.allSatisfy { rowName(at: offsets[$0]) == memory.names[$0] }
        if inPlace, stands(slotMark), stands(memory.home) { return }

        var found: [Int] = []
        found.reserveCapacity(offsets.count)
        for (offset, name) in zip(offsets, memory.names) {
            guard let now = index(ofName: name, near: offset) else {
                abandonHeldRows()
                return
            }
            found.append(now)
        }
        let held = IndexSet(found)
        guard held.count == found.count, let first = held.first, let firstBefore = offsets.first else {
            abandonHeldRows()
            return
        }
        // The row picked up, and its place among the rows in hand: the same
        // unless the app has put them in another order among themselves.
        let primary = found[reorder.primaryRank]
        let rank = found.count(where: { $0 < primary })
        // How far the rows in hand have been carried, for a slot whose own
        // row is not to be found.
        let carried: Int = first - firstBefore
        let lastSlot = max(0, itemCount - held.count)
        func carriedSlot(_ slot: Int) -> Int { max(0, min(lastSlot, slot + carried)) }

        // At home the rows are where they were picked up, which is every
        // move but a live one that has stepped.
        let atHome = reorder.currentOffset == reorder.grabbedOffset
        let homeSlot: Int = slot(of: memory.home, removed: held) ?? carriedSlot(reorder.homeSlot)
        let grabbed: Int = atHome ? primary : homeSlot + rank
        var target = reorder.targetOffset
        if let shown = target {
            // A live move has no slot apart from the rows: it is where they are.
            target =
                effectiveReorderFeedback == .live
                ? reorderClosedUpIndex(first, removed: held)
                : slot(of: slotMark, removed: held) ?? carriedSlot(shown)
        }
        self.reorder = reorder.renumbered(
            held: held, primaryRank: rank, grabbedOffset: grabbed, currentOffset: primary, targetOffset: target)
    }

    /// Reads the names the next frame finds the rows in hand by. Render pass
    /// only, last, once everything else has settled where the rows are.
    ///
    /// The names are read once for the offsets they are of. A slot the user
    /// moves is marked again, and nothing else. After a step of a live move
    /// the names are the same rows', at the offsets the step sent them to:
    /// they are kept once a frame finds them there, which is when the move
    /// has reached the data. Until then, while a move of the list's own is
    /// awaited (`ownMovePending`), the last names stay, unread: the offsets
    /// are where the rows will be, and the names at them may be other rows'.
    func rememberHeldRows(ownMovePending: Bool) {
        guard let reorder else {
            heldRowsMemory = nil
            return
        }
        if let memory = heldRowsMemory, memory.reorder == reorder { return }
        var names: [RowName]?
        if let memory = heldRowsMemory, memory.names.count == reorder.held.count {
            let stillTheirs =
                memory.names(areOf: reorder)
                || zip(reorder.held, memory.names).allSatisfy { rowName(at: $0) == $1 }
            if stillTheirs { names = memory.names }
        }
        if names == nil {
            guard !ownMovePending else { return }
            var read: [RowName] = []
            read.reserveCapacity(reorder.held.count)
            for offset in reorder.held {
                // A row with no name cannot be found again: the move goes
                // unfollowed, as every move did.
                guard let name = rowName(at: offset) else {
                    heldRowsMemory = nil
                    return
                }
                read.append(name)
            }
            names = read
        }
        guard let names else { return }
        let atHome = reorder.currentOffset == reorder.grabbedOffset
        heldRowsMemory = HeldRowsMemory(
            reorder: reorder, names: names,
            slot: mark(ofSlot: reorder.targetOffset, removed: reorder.held),
            home: atHome ? .unknown : mark(ofSlot: reorder.homeSlot, removed: reorder.held))
    }

    /// Ends the move in hand and moves nothing, not even a live move's rows
    /// back: a row in hand has left the data
    /// (``followHeldRows()``), so the offsets the move holds
    /// are of other rows, and a cancel that read them would move those. The
    /// cursor stays on the row it is on.
    func abandonHeldRows() {
        guard reorder != nil else { return }
        if isKeyboardMove {
            endKeyboardMove()
            return
        }
        // A drag: let go first, so the cancel finds nothing to put back and
        // no rows to hold blank for a picture walking home, then end the
        // gesture as a cancel does (the button is still down).
        reorder = nil
        cancelMouseDragReorder()
    }
}
