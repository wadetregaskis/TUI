//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollTransitionConfiguration.swift
//
//  `ScrollTransitionPhase` and `ScrollTransitionConfiguration`: where a view
//  is on its way into a scroll view's visible region, and how a scroll
//  transition follows it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Phase

/// Where a view is, for a scroll transition: off one end of the scroll view,
/// in sight, or off the other end.
///
/// A view outside the visible rows (or columns) is in `topLeading` or
/// `bottomTrailing`, after the end it is past, and moves to `identity` as it
/// scrolls into sight. When it counts as in sight, and whether the effect
/// glides there or follows the scrolling, is up to the configuration given to
/// `scrollTransition`.
///
/// Keep `identity` plain: whatever the effect does there stays on the view the
/// whole time it is in sight. Put the change in the other two phases.
@frozen
public enum ScrollTransitionPhase: Hashable, Sendable {
    /// The view is above the visible rows of a vertical scroll view, or
    /// before the visible columns of a horizontal one.
    case topLeading

    /// The view is in sight.
    ///
    /// Draw it as it looks at rest, which is usually just as it is.
    case identity

    /// The view is below the visible rows of a vertical scroll view, or past
    /// the visible columns of a horizontal one.
    case bottomTrailing

    /// Whether this is the `identity` phase.
    public var isIdentity: Bool { self == .identity }

    /// The phase as a number, for scaling an effect by: `-1` for
    /// `topLeading`, `0` for `identity` and `1` for `bottomTrailing`.
    public var value: Double {
        switch self {
        case .topLeading: -1
        case .identity: 0
        case .bottomTrailing: 1
        }
    }
}

// MARK: - Configuration

/// When a scroll transition's effect changes as its view scrolls into and out
/// of sight, and whether it follows the scrolling or glides on its own.
///
/// Distances are cells, where SwiftUI's are points: a view's progress into
/// the viewport is measured in whole rows (or columns), so an interactive
/// transition moves in steps of one row's worth of the way.
public struct ScrollTransitionConfiguration: Sendable {
    /// How the effect follows the view.
    enum Kind: Sendable {
        /// Interpolated with the view's progress, paced by the curve.
        case interactive(UnitCurve)
        /// Switched when the threshold is crossed, and animated there.
        case animated
        /// Never changed: the identity phase throughout.
        case identity
    }

    let kind: Kind

    // Probe: Tools/SwiftUIProbes/Scroll transitions/.
    /// The point at which the view counts as fully visible: `.visible` unless
    /// the configuration says otherwise, and `.visible(0.5)` for an animated
    /// one, as SwiftUI's own defaults are (read from its configurations on
    /// macOS 15, and seen to behave so).
    var visibleThreshold: Threshold = .visible

    /// The animation the effect is moved with, if any.
    var transitionAnimation: Animation?

    /// Switches the effect, with the default animation, once the view is far
    /// enough into sight.
    public static let animated = Self.animated()

    /// Switches the effect, with `animation`, once the view is far enough
    /// into sight.
    ///
    /// The effect doesn't follow the scrolling row by row, as an interactive
    /// configuration's does. The phase stays put until the view crosses the
    /// threshold, then changes all at once, and `animation` carries the effect
    /// to it.
    ///
    /// The threshold is half the view, `.visible(0.5)`, until
    /// ``threshold(_:)`` sets another: SwiftUI's animated configurations start
    /// there, where its interactive ones start at `.visible`.
    ///
    /// - Parameter animation: How the effect moves to its new phase.
    /// - Returns: A configuration that switches phase at the threshold.
    public static func animated(_ animation: Animation = .default) -> Self {
        Self(kind: .animated, visibleThreshold: .visible(0.5), transitionAnimation: animation)
    }

    /// Follows the scrolling: the effect eases from one phase to the next as
    /// the view scrolls into sight.
    public static let interactive = Self.interactive()

    /// Follows the scrolling, paced by `timingCurve`: the effect moves from
    /// one phase to the next as the view scrolls into sight.
    ///
    /// - Parameter timingCurve: How the effect's progress relates to the
    ///   view's. The curve's `0` is the view just out of sight and its `1` the
    ///   view at the threshold; scrolling back out runs it the other way.
    /// - Returns: A configuration that tracks the scroll position.
    public static func interactive(timingCurve: UnitCurve = .easeInOut) -> Self {
        Self(kind: .interactive(timingCurve))
    }

    /// Leaves the view as it is: the effect stays at `identity` wherever the
    /// view is.
    public static let identity = Self(kind: .identity)

    /// Moves the effect with `animation`.
    ///
    /// On an interactive configuration, the effect glides after the scroll
    /// position with `animation` rather than keeping pace, so it trails a
    /// little behind.
    ///
    /// - Parameter animation: How the effect moves.
    /// - Returns: This configuration, with `animation` in place of its own.
    public func animation(_ animation: Animation) -> Self {
        var copy = self
        copy.transitionAnimation = animation
        return copy
    }

    /// Changes how far into sight the view must be to count as wholly in
    /// sight.
    ///
    /// - Parameter threshold: The point the view must reach.
    /// - Returns: This configuration, with `threshold` in place of its own.
    public func threshold(_ threshold: Threshold) -> Self {
        var copy = self
        copy.visibleThreshold = threshold
        return copy
    }
}

// MARK: - Threshold

extension ScrollTransitionConfiguration {
    /// A point on a view's way into a scroll view, from just out of sight to
    /// wholly in it.
    public struct Threshold: Sendable {
        /// The point, as data.
        indirect enum Point: Sendable {
            /// This fraction of the view inside the container, `0...1`.
            case visible(Double)
            /// The view centred in the container.
            case centered
            /// Another point moved this many cells towards the centre.
            case inset(Self, Double)
            /// Two points mixed, `0` the first and `1` the second.
            case interpolated(Self, Self, Double)
        }

        let point: Point

        /// The whole view is in sight.
        public static let visible = Self(point: .visible(1))

        /// The view is just out of sight, touching the scroll view's edge.
        public static let hidden = Self(point: .visible(0))

        /// The view is in the middle of the scroll view.
        public static var centered: Self { Self(point: .centered) }

        /// The given share of the view is in sight: `0` none of it, `1` all of
        /// it.
        ///
        /// An `amount` below `0` counts as `0`, and one above `1` as `1`.
        ///
        /// - Parameter amount: How much of the view is inside the container.
        /// - Returns: The threshold.
        public static func visible(_ amount: Double) -> Self {
            Self(point: .visible(min(1, max(0, amount))))
        }

        /// This threshold, moved `distance` cells further in towards the
        /// middle of the scroll view. A negative `distance` moves it back out
        /// towards the edge.
        ///
        /// - Parameter distance: How much closer to the centre, in cells.
        /// - Returns: The threshold.
        public func inset(by distance: Double) -> Self {
            Self(point: .inset(point, distance))
        }

        /// A threshold part of the way from this one to `other`.
        ///
        /// - Parameters:
        ///   - other: The threshold to head towards.
        ///   - amount: How far to go: `0` is this threshold, `1` is `other`,
        ///     and `0.5` halfway between.
        /// - Returns: The threshold that far along.
        public func interpolated(towards other: Self, amount: Double) -> Self {
            Self(point: .interpolated(point, other.point, amount))
        }
    }
}

extension ScrollTransitionConfiguration.Threshold.Point {
    /// How far the view's leading (or top) edge is from the edge of the
    /// container it comes in at when this point is met: `0` with the view just
    /// outside, `length` with it just wholly inside. Along one axis.
    ///
    /// - Parameters:
    ///   - length: The view's extent along the axis.
    ///   - container: The container's.
    func depth(length: Double, container: Double) -> Double {
        switch self {
        case .visible(let amount):
            // The view inside by `amount` of itself — or of the container, for
            // a view longer than it, which can never be more inside than that.
            return amount * min(length, container)
        case .centered:
            return (container + length) / 2
        case .inset(let base, let distance):
            return base.depth(length: length, container: container) + distance
        case .interpolated(let from, let to, let amount):
            let start = from.depth(length: length, container: container)
            return start + (to.depth(length: length, container: container) - start) * amount
        }
    }
}
