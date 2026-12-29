//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorAnimation.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

/// Fades a colour that changed inside ``withAnimation(_:_:)``.
///
/// ## Why colours do not go through `Animatable`
///
/// Every other animated thing here declares ``Animatable`` and lets the
/// framework substitute its value before it renders. A colour cannot: the
/// animatable data would have to be the colour's components, and a TUI
/// `Color` may be *semantic* — `.palette.accent` is not a red, a green and a
/// blue until it meets a palette, and a palette is not available where
/// `animatableData` is read. SwiftUI has the same problem and solves it the
/// same way, with an internal resolved-colour type its public `Color` never
/// exposes.
///
/// So a modifier that paints asks *here* instead, at render, where the palette
/// is in the environment. The app-facing API is unchanged — `withAnimation`
/// and `.animation(_:value:)` work on colours exactly as on anything else.
///
/// ## What it costs
///
/// A render pass per frame for the animation's duration, like any other
/// non-`.opacity` animation: a colour reaches the screen through whatever drew
/// it, so there is no single buffer to re-style per phase. For a colour that
/// should move *forever* — a focus pulse, a breathing indicator — use
/// ``AnimatedColor``, which hands the run loop the whole cycle and costs no
/// render passes at all. See <doc:AnimatingYourOwnView>.
package enum ColorAnimation {
    // PAINT-ANIM (2026-11-29): a measure where nothing moves asks the store nothing.
    /// A colour's animatable data: its resolved red, green, blue and alpha.
    ///
    /// Nested pairs because ``VectorArithmetic`` is a two-method protocol; the
    /// components are `Double` so the interpolation happens at full precision
    /// and only the drawn colour is rounded back to bytes.
    ///
    /// Alpha is a channel here rather than something carried around the
    /// animation, because it is a thing that MOVES: fading a translucent
    /// highlight in is a change of alpha and nothing else, and snapping it while
    /// interpolating the other three would animate the wrong half of the colour.
    ///
    /// **It is not free, and the cost is measured.** `PaintAnimation.resolving`
    /// runs every stop of a gradient through here, on every background, on every
    /// frame — so a fourth `Double` (32 bytes of `AnimatablePair` rather than 24)
    /// is `gradients` **+1.7%** [−2.0%, −1.3%] against three channels, with
    /// `textwall` and `fanout` indistinguishable. Paired A/B, 20 reps.
    ///
    /// Kept because the alternative is worse than slower: carrying the target's
    /// alpha through unanimated makes an alpha-only change SNAP while the three
    /// channels that did not change interpolate, and an alpha-only change is
    /// exactly what "fade a translucent highlight in" is. Reverting to three
    /// channels and snapping is a one-line change if that trade is ever the wrong
    /// way round.
    ///
    /// The real waste it sat on was older and larger: `resolving` consulted the
    /// animation store for every colour on every walk whether or not anything
    /// was animating. Now a measure where nothing
    /// moves and no animation is in force asks nothing, and a render asks with
    /// one lookup, reading what is in force only for a colour not settled. The
    /// render's lookup stays: its first sight is the record a later change
    /// animates from, and its asking is what keeps that record alive.
    package typealias Data = AnimatablePair<
        Double, AnimatablePair<Double, AnimatablePair<Double, Double>>
    >

    /// The colour to draw for `target` this frame.
    ///
    /// - Parameters:
    ///   - target: What the view tree says the colour is now. Resolved against
    ///     the palette here, so a semantic colour animates between whatever it
    ///     resolves to at each end.
    ///   - owner: The type that paints with it — the same discriminator the
    ///     animation store uses everywhere, so two colour modifiers at one
    ///     identity do not collide.
    ///   - slot: Which of that type's colours this is.
    ///   - context: The render context.
    /// - Returns: `target` unchanged when nothing is moving; otherwise the
    ///   colour partway between where it was and where it is going.
    @MainActor
    package static func resolving(
        _ target: Color, owner: Any.Type, slot: Int = 0, context: RenderContext
    ) -> Color {
        guard let storage = context.stateStorage else { return target }
        // A measure where every lookup answers the target asks nothing, not
        // even the palette (WL-Q3, ``AnimationStore/measureAnswersEveryTarget(context:)``).
        if storage.animations.measureAnswersEveryTarget(context: context) { return target }
        let palette = context.environment.palette
        let resolved = target.resolve(with: palette)
        guard let components = resolved.rgbComponents else { return target }

        let key = AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(owner), slot: slot)
        let wanted = data(components, alpha: resolved.alpha)
        let drawn = storage.animations.value(for: key, target: wanted, isMeasuring: context.isMeasuring) {
            // One read for both halves — see `AnimatableResolution` — and only
            // for a colour that is not settled at `wanted`.
            let frame = context.environment.animationFrame
            return (frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil, frame.nowNanos)
        }
        guard drawn != wanted else { return target }

        // The picture is now a function of time, so a value memo must not cache
        // this subtree — it would freeze the fade on its first frame.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        return color(drawn)
    }

    private static func data(
        _ rgb: (red: UInt8, green: UInt8, blue: UInt8), alpha: UInt8
    ) -> Data {
        AnimatablePair(
            Double(rgb.red),
            AnimatablePair(Double(rgb.green), AnimatablePair(Double(rgb.blue), Double(alpha))))
    }

    /// A colour back from its components, clamped — a spring overshoots, and
    /// 300 is not a channel.
    private static func color(_ data: Data) -> Color {
        // swiftlint:disable:next framework_colour_literal - arithmetic: an animated colour back from its interpolated channels
        var result = Color.rgb(
            channel(data.first), channel(data.second.first), channel(data.second.second.first))
        result.alpha = channel(data.second.second.second)
        return result
    }

    private static func channel(_ value: Double) -> UInt8 {
        UInt8.clampedByte(value)
    }
}
