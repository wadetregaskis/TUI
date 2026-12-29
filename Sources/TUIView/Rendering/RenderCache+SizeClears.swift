//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+SizeClears.swift
//
//  Which views the latest size clears were made for, for a holder of sizes
//  kept outside the cache to ask whether one was made inside a view of its own.
//
//  Beside `RenderCache.swift` and not in it, which is at the file-length
//  ceiling.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension RenderCache {
    /// The size clears a cache has made: how many, and what the latest were for.
    struct SizeClears {
        /// How many, ever.
        private(set) var count = 0

        /// The identities the latest were made for, oldest first: one for each
        /// step of ``count``, and no more than twice ``kept``.
        private var writers: [ViewIdentity] = []

        /// How many of the latest can always be asked about.
        private static let kept = 64

        /// Counts a clear for each of `newWriters`.
        mutating func note(by newWriters: some Collection<ViewIdentity>) {
            count &+= newWriters.count
            writers.append(contentsOf: newWriters)
            // Twice as many before any go, so that a clear moves the rest seldom.
            if writers.count > 2 * Self.kept { writers.removeFirst(writers.count - Self.kept) }
        }

        /// The clears made since there had been `generation` of them, or `nil`
        /// where there have been too many since to say.
        fileprivate func writers(since generation: Int) -> ArraySlice<ViewIdentity>? {
            let clears = count &- generation
            return clears >= 0 && clears <= writers.count ? writers.suffix(clears) : nil
        }
    }

    /// Whether a size clear since `generation` (``sizeClearGeneration`` as it
    /// was) was made for a view in one of `subtrees`: at its root or below.
    /// `true` where there have been too many since to say.
    ///
    /// For a holder of sizes kept outside this cache that can tell for itself
    /// whether a write ABOVE its views moved them, and not whether one inside
    /// them did.
    package func sizesWereCleared(in subtrees: [ViewIdentity], since generation: Int) -> Bool {
        guard let writers = sizeClears.writers(since: generation) else { return true }
        return writers.contains { writer in subtrees.contains { $0 == writer || $0.isAncestor(of: writer) } }
    }
}
