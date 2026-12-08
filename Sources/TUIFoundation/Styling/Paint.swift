//  🖥️ TUI — A Terminal UI framework for Swift
//  Paint.swift
//
//  A style, resolved: the concrete thing a cell is painted with, and the four
//  answers to "given a cell, what is t?".
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

// MARK: - Paint

/// A style, resolved: the concrete thing a cell is painted with.
///
/// Every ``ShapeStyle`` reduces to one of these before anything is drawn, and
/// this — not the style — is what travels in the environment. That is
/// deliberate and load-bearing in two ways:
///
/// - **The render memo**, and for a stronger reason than the one written here
///   until now. That reason was wrong three times over. An existential does not
///   "answer no" to `value is any Equatable`: converting `any P` to the `Any`
///   that `RenderCache.noteAppliedEnvironment` takes unwraps it to the CONCRETE
///   type, so an `any ShapeStyle` holding a `Color` answers yes perfectly well
///   — the same measurement `TintModifier` records for `any Palette`.
///   `noteAppliedEnvironment` does not set `hasUncomparableEnvironmentValue`
///   either; it only RETURNS `.incomparable`, and the only writes of that flag
///   are `EnvironmentModifier`'s (Environment.swift:47 and :140). And this slot
///   is not published through that modifier: `_StyleEnvironmentView` is, and it
///   matches `.changed` alone, so nothing there refuses a memo store.
///
///   What is true is worse, which is why the enum stays. `ShapeStyle` carries
///   no `Equatable` refinement, so a third-party style that has none would
///   answer `.incomparable` at that site; the answer would fall through
///   ignored, and the slot would be DEADENED for good (`previous.isComparable
///   = false`, RenderCache.swift:1079) — never `.changed` again, so the subtree
///   keeps the ink it was painted with. Wrong pixels, not lost memoization. A
///   concrete `Equatable` enum makes `.incomparable` unreachable by
///   construction, as `ThemeModifier`'s `some Equatable` does by type.
/// - **One slot, not two.** A colour and a gradient share
///   ``EnvironmentValues/foregroundStyle``, so a leaf reads one dictionary key
///   however it was styled, and an outer gradient with an inner colour has an
///   unambiguous answer instead of two keys and no rule for ordering them.
public enum Paint: Equatable, Sendable {
    /// One colour, everywhere.
    case color(Color)

    /// A ramp, and the geometry that decides where each cell sits along it.
    case gradient(GradientPaint)

    /// A ``MeshGradient``: a grid of positioned colours, drawn as patches.
    ///
    /// Indirect so the enum stays the size its other two cases make it: a mesh
    /// is two arrays and a handful of flags, and every environment that holds a
    /// paint would otherwise carry the room for one.
    indirect case mesh(MeshPaint)

    /// A paint drawn with a shadow: ``ShapeStyle/shadow(_:)-method``'s.
    ///
    /// The first paint is what is drawn, and may itself be shadowed: each
    /// shadow is cast from what that paint draws, independently of the others,
    /// as SwiftUI casts them (``unshadowed``, ``shadows``). Whatever draws with
    /// a paint casts its shadows from the cells it painted with it, through
    /// `FrameBuffer.castingShadows(of:context:owner:)`; whatever only derives a
    /// colour from one — a contrast floor, a hover lift — reads through the
    /// shadow as it reads through a ramp (``representative``, ``solid``).
    ///
    /// Indirect for a mesh's reason: a shadow is a handful of words, and every
    /// environment that holds a paint would otherwise carry the room for one.
    indirect case shadowed(Self, ShadowStyle)

    /// A paint drawn with a blend mode: ``ShapeStyle/blendMode(_:)``'s.
    ///
    /// Carried as a shadow is: what is drawn is the first paint, and whatever
    /// draws with it marks the cells it painted with the mode, through
    /// `FrameBuffer.castingShadows(of:context:owner:)` — a `.background` as its
    /// field's claim — so they are combined with what is behind where they land
    /// (``View/blendMode(_:)``). A colour derived from the paint reads through it
    /// (``representative``, ``solid``).
    ///
    /// Indirect for a mesh's reason.
    indirect case blended(Self, BlendMode)

    // The frost is the owner's ruling O5-FROSTED (b).
    /// A material's paint: what is drawn is the first paint, and what is behind
    /// the cells it is drawn on is frosted as the second says — its glyphs
    /// dropped and, where the frost averages, each cell its neighbourhood's
    /// average colour — as a material blurs what is behind it.
    ///
    /// Carried as a blend mode is: whatever draws with the paint marks the
    /// translucent field it painted (`OpacityRegion.frost`), and the frost is
    /// made where what is behind is known, as the claim is resolved. A colour
    /// derived from the paint reads through it.
    ///
    /// Indirect for a mesh's reason.
    indirect case frosted(Self, OpacityRegion.Frost)

    /// An ``ImagePaint``: a region of an image, repeated, sampled cell by cell.
    ///
    /// Indirect for a mesh's reason: an image and its region are several
    /// words, and every environment that holds a paint would otherwise carry
    /// the room for them.
    indirect case image(ImagePaintSource)
}

extension Paint {
    /// The one colour this paint is, where a gradient cannot go.
    ///
    /// A gradient is accepted where a colour is PAINTED and collapses where a
    /// colour is DERIVED FROM — contrast floors, the button styles' face /
    /// border / label chain, the scrollbar's separation rules. See
    /// ``Gradient/representative``.
    public var representative: Color {
        switch self {
        case .color(let colour): colour
        case .gradient(let paint): paint.gradient.representative
        case .mesh(let mesh): mesh.representative
        case .shadowed(let base, _): base.representative
        case .blended(let base, _): base.representative
        case .frosted(let base, _): base.representative
        case .image(let source): source.representative
        }
    }

    /// Whether this paint is a single colour — the fast path everything that
    /// does not yet handle a ramp takes.
    ///
    /// A shadowed colour is that colour: the shadow is cast by whatever draws
    /// it, and is not a second colour of the paint's.
    public var solid: Color? {
        switch self {
        case .color(let colour): colour
        case .shadowed(let base, _): base.solid
        case .blended(let base, _): base.solid
        case .frosted(let base, _): base.solid
        case .gradient, .mesh, .image: nil
        }
    }

    /// Whether nothing in this paint carries alpha.
    ///
    /// Asked of the STOPS rather than of a sampled ramp, because it gates whether
    /// a path that cannot express alpha at all may be taken — a terminal picture,
    /// which has no alpha channel here — and that decision comes before any
    /// sampling. A stop's alpha survives interpolation (`Color.lerp` treats it as
    /// a fourth channel), so opaque stops cannot produce a translucent ramp.
    public var isOpaqueThroughout: Bool {
        switch self {
        case .color(let colour): colour.isOpaque
        case .gradient(let paint): paint.gradient.isOpaqueThroughout
        case .mesh(let mesh): mesh.isOpaqueThroughout
        case .shadowed(let base, _): base.isOpaqueThroughout
        case .blended(let base, _): base.isOpaqueThroughout
        case .frosted(let base, _): base.isOpaqueThroughout
        case .image(let source): source.opacity >= 1 && source.pixels?.isOpaque == true
        }
    }

    /// This paint at `opacity`: the colour, or every stop of a ramp, with its
    /// alpha scaled — composited at the cell, as ``ShapeStyle/opacity(_:)``
    /// is.
    func faded(_ opacity: Double) -> Paint {
        switch self {
        case .color(let colour):
            return .color(colour.opacity(opacity))
        case .gradient(var ramp):
            // The stops, not the gradient — see the twin in `PaintAnimation`:
            // replacing the whole value drops whatever else it carries, which
            // is how a faded perceptual ramp would come back `.device`.
            ramp.gradient.stops = ramp.gradient.stops.map {
                Gradient.Stop(color: $0.color.opacity(opacity), location: $0.location)
            }
            return .gradient(ramp)
        case .mesh(var mesh):
            // Every vertex and the background — the fill is part of the paint.
            mesh.colors = mesh.colors.map { $0.opacity(opacity) }
            mesh.background = mesh.background.opacity(opacity)
            return .mesh(mesh)
        case .shadowed(let base, let shadow):
            // The paint, not its shadow: a shadow is cast at the strength of
            // what casts it (`castingStrength`), so fading the shadow as well
            // would fade it twice — and SwiftUI draws `.red.shadow(s).opacity(½)`
            // and `.red.opacity(½).shadow(s)` alike, both shadows at half.
            return .shadowed(base.faded(opacity), shadow)
        case .blended(let base, let mode):
            // A translucent source under a mode is half a blend, as macOS draws one.
            return .blended(base.faded(opacity), mode)
        case .frosted(let base, let frost):
            return .frosted(base.faded(opacity), frost)
        case .image(var source):
            source.opacity *= min(1, max(0, opacity.isNaN ? 0 : opacity))
            return .image(source)
        }
    }
}

// MARK: - A ramp with a shape

/// A ``Gradient`` and the geometry it is drawn with — everything the renderer
/// needs to answer "what colour is this cell?".
///
/// The two halves are separate because they vary independently: the same stops
/// are drawn as a bar, a ring or a wheel, and the same geometry is reused with
/// different stops. A struct rather than more enum payload so that a knob
/// affecting all four geometries — ``ShapeStyle/in(_:)``'s fixed extent, say —
/// is one field rather than four more associated values.
public struct GradientPaint: Equatable, Sendable {
    /// The stops.
    public var gradient: Gradient

    /// Where each cell sits along them.
    public var geometry: GradientGeometry

    /// The size to resolve over, from ``ShapeStyle/in(_:)`` — overriding both
    /// what is being painted and any ``View/gradientExtent(_:)`` around it.
    ///
    /// `nil`, the default, is "whatever this is being painted on", which is
    /// SwiftUI's per-leaf rule.
    public var extent: CellSize?

    /// Creates a paint from stops and a geometry.
    public init(_ gradient: Gradient, _ geometry: GradientGeometry, extent: CellSize? = nil) {
        self.gradient = gradient
        self.geometry = geometry
        self.extent = extent
    }
}

// MARK: - The geometry

// The measurements: `Documentation/Colour and styling/Gradients where a colour is accepted.md` §3.
/// Where a cell sits along a ramp — the one question the four gradient types
/// answer differently.
///
/// Each case is exactly the parameters of its ``ShapeStyle``, so
/// ``LinearGradient``, ``RadialGradient``, ``EllipticalGradient`` and
/// ``AngularGradient`` are thin: they carry SwiftUI's spelling, and this
/// carries the meaning.
///
/// ## Measured against SwiftUI, not guessed
///
/// Every rule here — and the two deviations — came off pixels rendered by
/// `ImageRenderer`. The ones nobody guesses right:
///
/// - **`t` clamps at both ends.** Inside ``radial(center:startRadius:endRadius:)``'s
///   start radius every cell is the first stop, and past its end radius every
///   cell is the last. The ramp does not repeat.
/// - **An angle of 0 points at the trailing edge**, and increases *clockwise*
///   on screen, because y grows downward.
/// - **Outside an angular sweep, a cell takes the nearer of the two ends** —
///   not a wrap back through the ramp. A `0°…180°` sweep is blue from 180°
///   round to 270° and then abruptly red again, which is the seam SwiftUI
///   draws.
public enum GradientGeometry: Equatable, Sendable {
    /// A ramp along the line from `from` to `to`, in the unit space of
    /// whatever is being painted.
    case linear(from: UnitPoint, to: UnitPoint)

    /// A ramp outward from `center`, between two radii **in cells**.
    ///
    /// SwiftUI's radii are lengths, which on a square pixel grid makes a
    /// circle. Terminal cells are about twice as tall as they are wide, so a
    /// radius of *n* cells vertically and *n* cells horizontally would draw an
    /// ellipse twice as tall as it is wide. The radius is therefore measured
    /// **along the horizontal axis**, and the vertical extent derived through
    /// ``EnvironmentValues/imageCellAspect`` — so a circle looks like one.
    /// Use ``elliptical(center:startRadiusFraction:endRadiusFraction:)`` when
    /// what is wanted is the shape of the box rather than a circle.
    case radial(center: UnitPoint, startRadius: Int, endRadius: Int)

    /// A ramp outward from `center`, between two radii given as fractions of
    /// the painted rectangle — an ellipse that follows the box's own shape.
    ///
    /// The fractions are of the width horizontally and of the height
    /// vertically, so the default `0 … 0.5` reaches the last stop exactly at
    /// the middle of each edge, whatever shape the box is. No cell-aspect
    /// correction: the box's proportions are the point.
    case elliptical(center: UnitPoint, startRadiusFraction: Double, endRadiusFraction: Double)

    /// A ramp swept around `center` from `startAngle` to `endAngle`.
    ///
    /// Angles are aspect-corrected like ``radial(center:startRadius:endRadius:)``,
    /// so 45° is the diagonal it looks like rather than the one the cell grid
    /// would make of it.
    case angular(center: UnitPoint, startAngle: Angle, endAngle: Angle)
}
