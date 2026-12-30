//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+PruneWitness.swift
//
//  What the last prune of a render cache decided from, so that a pass that
//  changed none of it skips the walk over every entry the cache keeps.
//
//  The prune asks of every entry whether it is suspect, or neither marked
//  active by the pass nor below a subtree the pass retained. A page served
//  whole from a memo high up marks almost nothing, so every entry kept under
//  that memo is asked, frame after frame, and found live each time: the walk
//  was proportional to what the cache keeps, not to what the frame did. On
//  `app-shapes/settings-form` at rest, a form whose sixty rows each keep a
//  picture and a few sizes, that was 373 retained checks a frame that changed
//  nothing (PERFCASE-F7).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The inputs of a render cache's last prune, and how much has changed since
/// — or of a state storage's, whose values are pruned by the same two tables
/// (`StateStorage.endRenderPass()`).
///
/// An entry's verdict is a function of whether it is suspect, of the set of
/// identities the pass marked active and of the roots it retained, and
/// nothing else: an identity's ancestry never changes. Every entry the last
/// prune kept was live then. So when no entry has been stored or marked
/// suspect since, and the pass marked and retained what the last pruned pass
/// did, every entry is live again and there is nothing to drop. Removing an
/// entry (a clear) changes no other entry's verdict, so it does not count.
///
/// The witness may hold more identities than the pruned pass marked — any
/// marked between that prune and the next pass's start — which is safe: a
/// pass that marks a superset of what was pruned under keeps every entry the
/// prune kept.
struct PruneWitness {
    /// Entries stored, and entries marked suspect, since the last prune.
    var changes = 0
    /// The active identities and retained roots of the last pruned pass:
    /// swapped in at the next pass's start (``adopt(active:roots:)``), so
    /// neither the pass's tables nor these are copied.
    private var active: Set<ViewIdentity> = []
    private var roots: [ViewIdentity] = []
    /// Whether ``active`` and ``roots`` are the last prune's: false until a
    /// prune has run, and from a pass that did not prune to the next prune.
    private var isCurrent = false
    /// Whether a prune ran since the last pass began.
    private var prunedThisPass = false
    /// Whether the pass's marks were let go of after its prune
    /// (``letGo(of:entryCount:)``): then they witness nothing.
    private var letGoThisPass = false
    /// Whether the last prune walked the entries.
    private var walked = false
    /// The retained checks of the last prune that walked the entries: what
    /// its retained index is sized for, which a prune that skipped the walk
    /// does not reset to nothing.
    private(set) var expectedChecks = 0
    /// How many prunes ran, and how many of those walked the entries: how
    /// often the skip held, for a harness that reports it (`Stress --bench`'s
    /// prune lines). Kept across ``reset()``, which forgets only what the
    /// next prune decides from.
    private(set) var counts = PruneCounts()

    /// Whether a prune now would keep every entry: nothing stored or marked
    /// suspect since the last, and the same identities marked and retained.
    ///
    /// Asked only where the walk it spares costs more than the comparison:
    /// the walk asks the active set about every entry, the comparison about
    /// every active identity.
    func isUnchanged(active: Set<ViewIdentity>, roots: [ViewIdentity], entryCount: Int) -> Bool {
        // A second prune in one pass decides from more than the witness saw.
        guard isCurrent, !prunedThisPass, changes == 0, active.count < entryCount else { return false }
        return roots == self.roots && active == self.active
    }

    /// A prune ran, and walked the entries or not: what the pass marked and
    /// retained is what it decided from.
    mutating func notePrune(walked: Bool) {
        counts.prunes &+= 1
        if walked { counts.walks &+= 1 }
        changes = 0
        prunedThisPass = true
        self.walked = walked
    }

    /// The retained checks the prune made: kept as the next one's estimate
    /// only when it walked, since one that did not made none.
    mutating func noteChecks(_ checks: Int) {
        if walked { expectedChecks = checks }
    }

    /// A pass begins: the last pass's tables, if it pruned, become the
    /// witness, and the witness's storage becomes the new pass's (emptied by
    /// the caller, keeping its capacity).
    mutating func adopt(active: inout Set<ViewIdentity>, roots: inout [ViewIdentity]) {
        isCurrent = prunedThisPass && !letGoThisPass
        prunedThisPass = false
        letGoThisPass = false
        guard isCurrent else { return }
        swap(&self.active, &active)
        swap(&self.roots, &roots)
    }

    // TAB-IDLE-FRAME, 2026-12-13: Tab down a lazy stack of 100,000 rows
    // marks some 300,000 identities in the state storage in the frame of the
    // key (every row the focus walk draws to look at), and one of the next
    // two frames, with no input, spent ~20 ms of its ~22 ms letting them go.
    /// After the pass's last prune: empties `active` now, in the frame that
    /// marked it, when it is at least as large as the `entryCount` entries
    /// the prune kept, and forgets it as a witness.
    ///
    /// Such a set can spare the next prune nothing. A skip wants the next
    /// pass to mark the same set, so as many identities, and to keep more
    /// entries than it marks (``isUnchanged(active:roots:entryCount:)``); but
    /// a pass that stores nothing keeps no more entries than this prune left.
    /// So the set is no witness, and emptying it now only moves work: kept,
    /// it was swapped in as the witness and emptied two passes on, in a frame
    /// that may have nothing else to do.
    ///
    /// Not for a caller that may prune again in the pass: that prune would
    /// find nothing marked. The run loop calls it once its frame's prunes
    /// are done.
    mutating func letGo(of active: inout Set<ViewIdentity>, entryCount: Int) {
        guard prunedThisPass, !active.isEmpty, active.count >= entryCount else { return }
        active.removeAll(keepingCapacity: true)
        letGoThisPass = true
    }

    /// Compacts the witness's own `active` set beside the caller's, preserving
    /// its elements so a shrink of the pass set is not undone on the next
    /// ``adopt(active:roots:)`` swap.
    mutating func trimActive(using trimmer: ScratchTrimmer) {
        trimmer.shrinkPreserving(&active)
    }

    /// Forgets the last prune, as after the cache is reset.
    mutating func reset() {
        let counts = counts
        self = Self()
        self.counts = counts
    }
}

/// How many prunes a render cache or a state storage ran, and how many of
/// them walked every entry rather than skipping (``PruneWitness``).
package struct PruneCounts: Equatable, Sendable {
    /// Prunes run.
    package var prunes = 0
    /// Of ``prunes``, those that walked the entries.
    package var walks = 0

    /// The prunes run since `earlier`, as "walked W of P".
    package func delta(since earlier: Self) -> String {
        "walked \(walks &- earlier.walks) of \(prunes &- earlier.prunes)"
    }
}

extension RenderCache {
    /// How many prunes ran and how many walked the entries (``PruneCounts``).
    package var pruneCounts: PruneCounts { pruneWitness.counts }
}

// MARK: - The prune's walk

extension RenderCache {
    /// Counts a stored picture or size: for the frame's statistics, and as a
    /// change the next prune must walk for (``PruneWitness``).
    @inline(__always)
    func noteStore() {
        stats.stores &+= 1
        pruneWitness.changes += 1
    }

    /// Whether this pass's prune walks the entries: false when the pass changed
    /// nothing a verdict reads (``PruneWitness``), so none would go. Noted as
    /// the pass's prune, so asked once, before ``staleEntryKeys(isLive:)``.
    func pruneWalks(active: Set<ViewIdentity>, roots: [ViewIdentity]) -> Bool {
        let unchanged = pruneWitness.isUnchanged(
            active: active, roots: roots, entryCount: entries.count + sizeEntries.count)
        pruneWitness.notePrune(walked: !unchanged)
        return !unchanged
    }

    /// The keys of the pictures and sizes the prune drops: each suspect not
    /// below an entry a re-check found unchanged (``VerifiedSubtrees``), and
    /// each whose identity `isLive` says is neither marked nor retained. Asked
    /// only of a prune that walks (``pruneWalks(active:roots:)``). A suspect kept is
    /// unmarked: an ordinary entry from here, which later drains treat as any
    /// other.
    ///
    /// Collected, then removed by the caller — the spelling
    /// `AnimationStore.endRenderPass()` uses and for its reason: removing
    /// inside `for … in sizeEntries` COW-copies the whole table on the first
    /// removal, and this table is hundreds of entries on a live page and
    /// thousands on `fanout`.
    func staleEntryKeys(isLive: (ViewIdentity) -> Bool) -> (render: [Int], sizes: [SizeKey]) {
        let verifiedRoots = revalidation.verifiedRootList
        var verified =
            verifiedRoots.isEmpty ? nil : VerifiedSubtrees(roots: verifiedRoots, hostedMembers: hostedMembers)
        // Whether a suspect stays: below a verified root, and live as any entry.
        func keeps(_ identity: ViewIdentity) -> Bool {
            guard verified?.keeps(identity) == true, isLive(identity) else { return false }
            revalidation.counts.suspectsKept &+= 1
            return true
        }
        var staleKeys: [Int] = []
        for (key, entry) in entries {
            if unsafe entry.isSuspect {
                if keeps(entry.identity) { unsafe entry.isSuspect = false } else { staleKeys.append(key) }
            } else if !isLive(entry.identity) {
                staleKeys.append(key)
            }
        }
        var staleSizeKeys: [SizeKey] = []
        for (key, entry) in sizeEntries {
            if unsafe entry.isSuspect {
                if keeps(entry.identity) { unsafe entry.isSuspect = false } else { staleSizeKeys.append(key) }
            } else if !isLive(entry.identity) {
                staleSizeKeys.append(key)
            }
        }
        return (staleKeys, staleSizeKeys)
    }
}
