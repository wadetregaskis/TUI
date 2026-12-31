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

    /// What holds it on screen now, its clock stopped: nothing for one whose
    /// clock runs.
    private(set) var holds: NotificationHold = []

    /// Whether it is covered now — under a presentation, waiting for its
    /// window, or waiting off screen for room.
    var isCovered: Bool { holds.contains(.covered) }

    /// The reading at which its clock stops while held: `now` for an
    /// off-screen toast or one already faded in, and ``fadeInEndNanos`` for an
    /// on-screen toast held mid-fade-in, so it finishes appearing first.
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
        // A NaN or negative duration has no positive stretch to count to: taken
        // as none, so the toast fades in and straight back out. An infinite one
        // stays, and the clock saturates at its end (``AnimationClock/nanoseconds(_:)``).
        self.duration = duration.isNaN || duration < 0 ? 0 : duration
        self.postedAtNanos = postedAtNanos
    }

    /// The reading at which this notification's fade-in finishes.
    private var fadeInEndNanos: UInt64 {
        postedAtNanos &+ pausedNanos
            &+ UInt64(clamping: AnimationClock.nanoseconds(NotificationTiming.fadeInDuration))
    }

    /// Whether its clock is currently standing still at `now`: false before
    /// ``pausedSinceNanos``, while an on-screen held toast is still finishing
    /// its fade-in.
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

    /// How long a toast stays visible after the pointer or the focus lets go
    /// of it, at the least, in seconds: one taken near or during its fade-out
    /// is put back to full strength with this long to go, so it doesn't vanish
    /// the moment it is let go.
    static let heldVisible: TimeInterval = 2

    /// This notification, held by `hold` at `now`: its clock stops, until
    /// ``releasing(_:atNanos:)`` lets go of the last hold, and then runs on
    /// from where it stopped.
    ///
    /// It stops at once for a toast covered off screen (`allowsFadeIn` false),
    /// and as soon as its fade-in finishes for one drawn (`allowsFadeIn` true),
    /// so it finishes appearing first. Covering it lets go of the pointer and
    /// the focus, which cannot reach it there, and a covered toast takes
    /// neither; the pointer still resting on it takes it again once the cover
    /// goes (`NotificationToast`'s hover). The pointer or the focus taking a toast with less than half
    /// of ``heldVisible`` to go gives it ``heldVisible``. One dismissed — going,
    /// whatever holds it — is unchanged.
    func holding(_ hold: NotificationHold, atNanos now: UInt64, allowsFadeIn: Bool = true) -> Self {
        guard !isDismissed else { return self }
        var held = flushingPause(atNanos: now)
        if hold == .covered {
            held.holds = .covered
        } else {
            guard !holds.contains(hold), !isCovered else { return self }
            let visibleSoFar = max(0, held.age(atNanos: now) - NotificationTiming.fadeInDuration)
            if held.duration - visibleSoFar < Self.heldVisible / 2 {
                held.duration = visibleSoFar + Self.heldVisible
            }
            held.holds.insert(hold)
        }
        held.pausedSinceNanos = allowsFadeIn ? max(now, held.fadeInEndNanos) : now
        return held
    }

    /// This notification, no longer held by `hold` at `now`: its clock runs
    /// again from where it stopped, unless something else still holds it. One
    /// `hold` doesn't hold is unchanged.
    func releasing(_ hold: NotificationHold, atNanos now: UInt64) -> Self {
        guard holds.contains(hold) else { return self }
        var released = flushingPause(atNanos: now)
        released.holds.remove(hold)
        if released.holds.isEmpty { released.pausedSinceNanos = nil }
        return released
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
        // Its clock runs again: it is going, whatever holds it.
        var dismissed = flushingPause(atNanos: now)
        dismissed.holds = []
        dismissed.pausedSinceNanos = nil
        dismissed.duration = min(duration, max(0, dismissed.age(atNanos: now) - NotificationTiming.fadeInDuration))
        dismissed.isDismissed = true
        return dismissed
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

// MARK: - Notification Hold

/// What holds a toast on screen, its clock stopped: one or more at once, and
/// its clock runs again when the last lets go.
struct NotificationHold: OptionSet, Sendable {
    let rawValue: UInt8

    /// Covered: under a presentation, waiting for its window, or waiting off
    /// screen for room.
    static let covered = Self(rawValue: 1 << 0)

    /// The pointer resting over it.
    static let hovered = Self(rawValue: 1 << 1)

    /// The focus on it, or on one of its buttons.
    static let focused = Self(rawValue: 1 << 2)

    /// Its text selected, or being selected.
    static let selected = Self(rawValue: 1 << 3)
}
