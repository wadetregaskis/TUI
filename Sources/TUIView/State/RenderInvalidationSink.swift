//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderInvalidationSink.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Render Invalidation Sink

/// Receives render-invalidation requests raised by state mutations.
///
/// A `@State` write reaches ``StateBox``'s `value` setter, which must (a) drop
/// the cached buffers for the affected subtree and (b) request a re-render. A
/// `@State`'s write reaches it on the main actor only — one made off it, from
/// a background `Task`, stores the value at once and posts its report to the
/// main actor (`StateBacking.value`) — but other reports reach the sink from
/// any thread:
/// an `@Observable` write's observation fires on the writer's. ``RenderCache``
/// is single-threaded, so nothing touches it directly: this sink's conformer
/// records the invalidation behind a lock and applies it on the main-actor
/// frame boundary.
///
/// ``RenderCache`` conforms (it is the per-context object that owns the cached
/// buffers, so routing through it keeps each context's invalidations isolated),
/// and so does its link, which a box actually holds, and which asks the app the
/// cache draws for the frame. Keeping the seam a protocol lets ``StateBox`` stay
/// free of the concrete cache type.
package protocol RenderInvalidationSink: AnyObject {
    /// Records that the subtree rooted at `identity` (or the whole cache, when
    /// `identity` is `nil`) needs its cached buffers dropped, and requests a
    /// re-render. Thread-safe; the cache mutation itself is deferred to the
    /// next main-actor frame boundary.
    func invalidateRender(for identity: ViewIdentity?)

    // The render-cache design (Option C), §2.1.
    /// ``invalidateRender(for:)`` for a parent's write — a composite
    /// `@State`'s — whose body is certain to run again, so the values of the
    /// views below it are rebuilt before any is served. A
    /// sink that makes no such distinction drops what a write drops.
    func invalidateRenderSoftly(for identity: ViewIdentity)

    /// A write is about to be made, which ``invalidateRender(for:)`` will
    /// report once it has been: a change waiting under another transaction
    /// gets its update now, while the state still says what it said before
    /// (`AppState.changeWillBeMade(observed:)`). A sink no app draws for need
    /// do nothing.
    func willInvalidateRender()
}

extension RenderInvalidationSink {
    /// Drops what a write drops: a sink that tells no soft write from a hard one.
    package func invalidateRenderSoftly(for identity: ViewIdentity) {
        invalidateRender(for: identity)
    }

    /// Does nothing: a sink with no app to draw an update.
    package func willInvalidateRender() {}
}
