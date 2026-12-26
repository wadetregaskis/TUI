//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCache+RenderInvalidationSink.swift
//
//  The seam a `@State` write reaches: the cache as a `RenderInvalidationSink`.
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

extension RenderCache: RenderInvalidationSink {
    /// Records a `@State`-driven invalidation and requests a re-render.
    ///
    /// The seam a `@State` write reaches. It only *enqueues* the work, on the
    /// cache's `link` behind its lock — the actual `entries`/`sizeEntries`
    /// mutation happens later, on the main actor, in
    /// `drainPendingInvalidations()` at frame start. That indirection is what
    /// makes a `@State` written from a background `Task` race-free: the cache is
    /// otherwise single-threaded, so it must never be mutated from the writer's
    /// thread. The re-render request goes to the `AppState` of the app the
    /// cache draws (already thread-safe), which the link holds. A box holds the
    /// link, not the cache, and reports to it directly — see `RenderCache.Link`.
    ///
    /// - Parameter identity: the subtree whose cached buffers are now stale, or
    ///   `nil` to drop the whole cache.
    package func invalidateRender(for identity: ViewIdentity?) {
        link.invalidateRender(for: identity)
    }
}
