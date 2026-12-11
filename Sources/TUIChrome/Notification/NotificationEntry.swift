//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationEntry.swift
//
//  One notification as the service keeps it.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Notification Entry

/// A single notification in the service queue.
///
/// Each entry carries the message, timing, and a unique identifier
/// for lifecycle tracking. Entries are created by ``NotificationService``'s `post` methods
/// and drawn by ``NotificationOverlay``.
struct NotificationEntry: Identifiable, Sendable {
    /// Unique identifier for this notification: what its post returned.
    let id: NotificationID

    /// The notification message text: empty for one that draws `content`.
    let message: String

    /// The views it draws in place of `message`, built each frame it is drawn:
    /// `nil` for a text notification.
    ///
    /// A closure, not a view, so the entry stays `Sendable` — no view is kept
    /// where another thread could reach it — and the content is live: built
    /// again every frame, it shows what it reads now. Main-actor isolated, as
    /// every view's body is.
    let content: (@MainActor @Sendable () -> AnyView)?

    /// What it is about, which its colour and glyph say.
    let style: NotificationStyle

    /// Where it is drawn: the channel it stacks in.
    let placement: NotificationPlacement

    /// Whose it is — the window, and the presentation in it, it was posted
    /// from — or `nil` for one posted through `NotificationService.current`,
    /// or whose window has closed since (`reowned(to:)`).
    private(set) var owner: NotificationOwner?

    /// Whether it is drawn above or below what is presented over the window.
    let layer: NotificationLayer

    /// Whether it is covered now — under a presentation, waiting for its
    /// window, or waiting off screen for room.
    private(set) var isCovered = false

    /// Whether the pointer is resting over its toast, holding it on screen.
    private(set) var isHovered = false

    /// The reading at which its clock stops while covered or hovered: `now` for
    /// an off-screen toast or one already faded in, and ``fadeInEndNanos`` for
    /// an on-screen toast paused mid-fade-in so it finishes appearing first.
    private(set) var pausedSinceNanos: UInt64?

    /// How long its clock was stopped before ``pausedSinceNanos``, all told.
    private(set) var pausedNanos: UInt64 = 0

    /// The buttons on it, in order.
    let actions: [NotificationAction]

    /// Whether it was posted with no duration, to stay until dismissed: such
    /// a toast with no actions carries a Close button.
    let staysUntilDismissed: Bool

    /// Whether it has been dismissed, so it is fading out and nothing holds it
    /// visible any more.
    private(set) var isDismissed = false

    /// How long the notification stays visible (in seconds): infinite for
    /// one that stays until it is dismissed, and cut short by a dismissal
    /// (``dismissed(atNanos:)``).
    var duration: TimeInterval

    /// When this notification was posted, in nanoseconds on the service's clock —
    /// ``MonotonicClock`` in an app, the clock the frames are stamped with.
    let postedAtNanos: UInt64

    /// Creates a notification entry.
    ///
    /// - Parameters:
    ///   - message: The notification message text.
    ///   - style: What it is about.
    ///   - placement: Where it is drawn.
    ///   - owner: Whose it is, or `nil` for no window's.
    ///   - layer: Whether it is drawn above or below presentations.
    ///   - duration: Display duration in seconds.
    ///   - postedAtNanos: The service clock's reading at the post.
    ///   - content: The views it draws in place of `message`, or `nil`.
    ///   - actions: The buttons on it.
    init(
        message: String, content: (@MainActor @Sendable () -> AnyView)? = nil, style: NotificationStyle = .plain,
        placement: NotificationPlacement = .topTrailing, owner: NotificationOwner? = nil,
        layer: NotificationLayer = .abovePresentations, actions: [NotificationAction] = [], duration: TimeInterval,
        postedAtNanos: UInt64
    ) {
        self.id = NotificationID()
        self.owner = owner
        self.layer = layer
        self.message = message
        self.content = content
        self.actions = actions
        self.staysUntilDismissed = duration == .infinity
        self.style = style
        self.placement = placement
        // A NaN duration has no end to count to: taken as none, so the toast
        // fades in and straight back out. An infinite one stays, and the
        // clock saturates at its end (``AnimationClock/nanoseconds(_:)``).
        self.duration = duration.isNaN ? 0 : duration
        self.postedAtNanos = postedAtNanos
    }

    /// The reading at which this notification's fade-in finishes.
    private var fadeInEndNanos: UInt64 {
        postedAtNanos &+ pausedNanos
            &+ UInt64(clamping: AnimationClock.nanoseconds(NotificationTiming.fadeInDuration))
    }

    /// Whether its clock is currently standing still at `now`: false before
    /// ``pausedSinceNanos``, while an on-screen covered or hovered toast is
    /// still finishing its fade-in.
    func isClockStopped(atNanos now: UInt64) -> Bool {
        guard let since = pausedSinceNanos else { return false }
        return now >= since
    }

    /// Seconds from the post to `now`, on the same clock, less the time its
    /// clock has been stopped — capped at ``pausedSinceNanos`` while paused;
    /// zero for a `now` before it.
    ///
    /// Saturating because the two readings can come from different moments of one
    /// frame: a toast posted while a frame renders is younger than that frame's stamp.
    func age(atNanos now: UInt64) -> TimeInterval {
        let stopped = min(now, pausedSinceNanos ?? now)
        let start = postedAtNanos &+ pausedNanos
        return stopped > start ? Double(stopped - start) / 1_000_000_000 : 0
    }

    /// Folds any paused time already elapsed before `now` into ``pausedNanos``.
    private func flushingPause(atNanos now: UInt64) -> Self {
        guard let since = pausedSinceNanos, now > since else { return self }
        var flushed = self
        flushed.pausedNanos &+= now - since
        flushed.pausedSinceNanos = now
        return flushed
    }

    /// This notification, covered at `now`: its clock stops, until
    /// ``uncovered(atNanos:)`` — immediately when off screen (`allowsFadeIn`
    /// false), or as soon as its fade-in finishes when drawn beneath a
    /// presentation (`allowsFadeIn` true). One dismissed — going, whatever
    /// covers it — is unchanged.
    func covered(atNanos now: UInt64, allowsFadeIn: Bool = false) -> Self {
        guard !isDismissed else { return self }
        var covered = flushingPause(atNanos: now)
        covered.isCovered = true
        covered.isHovered = false
        covered.pausedSinceNanos = allowsFadeIn ? max(now, covered.fadeInEndNanos) : now
        return covered
    }

    /// This notification, no longer covered at `now`: its clock runs again
    /// from where it stopped unless the pointer still holds it. One not
    /// covered is unchanged.
    func uncovered(atNanos now: UInt64) -> Self {
        guard isCovered else { return self }
        var uncovered = flushingPause(atNanos: now)
        uncovered.isCovered = false
        if !uncovered.isHovered { uncovered.pausedSinceNanos = nil }
        return uncovered
    }

    /// How long a hovered toast stays visible at the least after the pointer
    /// leaves it, in seconds, so rescuing a toast near or in its fade-out does
    /// not vanish the instant the pointer crosses its border.
    static let hoverReleaseGrace: TimeInterval = 1.0

    /// This notification with its pointer-hover state set to `hovering` at
    /// `now`: while hovered, its visible countdown pauses (after finishing any
    /// fade-in) and any toast already near or in its fade-out is restored to
    /// full opacity with ``hoverReleaseGrace`` remaining.
    func hovered(_ hovering: Bool, atNanos now: UInt64) -> Self {
        if hovering {
            guard !isDismissed, !isCovered, !isHovered else { return self }
            var hovered = flushingPause(atNanos: now)
            let visibleSoFar = max(0, hovered.age(atNanos: now) - NotificationTiming.fadeInDuration)
            if hovered.duration - visibleSoFar < Self.hoverReleaseGrace {
                hovered.duration = max(hovered.duration, visibleSoFar + Self.hoverReleaseGrace)
            }
            hovered.isHovered = true
            hovered.pausedSinceNanos = max(now, hovered.fadeInEndNanos)
            return hovered
        }
        guard isHovered else { return self }
        var unhovered = flushingPause(atNanos: now)
        unhovered.isHovered = false
        if !unhovered.isCovered { unhovered.pausedSinceNanos = nil }
        return unhovered
    }

    /// This notification as `owner`'s: for one whose owner has gone — a
    /// window closed, a sheet dismissed — handed to what is there now, where
    /// it would otherwise wait for good for a window that never comes back to
    /// the front.
    func reowned(to owner: NotificationOwner?) -> Self {
        var reowned = self
        reowned.owner = owner
        return reowned
    }

    /// This notification, dismissed at `now`: its visible stretch ends there,
    /// so it fades out from `now` — or from the end of its fade-in, for one
    /// dismissed while it fades in. One already fading out, or gone, is
    /// unchanged.
    func dismissed(atNanos now: UInt64) -> Self {
        // Its clock runs again: it is going, whatever covers or hovers it.
        var dismissed = flushingPause(atNanos: now)
        dismissed.isCovered = false
        dismissed.isHovered = false
        dismissed.pausedSinceNanos = nil
        dismissed.duration = min(duration, max(0, dismissed.age(atNanos: now) - NotificationTiming.fadeInDuration))
        dismissed.isDismissed = true
        return dismissed
    }

    /// How long a toast whose button has the focus stays visible after the
    /// focus leaves it, at the least, in seconds.
    static let heldVisible: TimeInterval = 2

    /// This notification, held visible at `now` because a button on it has
    /// the focus: its visible stretch runs at least ``heldVisible`` past
    /// `now`, extended a stretch at a time — so a held toast changes its
    /// timing about once every ``heldVisible`` seconds, not every frame. One
    /// dismissed is unchanged.
    func held(atNanos now: UInt64) -> Self {
        let visibleSoFar = age(atNanos: now) - NotificationTiming.fadeInDuration
        guard !isDismissed, duration - visibleSoFar < Self.heldVisible / 2 else { return self }
        var held = self
        held.duration = max(duration, visibleSoFar + Self.heldVisible)
        return held
    }

    /// The service clock's reading at which this notification has finished
    /// fading out: never while its clock is paused, and later by as long as it
    /// was.
    var expiresAtNanos: UInt64 {
        guard pausedSinceNanos == nil else { return .max }
        let lifetime = NotificationTiming.fadeInDuration + duration + NotificationTiming.fadeOutDuration
        return postedAtNanos &+ pausedNanos &+ UInt64(clamping: AnimationClock.nanoseconds(lifetime))
    }
}
