//  🖥️ TUI — A Terminal UI framework for Swift
//  DerivedEnvironments.swift
//
//  One pass's environments made from another by one write, so that siblings
//  making the same write from the same parent share one copy of its table
//  (`RevalidationState.derivedEnvironments`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The environments a pass derived from another by one framework write, by
/// the parent's storage and the write.
///
/// A write to an environment its parent still holds copies the parent's whole
/// table, `Any` by `Any`, to change one entry. The stack cores make such a
/// write for every child stack they lay out (``RenderContext``'s
/// `publishingContainerAxis`), and siblings make the same one from the same
/// parent: the 300 rows of `churn`'s column each copied the column's table to
/// say they are rows, in the measure and again in the draw — 3.9% of its
/// frame. Asked first, this hands the second sibling on the copy the first
/// made: the same values, in storage they share.
///
/// What the write is, the caller says by a key and a tag that must name its
/// result exactly: two writes under the same key and tag from the same parent
/// must make the same environment. So it is for writes whose value is a few
/// bits the caller can spell as the tag, not for an app's values.
///
/// The parent is kept with its derivation, so its storage — what the entry is
/// found by (``EnvironmentValues/storageWord``) — cannot be freed and its
/// address come back for another table while the entry stands. An entry
/// overwritten lets go of both. Kept only within a pass, between
/// ``beginPass()`` and ``endPass()``: an environment holds the render cache,
/// which holds this, so entries kept past a pass were a cycle with it — and
/// outside a pass nothing is kept at all, so a one-off render keeps nothing.
///
/// Direct-mapped, a fixed table of slots: a lookup is a hash of two words and
/// one comparison, and a page with many parents only overwrites, never grows.
package final class DerivedEnvironments {
    private struct Entry {
        var parentWord: UInt
        var key: ObjectIdentifier
        var tag: UInt
        var parent: EnvironmentValues
        var derived: EnvironmentValues
    }

    /// A power of two: the slot is the hash masked.
    private static let slotCount = 64

    private var slots = [Entry?](repeating: nil, count: DerivedEnvironments.slotCount)

    /// Whether a pass is open: outside one, nothing is kept.
    private var isOpen = false

    /// Whether some slot holds an entry: what ``endPass()`` has to empty.
    private var holds = false

    package struct Counts: Equatable {
        /// Derivations handed out again.
        package var hits = 0
        /// Derivations made, kept or not.
        package var made = 0
    }

    package private(set) var counts = Counts()

    package init() {}

    /// `parent` with `write` applied: the environment made by the same write
    /// (`key` and `tag`) from the same storage earlier in the pass, or a new
    /// one, kept for the pass.
    package func deriving(
        from parent: EnvironmentValues, key: ObjectIdentifier, tag: UInt,
        write: (inout EnvironmentValues) -> Void
    ) -> EnvironmentValues {
        guard isOpen else {
            var derived = parent
            write(&derived)
            return derived
        }
        let word = parent.storageWord
        let mixed = (word >> 4) ^ (word >> 11) ^ UInt(bitPattern: key) ^ (tag &* 0x9E37_79B9)
        let slot = Int(truncatingIfNeeded: mixed) & (Self.slotCount - 1)
        if let entry = slots[slot], entry.parentWord == word, entry.key == key, entry.tag == tag {
            counts.hits &+= 1
            return entry.derived
        }
        var derived = parent
        write(&derived)
        counts.made &+= 1
        holds = true
        slots[slot] = Entry(parentWord: word, key: key, tag: tag, parent: parent, derived: derived)
        return derived
    }

    /// Opens a pass: what an earlier one kept is let go.
    package func beginPass() {
        endPass()
        isOpen = true
    }

    /// Closes the pass and lets go of every environment it kept.
    package func endPass() {
        isOpen = false
        guard holds else { return }
        holds = false
        for slot in slots.indices { slots[slot] = nil }
    }
}
