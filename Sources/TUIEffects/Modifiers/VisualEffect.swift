//  🖥️ TUI — A Terminal UI framework for Swift
//  VisualEffect.swift
//
//  `visualEffect(_:)`: effects that change how a view is drawn, computed from
//  where it was laid out, without changing the layout.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// A change to how a view is drawn that leaves the layout alone: the view, the
/// views around it and the views inside it all keep their places.
///
/// Since nothing moves in the layout, an effect can depend on where the view
/// was laid out without going round in circles. Here a row is shifted
/// sideways by how far down the screen it is:
///
/// ```swift
/// var body: some View {
///     ContentRow()
///         .visualEffect { content, geometryProxy in
///             content.offset(x: geometryProxy.frame(in: .global).origin.y)
///         }
/// }
/// ```
///
/// Effects are built, not written: start from the effect you're handed and
/// chain methods such as `.offset(x:y:)` onto it, as above. Don't make a type
/// of your own conform.
///
/// The effects a cell can show are here: `offset` (in whole cells),
/// `opacity`, `blendMode`, and the colour effects `brightness`, `contrast`, `saturation`,
/// `grayscale` and `hueRotation`, each drawing exactly what the `View`
/// modifier of the same name draws. Rotation, scale and arbitrary transforms
/// move a view by less than a cell, and blur and shaders address pixels; none
/// of them is offered, so asking for one fails to compile.
///
/// An effect is ``Animatable``: a change to one under an animated transaction
/// moves through every frame between the two, as a modifier's does — except
/// its offsets where ``EnvironmentValues/accessibilityReduceMotion`` is on:
/// those jump to their end, while its opacity and colours still animate.
public protocol VisualEffect: Sendable, Animatable {
    /// `buffer` — the view as drawn — with this effect applied. Not to be
    /// implemented by hand: effects are made by the modifier functions.
    @MainActor func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer

    /// This effect part-way through an animation, with its motion — every
    /// offset in it — at `target`'s instead, and the rest as it is: what it
    /// draws under reduce motion. Not to be implemented by hand.
    func _holdingMotion(at target: Self) -> Self
}

extension VisualEffect {
    /// An effect with no offset in it holds nothing still.
    public func _holdingMotion(at target: Self) -> Self { self }
}

/// The effect that does nothing, which you chain the effects you want onto.
///
/// On its own it draws the view just as it is.
public struct EmptyVisualEffect: VisualEffect {
    /// Creates the empty effect.
    public init() {}

    /// The data to animate: none.
    public typealias AnimatableData = EmptyAnimatableData

    /// The view, unchanged.
    @MainActor public func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        buffer
    }
}

extension View {
    // Predicted then redrawn when the prediction missed: design study A2.
    /// Draws this view with effects worked out from where, and how big, it was
    /// laid out.
    ///
    /// The closure is handed an empty effect and a geometry proxy, and returns
    /// the empty effect with the effects you want chained on. This one shifts
    /// the view by its own width and height, so it is drawn clear of its own
    /// frame, off the bottom-trailing corner:
    ///
    /// ```swift
    /// ContentView()
    ///     .visualEffect { content, geometryProxy in
    ///         content.offset(geometryProxy.size)
    ///     }
    /// ```
    ///
    /// The proxy describes the view as it was laid out: its ``GeometryProxy/size``
    /// in cells, and its frame in every space — `.global`, a name a view around
    /// it declared, the nearest scroll view's — answered as a `GeometryReader`'s
    /// is: predicted before the effect is drawn, and drawn once more by the
    /// space's owner when the prediction missed. The effect
    /// never moves where the view is in any of them.
    ///
    /// - Parameter effect: Given an empty effect standing in for this view,
    ///   and a `GeometryProxy` describing where it was laid out, returns the
    ///   effects to draw it with.
    /// - Returns: This view, drawn with the effects.
    nonisolated public func visualEffect<Effect: VisualEffect>(
        _ effect: @escaping @MainActor @Sendable (EmptyVisualEffect, GeometryProxy) -> Effect
    ) -> some View {
        _VisualEffectView(content: self, effect: effect)
    }
}

/// Draws its content, then the effect a closure computed from the content's
/// size. See ``View/visualEffect(_:)``.
nonisolated struct _VisualEffectView<Content: View, Effect: VisualEffect>: View {
    let content: Content
    let effect: @MainActor @Sendable (EmptyVisualEffect, GeometryProxy) -> Effect

    @MainActor var body: Never {
        fatalError("_VisualEffectView renders via Renderable")
    }
}

@MainActor extension _VisualEffectView: Renderable, Layoutable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // What the effect asks about the spaces around the view goes through
        // this, and is held to by the spaces' owners, as a reader's is — the
        // effect is built from the answer (`GeometryAsk.Role.reader`).
        // Claimed BEFORE the content renders, for the reason
        // `OnGeometryChangeModifier` claims first: the marker's id is the
        // ordinal of this claim at this identity, and content drawn at the
        // same identity (an `AnyView`, an `if`) that stamps a marker of its
        // own one frame and not the next would move a claim made after it —
        // and with it what was found for this view.
        let ask = context.makeGeometryAsk(role: .reader)
        let buffer = TUIView.renderToBuffer(content, context: context)
        // Observed, as a `GeometryReader`'s closure is: what the closure reads
        // asks for a frame when it is written.
        let proxy = GeometryProxy(width: buffer.width, height: buffer.height, ask: ask)
        let built = RenderObservation.observingBodyClosure(of: Self.self, context: context) { effect(EmptyVisualEffect(), proxy) }
        let applied = animatedEffect(built, owner: Self.self, context: context, isMeasuring: context.isMeasuring)
        var drawn = applied._applied(to: buffer, context: context)
        // An effect that asked another space stamps where the view is laid out
        // — the drawing's own frame, which no effect moves — for that space's
        // owner to find; one that asked only its size stamps nothing.
        if let ask {
            ask.finishRecording(size: buffer.cellSize)
            if context.geometryCoordinator?.register(ask) == true {
                drawn.hitTestRegions.append(.geometryMarker(ask.id))
            }
        }
        return drawn
    }

    /// Effects do not change layout: this measures as its content.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// Owner decision A-D3M-1: under reduce motion the colours and opacity animate
// and the offsets jump to their end.
/// `effect` where its animation has got to: the effect animates as an
/// animatable modifier does, keyed by this place and `owner`, and substituted
/// with where its picture has got to.
///
/// Under reduce motion a change of its offsets alone jumps there and starts
/// nothing (`PartlySpatialAnimatable`); a change of anything else animates, the
/// colours and opacity moving and the offsets at their end at once: one
/// animation runs for the whole chain, and its motion is
/// read from the target. Asked only while the effect is changing.
///
/// - Parameters:
///   - effect: The effect the view asks for now — the animation's target.
///   - owner: The type whose place keys the animation.
///   - context: The context whose transaction animates a change.
///   - isMeasuring: Whether this is a measure, which reads but never starts one.
@MainActor
func animatedEffect<Effect: VisualEffect>(
    _ effect: Effect, owner: Any.Type, context: RenderContext, isMeasuring: Bool
) -> Effect {
    animatedValueHoldingMotion(
        of: _AnimatedEffect(effect: effect), owner: owner, context: context, isMeasuring: isMeasuring
    )?.effect ?? effect
}

/// An effect chain as the animation store sees it: the chain's data, and the
/// part of it that is motion — its offsets (``VisualEffect/_holdingMotion(at:)``).
/// One wrapper for every chain, so an effect added later is covered by its
/// own witness.
private struct _AnimatedEffect<Effect: VisualEffect>: PartlySpatialAnimatable {
    var effect: Effect

    var animatableData: Effect.AnimatableData {
        get { effect.animatableData }
        set { effect.animatableData = newValue }
    }

    func holdingMotion(at target: Self) -> Self {
        Self(effect: effect._holdingMotion(at: target.effect))
    }
}

/// `view` — an effect's `View` modifier around the buffer it applies to —
/// drawn one identity step in, keyed by the effect's own type so two effects
/// of a chain never share an animation-store entry, and with animations
/// disabled: the effect's value is already the one to draw.
@MainActor
private func drawEffect<V: View>(_ view: V, owner: Any.Type, context: RenderContext) -> FrameBuffer {
    var quiet = context.withChildIdentity(erasedType: owner, index: 0)
    quiet.environment.transaction.disablesAnimations = true
    return TUIView.renderToBuffer(view, context: quiet)
}

// MARK: - The effects

extension VisualEffect {
    /// Draws the view `offset.width` columns across and `offset.height` rows
    /// down from where it was laid out.
    ///
    /// - Parameter offset: How far to shift the view, in cells.
    /// - Returns: This effect, then the shift.
    public func offset(_ offset: CellSize) -> some VisualEffect {
        // Held as `View.offset(x:y:)` holds its lengths: `Double(Int.max)` is
        // 2^63, which `Int(_:)` refused where the effect was applied (CONC-3).
        _OffsetEffect(
            base: self, x: Double(offset.width.heldToStatedLength), y: Double(offset.height.heldToStatedLength))
    }

    /// Draws the view `x` columns across and `y` rows down from where it was
    /// laid out.
    ///
    /// - Parameters:
    ///   - x: How many columns to shift the view; negative is leftwards.
    ///   - y: How many rows to shift the view; negative is upwards.
    /// - Returns: This effect, then the shift.
    public func offset(x: Int = 0, y: Int = 0) -> some VisualEffect {
        // Held, as `offset(_:)` explains.
        _OffsetEffect(base: self, x: Double(x.heldToStatedLength), y: Double(y.heldToStatedLength))
    }

    /// Makes the view partly see-through, blending its colours towards what
    /// is behind it.
    ///
    /// Opacities stack by multiplying: half of a view that is already at half
    /// opacity leaves a quarter.
    ///
    /// - Parameter opacity: How much of the view shows, from `0` (none of it)
    ///   to `1` (all of it).
    /// - Returns: This effect, then the fade.
    public func opacity(_ opacity: Double) -> some VisualEffect {
        _OpacityEffect(base: self, opacity: opacity)
    }

    /// Sets the blend mode for compositing the view with overlapping views.
    ///
    /// As ``View/blendMode(_:)``: the view's colours are combined with what is
    /// behind them where it lands.
    ///
    /// - Parameter mode: The blend mode to apply.
    /// - Returns: An effect that applies a blend mode.
    public func blendMode(_ mode: BlendMode) -> some VisualEffect {
        _BlendModeEffect(base: self, mode: mode)
    }

    /// Lightens the view's colours.
    ///
    /// - Parameter amount: How much to lighten them, from `0` (not at all) to
    ///   `1` (all the way to white).
    /// - Returns: This effect, then the lightening.
    public func brightness(_ amount: Double) -> some VisualEffect {
        _ColorVisualEffect(base: self, kind: .brightness, amount: amount)
    }

    /// Pushes the view's colours further apart, or draws them closer
    /// together.
    ///
    /// - Parameter amount: The contrast, with `1` leaving the colours as they
    ///   are. Below `1` they draw together; below `0` they also flip to their
    ///   opposites.
    /// - Returns: This effect, then the contrast change.
    public func contrast(_ amount: Double) -> some VisualEffect {
        _ColorVisualEffect(base: self, kind: .contrast, amount: amount)
    }

    /// Makes the view's colours more vivid, or duller.
    ///
    /// - Parameter amount: The saturation, with `1` leaving the colours as
    ///   they are and `0` turning them grey.
    /// - Returns: This effect, then the saturation change.
    public func saturation(_ amount: Double) -> some VisualEffect {
        _ColorVisualEffect(base: self, kind: .saturation, amount: amount)
    }

    /// Drains colour from the view, towards shades of grey.
    ///
    /// - Parameter amount: How much colour to drain: `0` leaves it all, and
    ///   the nearer to `1`, the greyer the view.
    /// - Returns: This effect, then the draining.
    public func grayscale(_ amount: Double) -> some VisualEffect {
        _ColorVisualEffect(base: self, kind: .grayscale, amount: amount)
    }

    /// Turns every colour in the view round the colour wheel by `angle`, so
    /// reds might become greens, say.
    ///
    /// - Parameter angle: How far round the colour wheel to turn each colour.
    /// - Returns: This effect, then the hue shift.
    public func hueRotation(_ angle: Angle) -> some VisualEffect {
        _ColorVisualEffect(base: self, kind: .hueRotation, amount: angle.degrees)
    }
}

/// An offset after `base`.
struct _OffsetEffect<Base: VisualEffect>: VisualEffect {
    var base: Base
    var x: Double
    var y: Double

    var animatableData: AnimatablePair<Base.AnimatableData, AnimatablePair<Double, Double>> {
        get { AnimatablePair(base.animatableData, AnimatablePair(x, y)) }
        set {
            base.animatableData = newValue.first
            (x, y) = (newValue.second.first, newValue.second.second)
        }
    }

    func _holdingMotion(at target: Self) -> Self {
        Self(base: base._holdingMotion(at: target.base), x: target.x, y: target.y)
    }

    @MainActor func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        let inner = base._applied(to: buffer, context: context)
        // `Int(cells:)` as well as the hold where the effect is made: between
        // two frames the value is the animation's, and a custom curve can
        // overshoot to anything, NaN included.
        let (columns, rows) = (Int(cells: x.rounded()), Int(cells: y.rounded()))
        guard columns != 0 || rows != 0 else { return inner }
        return drawEffect(
            BufferView(buffer: inner).offset(x: columns, y: rows), owner: Self.self, context: context)
    }
}

/// An opacity after `base`.
struct _OpacityEffect<Base: VisualEffect>: VisualEffect {
    var base: Base
    var opacity: Double

    var animatableData: AnimatablePair<Base.AnimatableData, Double> {
        get { AnimatablePair(base.animatableData, opacity) }
        set {
            base.animatableData = newValue.first
            opacity = newValue.second
        }
    }

    func _holdingMotion(at target: Self) -> Self {
        Self(base: base._holdingMotion(at: target.base), opacity: opacity)
    }

    @MainActor func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        drawEffect(
            BufferView(buffer: base._applied(to: buffer, context: context)).opacity(opacity),
            owner: Self.self, context: context)
    }
}

/// A blend mode after `base`.
struct _BlendModeEffect<Base: VisualEffect>: VisualEffect {
    var base: Base
    var mode: BlendMode

    /// A mode does not interpolate: only `base` animates.
    var animatableData: Base.AnimatableData {
        get { base.animatableData }
        set { base.animatableData = newValue }
    }

    func _holdingMotion(at target: Self) -> Self {
        Self(base: base._holdingMotion(at: target.base), mode: mode)
    }

    @MainActor func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        drawEffect(
            BufferView(buffer: base._applied(to: buffer, context: context)).blendMode(mode),
            owner: Self.self, context: context)
    }
}

/// One of the colour effects after `base`, by the arithmetic the `View`
/// modifiers of the same names use.
struct _ColorVisualEffect<Base: VisualEffect>: VisualEffect {
    /// The colour effects a visual effect offers: the `View` modifiers'
    /// arithmetic, less the two SwiftUI does not offer as effects.
    enum Kind: Sendable {
        case brightness, contrast, saturation, grayscale, hueRotation
    }

    var base: Base
    let kind: Kind
    /// The amount, or for a hue rotation its angle in degrees.
    var amount: Double

    var animatableData: AnimatablePair<Base.AnimatableData, Double> {
        get { AnimatablePair(base.animatableData, amount) }
        set {
            base.animatableData = newValue.first
            amount = newValue.second
        }
    }

    func _holdingMotion(at target: Self) -> Self {
        Self(base: base._holdingMotion(at: target.base), kind: kind, amount: amount)
    }

    @MainActor func _applied(to buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        let inner = BufferView(buffer: base._applied(to: buffer, context: context))
        return switch kind {
        case .brightness: drawEffect(inner.brightness(amount), owner: Self.self, context: context)
        case .contrast: drawEffect(inner.contrast(amount), owner: Self.self, context: context)
        case .saturation: drawEffect(inner.saturation(amount), owner: Self.self, context: context)
        case .grayscale: drawEffect(inner.grayscale(amount), owner: Self.self, context: context)
        case .hueRotation:
            drawEffect(inner.hueRotation(.degrees(amount)), owner: Self.self, context: context)
        }
    }
}

// MARK: - Each Member of a Group

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members, so the
/// container round the group still lays out, lists or lays out as form rows
/// each member, this modifier on each.
@MainActor extension _VisualEffectView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _VisualEffectView<V, Effect>(content: view, effect: effect)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _VisualEffectView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _VisualEffectView: GridRowProviding where Content: GridRowProviding {}
