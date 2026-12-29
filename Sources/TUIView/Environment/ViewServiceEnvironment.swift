//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewServiceEnvironment.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - State Storage

/// EnvironmentKey for the persistent `@State` value storage.
private struct StateStorageKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static var defaultValue: StateStorage? { nil }
}

// MARK: - Render Cache

/// EnvironmentKey for memoised subtree rendering results.
private struct RenderCacheKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static var defaultValue: RenderCache? { nil }
}

// MARK: - Key Channels

/// EnvironmentKey for the identity of the key channels in force.
private struct KeyChannelTokenKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static let defaultValue: ObjectIdentifier? = nil
}

/// EnvironmentKey for the identity of the lifecycle manager in force.
private struct LifecycleChannelTokenKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static let defaultValue: ObjectIdentifier? = nil
}

// MARK: - Active Focus Section

// MARK: - Backdrop

/// EnvironmentKey for whether this render draws a backdrop.
private struct DrawsBackdropKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static let defaultValue = false
}

// MARK: - EnvironmentValues Extensions

extension EnvironmentValues {

    /// Which key channels registrations here go into: the `ObjectIdentifier`
    /// of the key event dispatcher in force, or `nil` without one.
    ///
    /// Here rather than beside the dispatcher because the value memos in this
    /// module compare it and cannot see the dispatcher's type. Written only by
    /// TUIFoundation's `keyEventDispatcher` setter, so the two cannot
    /// disagree. One token stands for the shortcut registry and the status bar
    /// as well: `withThrowawayKeyChannels()` swaps all three together.
    package var keyChannelToken: ObjectIdentifier? {
        get { self[KeyChannelTokenKey.self] }
        set { self[KeyChannelTokenKey.self] = newValue }
    }

    /// Which lifecycle manager presence registrations here go into: the
    /// `ObjectIdentifier` of the `LifecycleManager` in force, or `nil` without
    /// one. Written only by TUIFoundation's `lifecycle` setter so the two
    /// cannot disagree. Kept separate from ``keyChannelToken`` because
    /// `.dimmed()`, modal backdrops and `Canvas` symbols swap key channels
    /// while sharing the live lifecycle manager.
    package var lifecycleChannelToken: ObjectIdentifier? {
        get { self[LifecycleChannelTokenKey.self] }
        set { self[LifecycleChannelTokenKey.self] = newValue }
    }

    /// EnvironmentKey for the focus section that child views should register in.
    private struct ActiveFocusSectionKey: EnvironmentKey {
        static let defaultValue: String? = nil
    }

    // Module split step A3.
    /// The ID of the focus section that child views should register in.
    ///
    /// Declared in this module, not beside the focus manager, so the value
    /// memos can compare the section a subtree's recorded registrations were
    /// made in with the one in force where it is served.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// in TUI reads it.
    @usableFromInline
    package var activeFocusSectionID: String? {
        get { self[ActiveFocusSectionKey.self] }
        set { self[ActiveFocusSectionKey.self] = newValue }
    }

    /// Whether this subtree is drawn as a BACKDROP: the page beneath a modal,
    /// a navigation stack's covered root — every control drawn unfocused and
    /// registering with a focus manager that focuses nothing. Set by the TUI
    /// module's `isolatedForBackground()`, with that manager.
    ///
    /// Declared in this module, beside ``activeFocusSectionID`` and for the
    /// same reason: the value memos compare it. A buffer drawn as a backdrop is
    /// a picture of the controls with none of them focused, so it must not be
    /// served to the live page, and a live one must not be served to a
    /// backdrop — see `RenderCache.EffectScope`.
    package var drawsBackdrop: Bool {
        get { self[DrawsBackdropKey.self] }
        set { self[DrawsBackdropKey.self] = newValue }
    }

    /// The persistent `@State` value storage indexed by `ViewIdentity`.
    package var stateStorage: StateStorage? {
        get { self[StateStorageKey.self] }
        set { self[StateStorageKey.self] = newValue }
    }

    /// Cache for memoised subtree rendering results.
    package var renderCache: RenderCache? {
        get { self[RenderCacheKey.self] }
        set { self[RenderCacheKey.self] = newValue }
    }

    /// Installs `tracker` as this pass's volatile-read tracker, and mirrors it
    /// onto ``renderCache`` for the measure memo's gate.
    ///
    /// The only way to install one. Assigning ``volatileReadTracker`` directly
    /// leaves the mirror behind, and the mirror is what
    /// `measureChild` gates on — so the memo either goes quiet (mirror nil) or,
    /// worse, gates on counters this subtree does not write to (mirror stale).
    /// `measureChild` asserts the two agree, which turns the second case into a
    /// test failure rather than a stale size.
    ///
    /// Set ``renderCache`` before calling this: a tracker installed before the
    /// cache mirrors onto nothing. The render loop takes the mirror down again
    /// as the walk ends (``RenderCache/endVolatileReadTracking()``).
    ///
    /// - Parameter tracker: The pass's tracker — a fresh one per frame in the
    ///   render loop, which derives its pulse-clock demand from the counts.
    package mutating func installVolatileReadTracker(_ tracker: VolatileReadTracker) {
        volatileReadTracker = tracker
        renderCache?.volatileReadTracker = tracker
    }
}

extension RenderCache {
    /// Forgets the mirror ``EnvironmentValues/installVolatileReadTracker(_:)``
    /// set, as the walk that installed it ends: until the next one, nothing
    /// is measured through the measure memo, served or stored.
    ///
    /// For what runs between walks with a context a walk captured — the wheel
    /// over a `List`, whose bound renders the rows past the last one the walk
    /// drew for their heights; a key that reveals a row; a type-select probe.
    /// That context names the tracker of the walk that last drew the control,
    /// and a walk since that kept the control from a memo, never drawing it,
    /// installed another: the measure memo, reading the mirror, would gate on
    /// counters nothing beneath it records to, and keep as safe a size that
    /// read the clock. Without a walk there is no pass for a memo entry to
    /// belong to, so nothing between walks is memoised at all.
    package func endVolatileReadTracking() {
        volatileReadTracker = nil
    }
}

extension RenderContext {
    /// Renders `body` with `tracker` as the volatile-read tracker, installed
    /// with its mirror, and puts the pass's own mirror back afterwards.
    ///
    /// For a render that must count its volatile reads apart from the pass's,
    /// in the middle of the pass. The mirror is on the render cache, which the
    /// whole pass shares, so installing a tracker for one subtree with
    /// ``EnvironmentValues/installVolatileReadTracker(_:)`` alone would leave
    /// it gating every measure after the subtree was done. Assigning the
    /// environment alone is worse: the measure memo gates on the mirror, so the
    /// subtree's volatile reads land on a tracker the gate never reads, and a
    /// size that depended on the clock was stored as safe. (Debug builds trap
    /// on that in `measureChild`, which is how a navigation stack's covered
    /// root was found doing it.)
    ///
    /// - Parameters:
    ///   - tracker: The tracker the subtree records to.
    ///   - body: Renders the subtree, with the context to render it in.
    /// - Returns: What `body` returns.
    package func withVolatileReadTracker<Result>(
        _ tracker: VolatileReadTracker, _ body: (RenderContext) -> Result
    ) -> Result {
        var copy = self
        let passMirror = environment.renderCache?.volatileReadTracker
        copy.environment.installVolatileReadTracker(tracker)
        defer { environment.renderCache?.volatileReadTracker = passMirror }
        return body(copy)
    }
}
