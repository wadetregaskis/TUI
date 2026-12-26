//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+Drain.swift
//
//  What a write drops from the render cache: the queue's drain at a pass's
//  start, and the clears it and the synchronous invalidations make.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension RenderCache {
    /// Applies the invalidations enqueued by ``invalidateRender(for:)`` since the
    /// last frame. Runs on the main actor (from ``beginRenderPass()``), where
    /// mutating `entries`/`sizeEntries` is safe.
    func drainPendingInvalidations() {
        let pending = link.drain()
        if pending.clearAll {
            clearAll()
        } else if pending.identities.count == 1, let writer = pending.keptOnly.first {
            clearAffected(by: writer, includingDescendants: false)
        } else if pending.identities.count == 1, let writer = pending.softOnly.first {
            clearAffected(softlyBy: writer)
        } else if !pending.softOnly.isEmpty || !pending.keptOnly.isEmpty {
            clearAffected(byEachOf: pending.identities, softly: pending.softOnly, keptOnly: pending.keptOnly)
        } else if pending.identities.count == 1, let writer = pending.identities.first {
            clearAffected(by: writer)
        } else if !pending.identities.isEmpty {
            clearAffected(byEachOf: pending.identities)
        }
    }

    /// Clears cached entries affected by a state change at the given identity.
    ///
    /// Instead of clearing the entire cache, this removes only entries whose
    /// identity is an ancestor of, a descendant of, or equal to the changed
    /// identity. Sibling subtrees retain their cached buffers.
    ///
    /// - Parameter identity: The identity of the view whose state changed.
    ///
    /// - Parameters:
    ///   - identity: The identity whose ancestors, descendants and self are
    ///     affected.
    ///   - keepingSizes: `true` when the change cannot have moved a cell — a
    ///     paint, a tint — so the memoized SIZES stay and only the buffers go.
    ///     A ramp that rotates every frame re-inks four hundred rows, which is
    ///     the render walk's business; it used to cost the four measure walks
    ///     as well, re-measuring rows a colour cannot resize. `false` for
    ///     anything that can affect layout, which is every other environment
    ///     value and every `@State` write.
    ///   - includingDescendants: `false` when nothing below `identity` can draw
    ///     differently for the change: then only `identity` and the buffers
    ///     that CONTAIN it go. A focus move onto a scroll view, whose content
    ///     learns nothing of its focus, used to drop every row the content had
    ///     measured and drawn, and the next frame rebuilt them all.
    ///   - includingAncestors: `false` when no buffer that contains `identity`
    ///     can hold what the change moves: then only `identity` and what is
    ///     below it go. A `TimelineView`'s entry moving, whose ancestors drew
    ///     it with a wake asked for, which no memo stores: dropping them
    ///     dropped a view that shares an ancestor's identity too, such as the
    ///     base of the `.background` the timeline is drawn in, at every entry.
    @usableFromInline package func clearAffected(
        by identity: ViewIdentity, keepingSizes: Bool = false, includingDescendants: Bool = true,
        includingAncestors: Bool = true
    ) {
        let hosted = includingDescendants ? expandedHostedMembers(under: [identity]) : []
        if !hosted.isEmpty, !keepingSizes, includingAncestors {
            clearAffected(byEachOf: [identity])
            return
        }
        clearEntries(
            by: identity, extraTargets: hosted, keepingSizes: keepingSizes,
            includingDescendants: includingDescendants, includingAncestors: includingAncestors)
    }

    /// ``clearAffected(by:keepingSizes:includingDescendants:)`` with optional
    /// external hosted members cleared in the same table walk.
    private func clearEntries(
        by identity: ViewIdentity, extraTargets: Set<ViewIdentity>, keepingSizes: Bool,
        includingDescendants: Bool, includingAncestors: Bool
    ) {
        if !keepingSizes { sizeClearGeneration &+= 1 }
        invalidationGeneration &+= 1
        stats.subtreeClears &+= 1
        // A body kept across frames goes with its view and what is below it,
        // never with what is above: nothing below a view changes its body.
        plainMemo.frameBodies.drop(at: identity, includingDescendants: includingDescendants)
        for member in extraTargets { plainMemo.frameBodies.drop(at: member, includingDescendants: true) }
        // The hashes of `identity` and every ancestor of it, so "is the cached
        // identity `identity` or above it" is a set lookup per entry (confirmed
        // structurally on a hit) rather than a climb of `identity`'s chain per
        // entry. "Is it below" still climbs the cached chain to `identity`'s
        // depth, which is one hop per level of difference and a hash compare.
        var chain = Set<Int>()
        var cursor: ViewIdentity? = includingAncestors ? identity : nil
        while let node = cursor {
            chain.insert(node.structuralHash)
            cursor = node.parent
        }
        var extraAtOrAbove: [Int: [ViewIdentity]] = [:]
        let anyExtraRaw = extraTargets.contains(where: \.isRawRooted)
        for target in extraTargets where !anyExtraRaw {
            var extraCursor: ViewIdentity? = target
            while let node = extraCursor, extraAtOrAbove[node.structuralHash]?.contains(node) != true {
                extraAtOrAbove[node.structuralHash, default: []].append(node)
                extraCursor = node.parent
            }
        }
        var belowExtra = RetainedSubtreeIndex(roots: Array(extraTargets))
        func affects(_ cached: ViewIdentity) -> Bool {
            // Raw-rooted identities (tests, the empty default root) have no
            // chain to index: ancestry is a path prefix, and only the walk
            // sees it.
            let matchesIdentity: Bool
            if identity.isRawRooted || cached.isRawRooted {
                matchesIdentity = cached == identity
                    || (includingAncestors && cached.isAncestor(of: identity))
                    || (includingDescendants && identity.isAncestor(of: cached))
            } else if cached.depth <= identity.depth {
                matchesIdentity = includingAncestors
                    ? chain.contains(cached.structuralHash) && (cached == identity || cached.isAncestor(of: identity))
                    : cached == identity
            } else {
                matchesIdentity = includingDescendants && identity.isAncestor(of: cached)
            }
            if matchesIdentity { return true }
            guard !extraTargets.isEmpty else { return false }
            if anyExtraRaw || cached.isRawRooted {
                return extraTargets.contains {
                    cached == $0 || cached.isAncestor(of: $0) || $0.isAncestor(of: cached)
                }
            }
            return extraAtOrAbove[cached.structuralHash]?.contains(cached) == true || belowExtra.retains(cached)
        }
        // `affects` reads `depth`, `isRawRooted`, `structuralHash`, `==` and
        // `isAncestor(of:)` — all structural, none of it available from a hash.
        stats.clearVisits &+= entries.count + (keepingSizes ? 0 : sizeEntries.count)
        var staleKeys: [Int] = []
        for (key, entry) in entries where affects(entry.identity) { staleKeys.append(key) }
        for key in staleKeys { entries.removeValue(forKey: key) }
        if !keepingSizes {
            var staleSizeKeys: [SizeKey] = []
            for (key, entry) in sizeEntries where affects(entry.identity) { staleSizeKeys.append(key) }
            for key in staleSizeKeys { sizeEntries.removeValue(forKey: key) }
        }
        logDebug("CLEAR AFFECTED by \(identity.path): \(staleKeys.count) of \(entries.count + staleKeys.count) entries")
    }

    /// What ``clearAffected(byEachOf:softly:)`` does for one soft writer, the
    /// usual drain — one `@State` written, or one body's read — as cheaply as
    /// ``clearAffected(by:keepingSizes:includingDescendants:)`` does it for a
    /// hard one: `writer` and its ancestors go, and below it, an entry that
    /// recorded what it was drawn from and under is kept, a suspect, and one
    /// that did not goes.
    func clearAffected(softlyBy writer: ViewIdentity) {
        if !expandedHostedMembers(under: [writer]).isEmpty {
            clearAffected(byEachOf: [writer], softly: [writer])
            return
        }
        // It marks afresh: what a re-check verified before says nothing of it.
        revalidation.forgetVerifiedRoots()
        sizeClearGeneration &+= 1
        invalidationGeneration &+= 1
        stats.subtreeClears &+= 1
        plainMemo.frameBodies.drop(at: writer, includingDescendants: true)
        var chain = Set<Int>()
        var cursor: ViewIdentity? = writer
        while let node = cursor {
            chain.insert(node.structuralHash)
            cursor = node.parent
        }
        func verdict(_ cached: ViewIdentity, stamped: Bool) -> DrainVerdict {
            let atOrAbove: Bool
            let below: Bool
            if writer.isRawRooted || cached.isRawRooted {
                atOrAbove = cached == writer || cached.isAncestor(of: writer)
                below = !atOrAbove && writer.isAncestor(of: cached)
            } else if cached.depth <= writer.depth {
                atOrAbove = chain.contains(cached.structuralHash) && (cached == writer || cached.isAncestor(of: writer))
                below = false
            } else {
                atOrAbove = false
                below = writer.isAncestor(of: cached)
            }
            if atOrAbove { return .drop }
            guard below else { return .keep }
            return stamped ? .suspect : .dropUnrecorded
        }
        stats.clearVisits &+= entries.count + sizeEntries.count
        var staleKeys: [Int] = []
        for (key, entry) in entries {
            switch unsafe verdict(entry.identity, stamped: entry.revalidation != nil) {
            case .keep: continue
            case .drop: staleKeys.append(key)
            case .dropUnrecorded:
                staleKeys.append(key)
                revalidation.counts.unstampedDropped &+= 1
            case .suspect:
                if unsafe !entry.isSuspect { revalidation.counts.suspectsMarked &+= 1 }
                unsafe entry.isSuspect = true
                pruneWitness.changes += 1
            }
        }
        for key in staleKeys { entries.removeValue(forKey: key) }
        var staleSizeKeys: [SizeKey] = []
        for (key, entry) in sizeEntries {
            switch unsafe verdict(entry.identity, stamped: entry.revalidation != nil) {
            case .keep: continue
            case .drop, .dropUnrecorded: staleSizeKeys.append(key)
            case .suspect:
                unsafe entry.isSuspect = true
                pruneWitness.changes += 1
            }
        }
        for key in staleSizeKeys { sizeEntries.removeValue(forKey: key) }
        logDebug("CLEAR SOFTLY by \(writer.path): \(staleKeys.count) of \(entries.count + staleKeys.count) entries")
    }

    /// What ``clearAffected(by:keepingSizes:includingDescendants:)`` would
    /// drop for each of `writers` in turn, sizes and descendants included, in
    /// ONE walk of each table.
    ///
    /// Called once per writer, as the drain was, each clear walked both
    /// tables: a frame after W writes cost W × the tables, and a frame in
    /// which many rows' readers fired paid it in full. Here each entry is
    /// asked once whether it is a writer or above one — every writer's chain,
    /// indexed by hash and confirmed structurally — or below one, which is the
    /// question the prune asks of retained roots, so it is asked the same way
    /// (``RetainedSubtreeIndex``: one climb of the entry's chain, sharing the
    /// verdicts of the ancestors already climbed, which it keys by hash — the
    /// 64-bit bargain the tables' own keys take). An entry is dropped exactly
    /// when some writer's clear would have dropped it, and the order of the
    /// writers never mattered: each clear only removes.
    ///
    /// The counters move as the pairwise clears moved them — the generation
    /// and ``Stats/subtreeClears`` once per writer — so a holder comparing
    /// ``sizeClearGeneration`` reads what it always read. Raw-rooted
    /// identities have no chain to index, so while one is among the writers
    /// every entry takes the pairwise test against each writer, which is what
    /// the pairwise clears asked of it.
    ///
    /// A writer in `keptOnly` (``Link``'s kept-only report) takes itself and
    /// what is above it, as every writer does, and nothing below.
    func clearAffected(
        byEachOf writers: Set<ViewIdentity>, softly soft: Set<ViewIdentity> = [], keptOnly: Set<ViewIdentity> = []
    ) {
        sizeClearGeneration &+= writers.count
        invalidationGeneration &+= writers.count
        stats.subtreeClears &+= writers.count
        let targets = multiWriterTargets(writers: writers, softly: soft, keptOnly: keptOnly)
        for writer in writers { plainMemo.frameBodies.drop(at: writer, includingDescendants: !keptOnly.contains(writer)) }
        for member in targets.hardHosted { plainMemo.frameBodies.drop(at: member, includingDescendants: true) }
        for member in targets.softHosted { plainMemo.frameBodies.drop(at: member, includingDescendants: true) }
        let atOrAbove = Self.ancestryIndex(of: targets.dropRoots, disabled: targets.anyRawWriter)
        revalidation.forgetVerifiedRoots()
        var belowHard = RetainedSubtreeIndex(roots: Array(targets.hard))
        var belowSoft = RetainedSubtreeIndex(roots: Array(targets.softRoots))
        func verdict(_ cached: ViewIdentity, stamped: Bool) -> DrainVerdict {
            if targets.anyRawWriter || cached.isRawRooted {
                if targets.dropRoots.contains(where: { cached == $0 || cached.isAncestor(of: $0) }) { return .drop }
                if targets.hard.contains(where: { $0.isAncestor(of: cached) }) { return .drop }
                let isSoft =
                    targets.softHosted.contains(cached)
                    || targets.softRoots.contains(where: { $0.isAncestor(of: cached) })
                guard isSoft else { return .keep }
                return stamped ? .suspect : .dropUnrecorded
            }
            if atOrAbove[cached.structuralHash]?.contains(cached) == true || belowHard.retains(cached) { return .drop }
            guard !soft.isEmpty || !targets.softHosted.isEmpty,
                targets.softHosted.contains(cached) || belowSoft.retains(cached)
            else { return .keep }
            return stamped ? .suspect : .dropUnrecorded
        }
        stats.clearVisits &+= entries.count + sizeEntries.count
        var staleKeys: [Int] = []
        for (key, entry) in entries {
            switch unsafe verdict(entry.identity, stamped: entry.revalidation != nil) {
            case .keep: continue
            case .drop:
                staleKeys.append(key)
            case .dropUnrecorded:
                staleKeys.append(key)
                revalidation.counts.unstampedDropped &+= 1
            case .suspect:
                if unsafe !entry.isSuspect { revalidation.counts.suspectsMarked &+= 1 }
                unsafe entry.isSuspect = true
                pruneWitness.changes += 1
            }
        }
        for key in staleKeys { entries.removeValue(forKey: key) }
        var staleSizeKeys: [SizeKey] = []
        for (key, entry) in sizeEntries {
            switch unsafe verdict(entry.identity, stamped: entry.revalidation != nil) {
            case .keep: continue
            case .drop, .dropUnrecorded: staleSizeKeys.append(key)
            case .suspect:
                unsafe entry.isSuspect = true
                pruneWitness.changes += 1
            }
        }
        for key in staleSizeKeys { sizeEntries.removeValue(forKey: key) }
        logDebug("CLEAR AFFECTED by \(writers.count) writers: \(staleKeys.count) of \(entries.count + staleKeys.count) entries")
    }

    private func multiWriterTargets(
        writers: Set<ViewIdentity>, softly soft: Set<ViewIdentity>, keptOnly: Set<ViewIdentity>
    ) -> (
        dropRoots: Set<ViewIdentity>, hard: Set<ViewIdentity>, softRoots: Set<ViewIdentity>,
        hardHosted: Set<ViewIdentity>, softHosted: Set<ViewIdentity>, anyRawWriter: Bool
    ) {
        let hardWriters = soft.isEmpty && keptOnly.isEmpty ? writers : writers.subtracting(soft).subtracting(keptOnly)
        let hardHosted = expandedHostedMembers(under: hardWriters)
        let softHosted =
            soft.isEmpty
            ? Set<ViewIdentity>()
            : expandedHostedMembers(under: soft).subtracting(hardWriters).subtracting(hardHosted)
        let dropRoots = hardHosted.isEmpty ? writers : writers.union(hardHosted)
        let hard = hardHosted.isEmpty ? hardWriters : hardWriters.union(hardHosted)
        let softRoots = softHosted.isEmpty ? soft : soft.union(softHosted)
        let anyRawWriter = dropRoots.contains(where: \.isRawRooted) || softHosted.contains(where: \.isRawRooted)
        return (dropRoots, hard, softRoots, hardHosted, softHosted, anyRawWriter)
    }

    private static func ancestryIndex(
        of roots: Set<ViewIdentity>, disabled: Bool
    ) -> [Int: [ViewIdentity]] {
        guard !disabled else { return [:] }
        var atOrAbove: [Int: [ViewIdentity]] = [:]
        for root in roots {
            var cursor: ViewIdentity? = root
            while let node = cursor, atOrAbove[node.structuralHash]?.contains(node) != true {
                atOrAbove[node.structuralHash, default: []].append(node)
                cursor = node.parent
            }
        }
        return atOrAbove
    }
}

/// What a drain does with one entry.
private enum DrainVerdict {
    /// Nothing written reaches it.
    case keep
    /// A write at it, above it or hard above it: it goes.
    case drop
    /// Only parents' writes above it, and it recorded nothing to re-check it
    /// by: it goes, as everything below a writer did before.
    case dropUnrecorded
    /// Only parents' writes above it, and it recorded what to re-check it by.
    case suspect
}
