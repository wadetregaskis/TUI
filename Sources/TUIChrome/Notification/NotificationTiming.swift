//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationTiming.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Notification Timing

/// Constants and utilities for notification animation timing.
///
/// Provides the fade-in and fade-out durations, and the opacity and wake
/// calculations, used by ``NotificationOverlay`` during rendering.
enum NotificationTiming {
    /// Duration of the fade-in phase in seconds.
    static let fadeInDuration: TimeInterval = 0.2

    /// Duration of the fade-out phase in seconds.
    static let fadeOutDuration: TimeInterval = 0.3

    /// How many ticks of 1/60 s a frame of a fade is drawn for: 2, a thirtieth of a
    /// second, the frame indeterminate bars and view animations step at.
    ///
    /// Not a sleep length: every wake the animation task plans is the instant a frame
    /// of 2 ticks begins on the clock the run loop stamps its frames with
    /// (``nextWakeNanos(after:due:)``), so a fade's renders land on instants the other
    /// animations on screen already change at. It used to sleep 23.8 ms from wherever
    /// its last sleep ended: about 42 renders a second, at instants no other animation
    /// shares, a rate a 60 Hz display cannot hold for a whole number of refreshes.
    static let frameTicks = 2

    /// The longest this will sleep even when nothing is due to change.
    ///
    /// A notification posted while an existing one is mid-life does not restart
    /// the animation task — it is guarded by the lifecycle token — so the sleep
    /// in progress is what decides when the new one first draws. Sleeping the
    /// whole flat stretch would leave a toast invisible for up to three
    /// seconds; a quarter of a second is the compromise, and still deletes the
    /// overwhelming majority of the wakes. The wake is the first frame instant at or
    /// after it, so up to one tick later.
    static let longestSleep: TimeInterval = 0.25

    /// How long until the opacity of a notification `elapsed` seconds old
    /// changes: 0 mid-fade, where it changes continuously.
    ///
    /// The whole point: a notification's opacity is a flat **1.0** for its
    /// entire visible duration — three seconds of the usual three and a half —
    /// and only the two fades at either end actually vary. Waking for every frame
    /// throughout means most renders draw a byte-identical screen, each one a full
    /// measure/layout/render/diff.
    static func timeUntilOpacityChanges(
        elapsed: TimeInterval, visibleDuration: TimeInterval
    ) -> TimeInterval {
        let clampedVisible = visibleDuration.isNaN || visibleDuration < 0 ? 0 : visibleDuration
        // Mid-fade, either end: the value moves continuously, so the next frame draws it.
        if elapsed < fadeInDuration { return 0 }
        let afterFadeIn = elapsed - fadeInDuration
        // The flat stretch: nothing changes until it ends.
        if afterFadeIn < clampedVisible { return clampedVisible - afterFadeIn }
        let afterVisible = afterFadeIn - clampedVisible
        if afterVisible < fadeOutDuration { return 0 }
        // Gone. The caller stops on its own expiry check; this simply asks for
        // nothing more.
        return .infinity
    }

    /// What one frame showed of one notification, for the animation task to
    /// tell whether a wake has anything new to draw.
    struct Shown: Equatable {
        /// The notification.
        let id: NotificationID
        /// Its duration then, which a dismissal shortens.
        let duration: TimeInterval
    }

    /// Whether the animation task's wake should ask for a frame: where the
    /// soonest change it slept towards was `due` seconds off when it went to
    /// sleep, and the notifications are `shown` now and were `lastShown` at
    /// the last frame it asked for.
    ///
    /// Yes for a change it slept to — mid-fade, or the end of a visible
    /// stretch no further off than ``longestSleep`` — and where what is shown
    /// has changed since. No for a wake that only bounds the sleep, which would
    /// draw what is already on the screen.
    static func wakeDraws(due: TimeInterval, shown: [Shown], lastShown: [Shown]) -> Bool {
        due <= longestSleep || shown != lastShown
    }

    /// The instant the animation task wakes next, in nanoseconds on its clock, when it
    /// is `now` and the soonest opacity change is `due` seconds away
    /// (``timeUntilOpacityChanges(elapsed:visibleDuration:)``): the first instant a
    /// frame of ``frameTicks`` begins at or after that change, or after
    /// ``longestSleep`` if that comes first, and always after `now`, so mid-fade,
    /// where the change is now, it is the next frame's.
    ///
    /// Frames counted from tick zero of the clock, as every run's and scheduler grid's
    /// are, so the instants are the ones a bar or a view animation on the same screen
    /// changes at: a toast adds renders only where nothing else already renders.
    static func nextWakeNanos(after now: Int64, due: TimeInterval) -> Int64 {
        let change = now.addingReportingOverflow(AnimationClock.nanoseconds(max(0, min(longestSleep, due))))
        guard !change.overflow else { return .max }
        // A nanosecond before the change, so a change on a frame's first instant wakes
        // there; never before `now`, so a change due now wakes at the next frame.
        return AnimationClock.nanoseconds(
            ofNextTickMultiple: frameTicks, after: max(now, change.partialValue - 1))
    }

    /// Calculates the current opacity based on elapsed time and phase.
    ///
    /// The notification goes through three phases:
    /// 1. Fade-in (0 → 1.0 over `fadeInDuration`)
    /// 2. Visible (1.0 for `visibleDuration`)
    /// 3. Fade-out (1.0 → 0.0 over `fadeOutDuration`)
    ///
    /// - Parameters:
    ///   - elapsed: Time elapsed since the notification appeared.
    ///   - visibleDuration: How long the notification stays fully visible.
    /// - Returns: The current opacity value between 0.0 and 1.0.
    static func opacity(elapsed: TimeInterval, visibleDuration: TimeInterval) -> Double {
        guard elapsed > 0 else { return 0.0 }
        if elapsed < fadeInDuration {
            return min(1.0, elapsed / fadeInDuration)
        }

        let visible = visibleDuration.isNaN ? 0.0 : max(0.0, visibleDuration)
        let afterFadeIn = elapsed - fadeInDuration
        if afterFadeIn < visible {
            return 1.0
        }

        let afterVisible = afterFadeIn - visible
        if afterVisible < fadeOutDuration {
            return max(0.0, 1.0 - afterVisible / fadeOutDuration)
        }

        return 0.0
    }
}
