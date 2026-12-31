//  🖥️ TUI — A Terminal UI framework for Swift
//  Spring.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// A representation of a spring's motion.
///
/// Use this type to convert between different representations of spring
/// parameters:
///
/// ```swift
/// let spring = Spring(duration: 0.5, bounce: 0.3)
/// let (mass, stiffness, damping) = (spring.mass, spring.stiffness, spring.damping)
/// // (1.0, 157.9, 17.6)
///
/// let spring2 = Spring(mass: 1, stiffness: 100, damping: 10)
/// let (duration, bounce) = (spring2.duration, spring2.bounce)
/// // (0.63, 0.5)
/// ```
///
/// You can also use it to query for a spring's position and its other
/// properties for a given set of inputs:
///
/// ```swift
/// func unitPosition(time: TimeInterval) -> Double {
///     let spring = Spring(duration: 0.5, bounce: 0.3)
///     return spring.value(target: 1.0, time: time)
/// }
/// ```
///
/// Every number here matches SwiftUI's `Spring` — including two of its quirks,
/// kept so that ported arithmetic agrees: an overdamped spring's `stiffness`
/// reads `(2ζ² − 1)` times the stiffness it moves with, and the settling
/// duration of a critically or overdamped spring is found in steps of a tenth
/// of a second. The motion itself is the closed form of a damped harmonic
/// oscillator, which is also what TUI's spring animations are drawn with.
public struct Spring: Hashable, Sendable {
    /// The time for one undamped oscillation, the spring's pace.
    private let pace: Double

    /// The damping ratio: 1 is critical, below it bounces, above it is slower.
    private let ratio: Double

    /// The mass, which scales the force the spring reports.
    private let springMass: Double

    private init(pace: Double, ratio: Double, mass: Double) {
        self.pace = pace
        self.ratio = ratio
        self.springMass = mass
    }

    // MARK: - Making one

    /// Makes a spring from how brisk it feels and how much it bounces: the
    /// easiest way to describe one.
    ///
    /// - Parameters:
    ///   - duration: The spring's pace, in seconds: about how long a spring
    ///     without bounce takes to arrive. A bouncy one keeps swinging after
    ///     that, and this is then the time one swing takes.
    ///   - bounce: `0` arrives as fast as it can without overshooting. Above
    ///     `0` it overshoots and swings back, more the closer to `1`, which
    ///     swings for ever. Below `0` it slows as it nears the end, more the
    ///     closer to `-1`. Clamped to `-1...1`.
    public init(duration: TimeInterval = 0.5, bounce: Double = 0.0) {
        // Above 1 is clamped, as SwiftUI does. At -1 and below SwiftUI's
        // ratio is infinite or NaN; this stops a hair short, an overdamped
        // spring so slow it never visibly arrives, rather than a NaN that
        // reaches a cell coordinate.
        let clamped = min(1, max(-0.999, bounce))
        self.init(
            pace: duration, ratio: clamped >= 0 ? 1 - clamped : 1 / (1 + clamped), mass: 1)
    }

    /// Makes a spring from the time one swing takes and how quickly the
    /// swinging dies away.
    ///
    /// - Parameters:
    ///   - response: Roughly how long one swing takes, in seconds: smaller is
    ///     stiffer.
    ///   - dampingRatio: `1` is the least damping that never overshoots;
    ///     less overshoots and swings, more creeps in slowly.
    public init(response: Double, dampingRatio: Double) {
        self.init(pace: response, ratio: dampingRatio, mass: 1)
    }

    /// Makes a spring from the physics: a weight on a spring, slowed by
    /// friction.
    ///
    /// - Parameters:
    ///   - mass: How heavy the weight on the end of the spring is.
    ///   - stiffness: How hard the spring pulls for each unit it is stretched.
    ///   - damping: How hard friction pushes back for each unit of speed.
    ///   - allowOverDamping: Whether these numbers may make a spring that
    ///     creeps in more slowly than a critically damped one. If `false`, such
    ///     a spring is made critically damped instead.
    public init(
        mass: Double = 1.0, stiffness: Double, damping: Double, allowOverDamping: Bool = false
    ) {
        let omega = (stiffness / mass).squareRoot()
        let ratio = damping / (2 * (stiffness * mass).squareRoot())
        self.init(
            pace: 2 * Double.pi / omega, ratio: allowOverDamping ? ratio : min(ratio, 1),
            mass: mass)
    }

    /// Makes a spring that comes to rest in about the time given.
    ///
    /// - Parameters:
    ///   - settlingDuration: Roughly how long the spring should take to stop,
    ///     in seconds.
    ///   - dampingRatio: How quickly the swinging dies away: `1` never
    ///     overshoots, less swings. Above 1 is treated as 1.
    ///   - epsilon: The threshold for how small all subsequent values need to
    ///     be before the spring is considered to have settled.
    ///
    /// The spring is solved from SwiftUI's own relation, which is
    /// not the one ``settlingDuration`` answers by: as in SwiftUI, the spring
    /// made here reports a somewhat longer settling duration than it was asked
    /// for.
    public init(settlingDuration: TimeInterval, dampingRatio: Double, epsilon: Double = 0.001) {
        let ratio = dampingRatio.isFinite ? min(max(dampingRatio, 0), 1) : 1
        let clampedEpsilon = epsilon.isFinite && epsilon > 0 ? epsilon : 0.001
        guard settlingDuration.isFinite, settlingDuration > 0, ratio > 0 else {
            self.init(
                pace: settlingDuration.isFinite ? max(0, settlingDuration) : 0, ratio: ratio, mass: 1)
            return
        }
        let decay: Double  // ζω₀ · settlingDuration, or ω₀ · settlingDuration when critical
        if ratio < 1 {
            let envelope = ratio / ((1 - ratio * ratio).squareRoot() * clampedEpsilon)
            decay = envelope > 1 ? log(envelope) / ratio : 0
        } else {
            // (1 + x)·e^(−x) = ε: the critically damped envelope's crossing.
            decay = Self.crossing { x in (1 + x) * exp(-x) - clampedEpsilon }
        }
        let pace = decay.isFinite && decay > 0 ? 2 * Double.pi * settlingDuration / decay : 0
        self.init(pace: pace, ratio: ratio, mass: 1)
    }

    /// A spring that glides in without bouncing, at a pace of half a second.
    public static var smooth: Self { smooth() }

    /// A spring that glides in without bouncing, at the pace you give it.
    ///
    /// - Parameters:
    ///   - duration: How brisk the spring feels, in seconds.
    ///   - extraBounce: Bounce to add; this spring has none of its own.
    public static func smooth(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Self {
        Self(duration: duration, bounce: extraBounce)
    }

    /// A brisk spring with a slight overshoot, at a pace of half a second.
    public static var snappy: Self { snappy() }

    /// A brisk spring with a slight overshoot, at the pace you give it.
    ///
    /// - Parameters:
    ///   - duration: How brisk the spring feels, in seconds.
    ///   - extraBounce: Bounce to add to this spring's own 0.15.
    public static func snappy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Self {
        Self(duration: duration, bounce: 0.15 + extraBounce)
    }

    /// A spring with a lively overshoot, at a pace of half a second.
    public static var bouncy: Self { bouncy() }

    /// A spring with a lively overshoot, at the pace you give it.
    ///
    /// - Parameters:
    ///   - duration: How brisk the spring feels, in seconds.
    ///   - extraBounce: Bounce to add to this spring's own 0.3.
    public static func bouncy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Self {
        Self(duration: duration, bounce: 0.3 + extraBounce)
    }

    // MARK: - Its parameters

    /// How brisk the spring feels, in seconds: its pace.
    public var duration: TimeInterval { pace }

    /// The time one swing of the spring takes, in seconds: the same number
    /// as ``duration``, by another name.
    public var response: Double { pace }

    /// How bouncy the spring is: 0 for none, up to 1 for an undamped one,
    /// negative for an overdamped one.
    public var bounce: Double { ratio <= 1 ? 1 - ratio : 1 / ratio - 1 }

    /// How quickly the swinging dies away: `1` is the least that never
    /// overshoots, less swings, more creeps in.
    public var dampingRatio: Double { ratio }

    /// How heavy the weight on the end of the spring is.
    public var mass: Double { springMass }

    /// How hard the spring pulls for each unit it is stretched.
    ///
    /// A stiffer spring swings fewer times and stops sooner; a softer one
    /// swings more and takes longer to stop.
    ///
    /// For an overdamped spring this is `(2ζ² − 1)` times the stiffness the
    /// spring moves with, matching SwiftUI.
    public var stiffness: Double {
        let natural = springMass * (2 * Double.pi / pace) * (2 * Double.pi / pace)
        return ratio <= 1 ? natural : natural * (2 * ratio * ratio - 1)
    }

    /// How hard friction pushes back for each unit of speed.
    ///
    /// Less of it lets the spring overshoot and swing; more of it makes the
    /// swings fewer and smaller, until there are none.
    public var damping: Double { 4 * Double.pi * springMass * ratio / pace }

    /// Roughly how long the spring takes to come to rest, in seconds.
    ///
    /// It is ``settlingDuration(target:initialVelocity:epsilon:)`` for a move
    /// of 1 from a standstill, settled once within 0.001.
    public var settlingDuration: TimeInterval {
        settlingDuration(target: 1.0, initialVelocity: 0.0, epsilon: 0.001)
    }

    // MARK: - Its motion

    /// The undamped angular frequency, ω₀: infinite — a spring that arrives
    /// at once — for a pace of zero, a negative one or NaN. Spelled out because
    /// `2π / 0` is infinite but a negative pace gave a negative ω₀, which the
    /// motion reads as "not started", so that spring never moved; and an
    /// infinite one has to be met in ``SpringMotion`` before `0 × ∞` makes NaN.
    private var omega: Double { pace > 0 ? 2 * Double.pi / pace : .infinity }

    /// How far the spring has moved `time` seconds into a move of `target`,
    /// having set off at `initialVelocity`.
    public func value<V: VectorArithmetic>(
        target: V, initialVelocity: V = .zero, time: TimeInterval
    ) -> V {
        let motion = SpringMotion(omega: omega, ratio: ratio, time: time)
        // From rest at zero: displaced by −target, moving at the velocity.
        var value = target
        value.scale(by: 1 - motion.displacement)
        var moving = initialVelocity
        moving.scale(by: motion.impulse)
        return value + moving
    }

    /// How fast the spring is moving, per second, `time` seconds into a move
    /// of `target`, having set off at `initialVelocity`.
    public func velocity<V: VectorArithmetic>(
        target: V, initialVelocity: V = .zero, time: TimeInterval
    ) -> V {
        let motion = SpringMotion(omega: omega, ratio: ratio, time: time)
        var value = target
        value.scale(by: -motion.displacementVelocity)
        var moving = initialVelocity
        moving.scale(by: motion.impulseVelocity)
        return value + moving
    }

    /// Moves a spring on by `deltaTime` seconds, updating where it is and how
    /// fast it is going.
    ///
    /// - Parameters:
    ///   - value: Where the spring is; on return, where it has got to.
    ///   - velocity: How fast it is moving; on return, how fast it moves now.
    ///   - target: Where `value` is heading.
    ///   - deltaTime: How many seconds to move it on by.
    public func update<V: VectorArithmetic>(
        value: inout V, velocity: inout V, target: V, deltaTime: TimeInterval
    ) {
        let remaining = target - value
        let moved = self.value(target: remaining, initialVelocity: velocity, time: deltaTime)
        velocity = self.velocity(target: remaining, initialVelocity: velocity, time: deltaTime)
        value += moved
    }

    /// The push on a weight at `position`, moving at `velocity`, from a
    /// spring heading for `target`: its pull towards the target, less the drag
    /// of friction.
    ///
    /// It comes in units of `V` per second, per second.
    public func force<V: VectorArithmetic>(target: V, position: V, velocity: V) -> V {
        var pull = target - position
        pull.scale(by: stiffness)
        var drag = velocity
        drag.scale(by: damping)
        return pull - drag
    }

    /// Roughly how long, in seconds, a move of `target` from a start at
    /// `initialVelocity` takes to come to rest.
    ///
    /// The spring counts as at rest once it stays within `epsilon` of the
    /// target.
    public func settlingDuration<V: VectorArithmetic>(
        target: V, initialVelocity: V = .zero, epsilon: Double
    ) -> TimeInterval {
        guard epsilon.isFinite else { return epsilon == .infinity ? 0 : .infinity }
        guard epsilon > 0 else { return .infinity }
        let displacement = target.magnitudeSquared.squareRoot()
        guard displacement > 0 || initialVelocity.magnitudeSquared > 0 else { return 0 }
        // An instant spring is settled the moment it starts.
        guard omega.isFinite else { return 0 }
        guard ratio > 0 else { return .infinity }
        if ratio < 1 {
            // An exponential envelope over both parts of the motion, as
            // SwiftUI bounds it (measured): |y₀| + |v₀ + ζω₀·y₀|.
            var pushed = initialVelocity
            var held = target
            held.scale(by: -ratio * omega)
            pushed += held
            let amplitude = displacement + pushed.magnitudeSquared.squareRoot()
            return max(0, log(amplitude / epsilon) / (ratio * omega))
        }
        // Critically and overdamped: the first tenth of a second at which
        // the spring is within `epsilon`, as SwiftUI searches for it.
        for step in 1...100_000 {
            let time = Double(step) / 10
            let motion = SpringMotion(omega: omega, ratio: ratio, time: time)
            var away = target
            away.scale(by: -motion.displacement)
            var moving = initialVelocity
            moving.scale(by: motion.impulse)
            away += moving
            if away.magnitudeSquared.squareRoot() < epsilon { return time }
        }
        return .infinity
    }

    /// Where a spring moving `fromValue` to `toValue`, having set off at
    /// `initialVelocity`, has got to `time` seconds in.
    @MainActor
    public func value<V: Animatable>(
        fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval
    ) -> V {
        var result = fromValue
        result.animatableData =
            fromValue.animatableData
            + value(
                target: toValue.animatableData - fromValue.animatableData,
                initialVelocity: initialVelocity.animatableData, time: time)
        return result
    }

    /// How fast a spring moving `fromValue` to `toValue`, having set off at
    /// `initialVelocity`, is going `time` seconds in, per second.
    @MainActor
    public func velocity<V: Animatable>(
        fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval
    ) -> V {
        var result = fromValue
        result.animatableData = velocity(
            target: toValue.animatableData - fromValue.animatableData,
            initialVelocity: initialVelocity.animatableData, time: time)
        return result
    }

    /// The push on a weight at `position`, moving at `velocity`, from a spring
    /// moving `fromValue` to `toValue`.
    ///
    /// The position is relative to `fromValue`, matching SwiftUI: the force at
    /// the start of the travel is the force at a `position` of zero.
    @MainActor
    public func force<V: Animatable>(fromValue: V, toValue: V, position: V, velocity: V) -> V {
        var result = fromValue
        result.animatableData = force(
            target: toValue.animatableData - fromValue.animatableData,
            position: position.animatableData, velocity: velocity.animatableData)
        return result
    }

    /// Roughly how long, in seconds, a spring moving `fromValue` to `toValue`
    /// from a start at `initialVelocity` takes to stay within `epsilon` of
    /// where it is going.
    @MainActor
    public func settlingDuration<V: Animatable>(
        fromValue: V, toValue: V, initialVelocity: V, epsilon: Double
    ) -> TimeInterval {
        settlingDuration(
            target: toValue.animatableData - fromValue.animatableData,
            initialVelocity: initialVelocity.animatableData, epsilon: epsilon)
    }

    /// The root of a decreasing `excess` between 0 and 100, by bisection.
    private static func crossing(_ excess: (Double) -> Double) -> Double {
        var low = 0.0
        var high = 100.0
        for _ in 0..<80 {
            let mid = (low + high) / 2
            if excess(mid) > 0 { low = mid } else { high = mid }
        }
        return high
    }
}

// MARK: - The closed form

/// A damped harmonic oscillator's motion at one instant, as the two responses
/// every motion is a sum of: how much of a starting displacement remains
/// (`displacement`), and where a unit starting velocity has carried it
/// (`impulse`) — with their rates of change.
///
/// One formula for the whole framework: ``Spring``'s values and the spring
/// curve an ``Animation`` is drawn with are both made of these.
struct SpringMotion {
    /// The fraction of a starting displacement still there.
    var displacement: Double
    /// Its rate of change.
    var displacementVelocity: Double
    /// The displacement a unit starting velocity has produced.
    var impulse: Double
    /// Its rate of change.
    var impulseVelocity: Double

    /// The motion `time` seconds after the start, of a spring with undamped
    /// angular frequency `omega` and damping ratio `ratio`.
    ///
    /// A band either side of a ratio of 1 is critical: the under- and
    /// overdamped forms divide by a quantity that vanishes there.
    init(omega: Double, ratio: Double, time: Double) {
        let ratio = ratio.isFinite ? max(0, ratio) : 1
        guard time > 0, omega > 0 else {
            self.init(displacement: 1, displacementVelocity: 0, impulse: 0, impulseVelocity: 1)
            return
        }
        // An instant spring (``Spring/omega``) or infinite time (for any damped
        // spring): arrived, and still.
        guard omega.isFinite, time.isFinite else {
            if !omega.isFinite || ratio > 0 {
                self.init(displacement: 0, displacementVelocity: 0, impulse: 0, impulseVelocity: 0)
            } else {
                self.init(displacement: 1, displacementVelocity: 0, impulse: 0, impulseVelocity: 1)
            }
            return
        }
        if ratio < Self.criticalBand {
            let damped = omega * (1 - ratio * ratio).squareRoot()
            let decay = exp(-ratio * omega * time)
            let (sine, cosine) = (sin(damped * time), cos(damped * time))
            self.init(
                displacement: decay * (cosine + (ratio * omega / damped) * sine),
                displacementVelocity: -decay * (omega * omega / damped) * sine,
                impulse: decay * sine / damped,
                impulseVelocity: decay * (cosine - (ratio * omega / damped) * sine))
        } else if ratio <= 1 / Self.criticalBand {
            let decay = exp(-omega * time)
            self.init(
                displacement: decay * (1 + omega * time),
                displacementVelocity: -decay * omega * omega * time,
                impulse: decay * time,
                impulseVelocity: decay * (1 - omega * time))
        } else {
            let root = omega * (ratio * ratio - 1).squareRoot()
            let slow = -ratio * omega + root
            let fast = -ratio * omega - root
            let (slowDecay, fastDecay) = (exp(slow * time), exp(fast * time))
            let spread = slow - fast
            self.init(
                displacement: (slow * fastDecay - fast * slowDecay) / spread,
                displacementVelocity: slow * fast * (fastDecay - slowDecay) / spread,
                impulse: (slowDecay - fastDecay) / spread,
                impulseVelocity: (slow * slowDecay - fast * fastDecay) / spread)
        }
    }

    private init(
        displacement: Double, displacementVelocity: Double, impulse: Double, impulseVelocity: Double
    ) {
        self.displacement = displacement
        self.displacementVelocity = displacementVelocity
        self.impulse = impulse
        self.impulseVelocity = impulseVelocity
    }

    /// How close to a ratio of 1 counts as critically damped. See
    /// `AnimationCurve`'s spring for why it is a band.
    static let criticalBand = 0.9999
}
