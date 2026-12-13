//  🖥️ TUI — A Terminal UI framework for Swift
//  FillStyle.swift
//
//  How a shape's inside is decided and drawn, and how its outline is traced.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// MARK: - FillStyle

/// A style for rasterizing vector shapes — mirrors SwiftUI's `FillStyle`.
///
/// A shape drawn by the rasterizer covers each cell's halves by some fraction,
/// and that fraction is drawn as alpha: the edge of a circle blends into what
/// is behind it, which is antialiasing on a cell grid. Without antialiasing the
/// fraction is held to whole — a half that is at least half covered is drawn,
/// the rest is not. A shape drawn in box-drawing glyphs (a rectangle's lines)
/// has no fractions to draw either way.
public struct FillStyle: Equatable, Sendable {
    /// Whether a point is inside the shape when a ray from it crosses the
    /// outline an odd number of times — the even-odd rule, which leaves holes
    /// where subpaths overlap. When it is `false`, the non-zero winding rule
    /// decides what is inside.
    public var isEOFilled: Bool

    /// Whether a shape's edges are softened: whether a partly covered half
    /// cell is drawn at its coverage, or held to whole at a half.
    public var isAntialiased: Bool

    /// Makes a fill style. The defaults fill by the non-zero winding rule,
    /// antialiased.
    ///
    /// - Parameters:
    ///   - eoFill: `true` for the even-odd rule; `false` for the non-zero
    ///     winding rule.
    ///   - antialiased: Whether a shape's edges are softened, a half cell drawn
    ///     at the share of it the shape covers.
    public init(eoFill: Bool = false, antialiased: Bool = true) {
        isEOFilled = eoFill
        isAntialiased = antialiased
    }
}

// MARK: - StrokeStyle

// Lengths in a shape's unit: the shapes ruling, refusal review O0.
/// The characteristics of a stroke that traces a path — mirrors SwiftUI's
/// `StrokeStyle`.
///
/// Lengths — the width, the dashes and the phase — are in a shape's unit:
/// columns across, and on the same scale down (``Shape/path(in:)``). So the
/// default `lineWidth: 1` is a line one column wide, half a row tall where it
/// runs along a row: the reading every literal length is given, as
/// `.padding(1)` is one cell.
public struct StrokeStyle: Equatable, Sendable {
    /// How thick the line is, in the shape's unit.
    public var lineWidth: CGFloat

    /// How each open end of the line finishes: flush, rounded or squared off.
    public var lineCap: CGLineCap

    /// How the line turns a corner: mitred, rounded or bevelled.
    public var lineJoin: CGLineJoin

    /// How long a mitred corner may grow before it is bevelled instead: the
    /// length of the mitre over the line's width.
    public var miterLimit: CGFloat

    /// The dash pattern: lengths that take turns being drawn and left out,
    /// starting with a drawn one. Empty draws a solid line.
    public var dash: [CGFloat]

    /// The distance along the dash pattern at which the line begins, so the
    /// dashes can be shifted along it.
    public var dashPhase: CGFloat

    /// Makes a stroke style. The defaults draw a solid line one column wide,
    /// with flush ends and mitred corners.
    ///
    /// - Parameters:
    ///   - lineWidth: How thick the line is, in the shape's unit.
    ///   - lineCap: How each open end of the line finishes.
    ///   - lineJoin: How the line turns a corner.
    ///   - miterLimit: How long a mitred corner may grow, over the line's
    ///     width, before it is bevelled instead.
    ///   - dash: Lengths that take turns being drawn and left out; empty for
    ///     a solid line.
    ///   - dashPhase: The distance along the dash pattern at which the line
    ///     begins.
    public init(
        lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt, lineJoin: CGLineJoin = .miter, miterLimit: CGFloat = 10,
        dash: [CGFloat] = [CGFloat](), dashPhase: CGFloat = 0
    ) {
        self.lineWidth = lineWidth
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.miterLimit = miterLimit
        self.dash = dash
        self.dashPhase = dashPhase
    }
}

extension StrokeStyle: Animatable {
    /// The width, then the miter limit and the dash phase.
    public typealias AnimatableData = AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>

    /// The stroke's continuous lengths: its width, its miter limit and its
    /// dash phase. The dash pattern itself does not animate.
    public var animatableData: AnimatableData {
        get { AnimatablePair(lineWidth, AnimatablePair(miterLimit, dashPhase)) }
        set {
            lineWidth = newValue.first
            miterLimit = newValue.second.first
            dashPhase = newValue.second.second
        }
    }
}
