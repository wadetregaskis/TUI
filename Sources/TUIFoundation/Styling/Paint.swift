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

// Why `Paint` is a concrete `Equatable` type rather than `any ShapeStyle`:
//
// - **The render memo**: `ShapeStyle` carries no `Equatable` refinement, so a
//   third-party style that has none would answer `.incomparable` at
//   `RenderCache.noteAppliedEnvironment` (which unwraps `any P` to the concrete
//   type); the answer would fall through ignored, and the slot would be
//   deadened for good (`previous.isComparable = false`, RenderCache.swift:1079)
//   — never `.changed` again, so the subtree would keep stale ink. A concrete
//   `Equatable` type makes `.incomparable` unreachable by construction, as
//   `ThemeModifier`'s `some Equatable` does by type.
// - **One slot, not two**: a colour and a gradient share
//   `EnvironmentValues.foregroundStyle`, so a leaf reads one dictionary key
//   however it was styled, and an outer gradient with an inner colour has an
//   unambiguous answer instead of two keys and no rule for ordering them.
//
// Why a struct around `Kind` and not that enum itself: an enum's cases are as
// public as the enum, and a new kind of paint would then break every `switch`
// over it in an app. What draws matches `paint.kind`; what makes a paint uses
// the `package` statics below (`.color(_:)`, `.gradient(_:)` …), which read as
// the cases do.
/// A resolved ``ShapeStyle``: the concrete fill or ink a cell is painted with.
///
/// Every ``ShapeStyle`` reduces to a `Paint` before drawing, and `Paint` is
/// what travels through ``EnvironmentValues/foregroundStyle`` and
/// ``EnvironmentValues/backgroundStyle`` so solid colours, gradients, mesh
/// gradients, image paints and shadows share a single environment slot.
///
/// A view that draws its own cells asks a paint for ``solid``, the colour it is
/// when it is one colour, or ``representative``, one colour to stand for it
/// whatever it is.
public struct Paint: Equatable, Sendable {
    /// What this paint is, for whatever draws with it.
    @usableFromInline package var kind: Kind

    @usableFromInline
    package init(kind: Kind) {
        self.kind = kind
    }

    /// Creates the paint that is one colour everywhere.
    ///
    /// - Parameter color: The colour.
    public init(_ color: Color) {
        self.init(kind: .color(color))
    }
}

extension Paint {
    // Not public. How a resolved paint is stored, which changes with each kind of paint. Could be public if custom
    // drawing needs more of a paint than `representative` and `solid`.
    /// The kinds of paint there are.
    @usableFromInline
    package enum Kind: Equatable, Sendable {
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
        indirect case shadowed(Paint, ShadowStyle)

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
        indirect case blended(Paint, BlendMode)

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
        indirect case frosted(Paint, OpacityRegion.Frost)

        /// An ``ImagePaint``: a region of an image, repeated, sampled cell by cell.
        ///
        /// Indirect for a mesh's reason: an image and its region are several
        /// words, and every environment that holds a paint would otherwise carry
        /// the room for them.
        indirect case image(ImagePaintSource)
    }

    /// One colour, everywhere.
    @usableFromInline
    package static func color(_ color: Color) -> Self { Self(kind: .color(color)) }

    // Measured: `Tools/SwiftUIProbes/Small parity items (1228)/smallbits.out`, "gradient".
    /// A ramp, and the geometry that decides where each cell sits along it.
    ///
    /// A ramp of no stops paints nothing, as SwiftUI's does, so it is the
    /// clear colour: asked for a colour it has only the black that
    /// ``Gradient/color(at:)`` answers for arithmetic.
    @usableFromInline
    package static func gradient(_ gradient: GradientPaint) -> Self {
        gradient.gradient.stops.isEmpty ? .color(.clear) : Self(kind: .gradient(gradient))
    }

    /// A ``MeshGradient``.
    @usableFromInline
    package static func mesh(_ mesh: MeshPaint) -> Self { Self(kind: .mesh(mesh)) }

    /// `base`, drawn with a shadow.
    @usableFromInline
    package static func shadowed(_ base: Self, _ shadow: ShadowStyle) -> Self { Self(kind: .shadowed(base, shadow)) }

    /// `base`, drawn with a blend mode.
    @usableFromInline
    package static func blended(_ base: Self, _ mode: BlendMode) -> Self { Self(kind: .blended(base, mode)) }

    /// `base`, drawn over a frosted field.
    @usableFromInline
    package static func frosted(_ base: Self, _ frost: OpacityRegion.Frost) -> Self {
        Self(kind: .frosted(base, frost))
    }

    /// An ``ImagePaint``'s source.
    @usableFromInline
    package static func image(_ source: ImagePaintSource) -> Self { Self(kind: .image(source)) }
}

extension Paint {
    /// The one colour this paint is, where a gradient cannot go.
    ///
    /// A gradient is accepted where a colour is PAINTED and collapses where a
    /// colour is DERIVED FROM — contrast floors, the button styles' face /
    /// border / label chain, the scrollbar's separation rules. A gradient
    /// answers its middle colour.
    public var representative: Color {
        switch kind {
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
        switch kind {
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
    @usableFromInline package var isOpaqueThroughout: Bool {
        switch kind {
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
        switch kind {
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

// Not public. How a resolved paint is stored, which changes with each kind of paint. Could be public if custom
// drawing needs more of a paint than `representative` and `solid`.
/// A ``Gradient`` and the geometry it is drawn with — everything the renderer
/// needs to answer "what colour is this cell?".
///
/// The two halves are separate because they vary independently: the same stops
/// are drawn as a bar, a ring or a wheel, and the same geometry is reused with
/// different stops. A struct rather than more enum payload so that a knob
/// affecting all four geometries — ``ShapeStyle/in(_:)``'s fixed extent, say —
/// is one field rather than four more associated values.
@usableFromInline
package struct GradientPaint: Equatable, Sendable {
    /// The stops.
    @usableFromInline package var gradient: Gradient

    /// Where each cell sits along them.
    @usableFromInline package var geometry: GradientGeometry

    /// The size to resolve over, from ``ShapeStyle/in(_:)`` — overriding both
    /// what is being painted and any ``View/gradientExtent(_:)`` around it.
    ///
    /// `nil`, the default, is "whatever this is being painted on", which is
    /// SwiftUI's per-leaf rule.
    @usableFromInline package var extent: CellSize?

    /// Creates a paint from stops and a geometry.
    @usableFromInline
    package init(_ gradient: Gradient, _ geometry: GradientGeometry, extent: CellSize? = nil) {
        self.gradient = gradient
        self.geometry = geometry
        self.extent = extent
    }
}

// MARK: - The geometry

// The measurements: `Documentation/Colour and styling/Gradients where a colour is accepted.md` §3
// (verified against SwiftUI's `ImageRenderer`).
/// Where a cell sits along a ramp — the one question the four gradient types
/// answer differently.
///
/// Each case is exactly the parameters of its ``ShapeStyle``, so
/// ``LinearGradient``, ``RadialGradient``, ``EllipticalGradient`` and
/// ``AngularGradient`` are thin: they carry SwiftUI's spelling, and this
/// carries the meaning.
///
/// ## Geometry rules
///
/// - **`t` clamps at both ends.** Inside ``radial(center:startRadius:endRadius:)``'s
///   start radius every cell is the first stop, and past its end radius every
///   cell is the last. The ramp does not repeat.
/// - **An angle of 0 points at the trailing edge**, and increases *clockwise*
///   on screen, because y grows downward.
/// - **Outside an angular sweep, a cell takes the nearer of the two ends** —
///   not a wrap back through the ramp. A `0°…180°` sweep is blue from 180°
///   round to 270° and then switches to red, matching SwiftUI.
@usableFromInline
package enum GradientGeometry: Equatable, Sendable {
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
