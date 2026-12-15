//  🖥️ TUI — A Terminal UI framework for Swift
//  SizeGlide.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The owner a box's size glide is keyed by in the ``AnimationStore``: the
/// box's identity, this type, and slot 0.
private enum SizeGlide {}

/// The size a box draws at on a frame it glides on, and the size its glide
/// started from (``RenderContext/glidingSize(width:height:)``).
package struct GlidingSize: Equatable {
    package var width: Int
    package var height: Int
    /// Its old size, or where a glide the change interrupted had got to.
    package var fromWidth: Int
    package var fromHeight: Int
}

extension RenderContext {
    // A-FB16-1 option 2 (owner, 2026-12-14), in place of option 3 (2026-10-27).
    // Reduce motion: owner decision A-D3M-1, a glide is motion.
    /// The size a box that lays itself out at `width` × `height` draws at on
    /// this frame
    /// — part of the way from the size it had, under the animation of the
    /// change that resized it — or `nil` when it draws at `target`, which is
    /// the answer on every frame but the ones it glides on.
    ///
    /// SwiftUI animates every view's frame, and a bordered card that loses a
    /// row draws its border shrinking. A terminal glides the box's drawn size
    /// in whole cells instead, beside its neighbours, which the stack glides
    /// (``glidingPlacements(of:drawing:at:departing:)``): the same animation,
    /// from the same frame, rounded by the same rule (``ChildPlacement``), so a
    /// rule and the view against it stay flush on every frame. The layout is
    /// the target's from the frame of the change; only the drawing glides.
    ///
    /// The size is an animated value in the ``AnimationStore``, asked about
    /// only while it moves, so it is interrupted and merged, held still by
    /// reduce motion and waited on by a `withAnimation` completion as every
    /// other animated value is. A box seen for the first time is drawn at its
    /// size, not grown from nothing; a change nothing animates jumps.
    ///
    /// The render walk only: a measure, and a transition body being scrubbed
    /// (``AnimationStore/scrub``), draw at the target.
    ///
    /// - Parameters:
    ///   - width: The box's width as it lays itself out this frame.
    ///   - height: Its height.
    @MainActor
    package func glidingSize(width: Int, height: Int) -> GlidingSize? {
        // Held as a placement, x the width and y the height: the animatable
        // value a child's glide is, rounded by the one rule.
        let target = ChildPlacement(x: width, y: height)
        guard !isMeasuring, let storage = stateStorage, storage.animations.scrub == nil else { return nil }
        let store = storage.placements
        let animations = storage.animations
        guard let record = store.sizeRecord(at: identity) else {
            store.remember(size: target, at: identity, walk: animations.currentWalk)
            return nil
        }
        // At rest: the size it had, nothing moving. Every bordered box on
        // every frame nothing resizes it, which asks the store nothing.
        let changed = record.size != target
        guard changed || record.gliding else { return nil }

        let key = AnimationStore.Key(identity: identity, owner: ObjectIdentifier(SizeGlide.self), slot: 0)
        let frame = environment.animationFrame
        let inForce = frame.canAnimate ? environment.transaction.effectiveAnimation : nil
        let animation = environment.accessibilityReduceMotion ? nil : inForce
        if changed {
            let old = record.size
            record.size = target
            if let inFlight = animations.presentedValue(
                at: key, as: AnimatablePair<Double, Double>.self, nowNanos: frame.nowNanos)
            {
                record.from = ChildPlacement(inFlight)
            } else {
                // A change nothing animates, or the box's appearance: drawn
                // at its size.
                guard animation != nil, !store.appearedEarlierThisPass(record, walk: animations.currentWalk) else {
                    record.from = target
                    return nil
                }
                record.from = old
                animations.settle(key, at: old.animatable, nowNanos: frame.nowNanos)
            }
        }
        let value = animations.value(
            for: key, target: target.animatable, animation: animation, nowNanos: frame.nowNanos, isMeasuring: false)
        let wasGliding = record.gliding
        record.gliding = animations.isAnimating(at: key, nowNanos: frame.nowNanos)
        // Landed: drawn as a box at rest is, so the last frame of a glide is
        // the picture every frame after it is. But not one a memo keeps — see
        // the landing in `glidingPlacements`, which this is for the same
        // reason.
        guard record.gliding else {
            if wasGliding { environment.volatileReadTracker?.recordRenderSideEffect() }
            return nil
        }
        // The picture is a function of the clock, which no memo can reproduce
        // from a buffer it kept.
        environment.volatileReadTracker?.recordRenderSideEffect()
        let presented = ChildPlacement(value)
        return GlidingSize(
            width: max(0, presented.x), height: max(0, presented.y), fromWidth: record.from.x,
            fromHeight: record.from.y)
    }
}
