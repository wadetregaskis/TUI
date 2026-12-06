//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+HeldSize.swift
//
//  A kept size looked up with its lapse, and re-checked when a parent's write
//  left it a suspect: the value memo's measure half's lookup.
//
//  Split out of `RenderCache.swift`, which is at the file-length ceiling.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

extension RenderCache {
    /// ``lookupSize(key:view:)`` with the instant the size lapses at, for a
    /// store that kept one: whoever serves such a size passes the lapse on
    /// (`VolatileReadTracker.recordServedHold(lapsingAt:)`), or a memo above it
    /// keeps it for good.
    package func lookupHeldSize<V: Equatable>(key: SizeKey, view: V) -> (size: ViewSize, lapsesAt: Date?)? {
        lookupHeldSize(key: key, view: view, rebuild: {}, recheckingUnder: nil, depth: 0)
    }

    /// ``lookupHeldSize(key:view:)`` for the value memo, which can re-check a
    /// suspect: see ``lookupEntryRechecking(identity:view:contextWidth:contextHeight:gradientFrame:surfaceBackground:effectScope:animationMustBeCurrent:rebuild:recheckingUnder:depth:)``.
    package func lookupHeldSize<V: Equatable, Row>(
        key: SizeKey, view: V, rebuild: () -> Row, recheckingUnder environment: EnvironmentValues?, depth: Int,
        comparesBytes: Bool = false
    ) -> (size: ViewSize, lapsesAt: Date?)? {
        // One lookup of the table, the suspect check behind it: a second one
        // on this path, which `fanout` takes 4,000 times a frame, cost it 5%.
        let found = sizeEntries[key]
        if let found, unsafe found.isSuspect {
            // As a buffer's (``lookupEntry``), but for the ink: a size is the
            // same under any (``_InkEnvironmentKey``).
            let verdict = environment.flatMap { environment in
                unsafe found.revalidation.map { recheckSize($0, rebuild: rebuild, of: V.self, at: found.identity, environment: environment, depth: depth) }
            } ?? .off
            revalidation.noteVerdict(verdict, at: found.identity.structuralHash)
            revalidation.noteVerifiedRoot(verdict, at: found.identity)
            if verdict == .unchanged || verdict == .unchangedButInk {
                unsafe found.isSuspect = false
                revalidation.counts.rechecked &+= 1
            } else {
                sizeEntries[key] = nil
                revalidation.counts.suspectsDropped &+= 1
                stats.misses &+= 1
                return nil
            }
        }
        guard let entry = found, let old = entry.viewSnapshot as? V,
            (comparesBytes && sameBytes(old, view)) || old == view, holds(lapsingAt: entry.lapsesAt)
        else {
            stats.misses &+= 1
            return nil
        }
        stats.hits &+= 1
        leases.use(entry.lease)
        return (entry.size, entry.lapsesAt)
    }
}
