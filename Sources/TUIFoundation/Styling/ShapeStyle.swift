//  🖥️ TUI — A Terminal UI framework for Swift
//  ShapeStyle.swift
//
//  What a thing is painted with: SwiftUI's protocol, narrowed to the half a
//  terminal can honour. The concrete answer it resolves to is `Paint`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

// MARK: - ShapeStyle

/// How a view's content is painted — SwiftUI's protocol, restricted to the
/// part a terminal can answer.
///
/// Only the modern conformance point is here: ``resolve(in:)`` and its
/// `Resolved` associated type, which have been the public way to write a
/// custom style since macOS 14. SwiftUI's three underscored requirements
/// (`_apply`, `_makeView`) are omitted entirely, because they are over types
/// that exist only inside SwiftUI and nothing outside it can call them.
///
/// ```swift
/// struct Attention: ShapeStyle {
///     func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
///         environment.isEnabled ? Color.palette.accent : Color.palette.foregroundTertiary
///     }
/// }
/// ```
///
/// ## What deliberately does not exist
///
/// `Shader` and the rest of SwiftUI's bitmap styles are absent as **types**,
/// which is what makes a ported shader fail to compile rather than compile and
/// do nothing. The protocol is not what decides that; the types are. A
/// ``Material`` is not one of them: it is a translucent surface.
public protocol ShapeStyle: Sendable {

    /// What this style resolves to. Defaults to `Never` for a style that is
    /// already primitive — a colour, a gradient — exactly as in SwiftUI.
    associatedtype Resolved: ShapeStyle = Never

    /// This style, resolved against the environment it is being drawn in.
    func resolve(in environment: EnvironmentValues) -> Resolved

    /// The concrete paint this style is.
    ///
    /// SwiftUI has no equivalent — it reaches the same answer through the
    /// underscored `_apply` requirements, which are over types that exist only
    /// inside it. A style written the SwiftUI way implements ``resolve(in:)``
    /// and inherits this; a primitive answers it directly.
    func _paint(in environment: EnvironmentValues) -> Paint  // swiftlint:disable:this identifier_name
}

extension ShapeStyle {
    /// Resolve one step, then ask again. Terminates at a primitive style,
    /// which answers directly.
    public func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        resolve(in: environment)._paint(in: environment)
    }
}

extension ShapeStyle where Resolved == Never {
    /// A primitive style resolves to nothing further — the same shape SwiftUI
    /// gives it, and it is never reached, because every primitive answers
    /// `_paint(in:)` directly.
    public func resolve(in environment: EnvironmentValues) -> Never {
        fatalError("\(Self.self) is a primitive style: it must answer _paint(in:) itself")
    }

    /// The floor for a conformance that supplies neither: the environment's own
    /// ink.
    ///
    /// SwiftUI traps here. A terminal app should not die because somebody wrote
    /// an empty conformance, and painting in the colour the text would have had
    /// anyway is the degradation that says least.
    public func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        .color(environment.palette.foreground)
    }
}

extension Never: ShapeStyle {
    public typealias Resolved = Never
    public func _paint(in environment: EnvironmentValues) -> Paint { switch self {} }  // swiftlint:disable:this identifier_name
}

// MARK: - The primitives

/// A colour resolves to ``Color/Resolved`` — its nested type of that name is
/// what satisfies the protocol's, as in SwiftUI — and paints itself without
/// going through it, keeping a palette role a role until the cell.
extension Color: ShapeStyle {
    public func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        .color(resolve(with: environment.palette))
    }
}

/// A bare ``Gradient`` used as a style is a **vertical** linear gradient, top
/// to bottom — measured against SwiftUI, where
/// `Rectangle().fill(Gradient(colors: [.red, .blue]))` is red at the top
/// corners and blue at the bottom ones.
extension Gradient: ShapeStyle {
    public typealias Resolved = Never
    public func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        .gradient(
            GradientPaint(
                resolvingStops(with: environment.palette), .linear(from: .top, to: .bottom)))
    }
}

// MARK: - Modifying a style

extension ShapeStyle {
    /// This style at `opacity`: every colour it resolves to — each stop of a
    /// gradient, not merely its ends — at that fraction of its alpha.
    ///
    /// It multiplies alpha, as SwiftUI's `ShapeStyle.opacity(_:)` does, and
    /// leaves the drawing to sort it out: the fade is composited at the cell,
    /// over whatever is actually behind it, so a faded label over a coloured
    /// panel fades toward the panel, not the page. A semantic colour stays
    /// semantic through it, so `.foregroundStyle(.primary.opacity(0.6))` still
    /// follows the theme.
    ///
    /// ``Color`` has an `opacity(_:)` of its own returning a `Color`, and a
    /// member on the concrete type beats a protocol extension, so
    /// `.red.opacity(0.5)` is that one — as it is in SwiftUI, where `Color`
    /// shadows `ShapeStyle` identically. The two do the same thing: each
    /// stores the alpha and defers.
    ///
    /// - Parameter opacity: How much of the style survives, `0…1`.
    public func opacity(_ opacity: Double) -> some ShapeStyle {
        _OpacityShapeStyle(base: self, opacity: opacity)
    }

    // See `Documentation/Colour and styling/Gradients where a colour is accepted.md` §4.
    // Image paint probe: `Tools/SwiftUIProbes/Image paint/`.
    /// This style resolved over a rectangle of `rect`'s size, whatever the
    /// thing being painted actually measures.
    ///
    /// It fixes the ramp's **scale**, not its **origin**: every leaf still
    /// anchors the ramp at itself, so three stacked rows under a vertical
    /// gradient `.in(_:)` a tall rect all render alike. That matches
    /// SwiftUI's behaviour, not a simplification, and it is why `.in(_:)`
    /// cannot express "one ramp spanning a set of views".
    /// ``View/gradientExtent(_:)`` is the modifier that can, and it wins over
    /// this one because it names an origin as well as a size.
    ///
    /// The rectangle's own origin is therefore unused by a ramp. It is a
    /// `CellRect` for SwiftUI's spelling, and because a caller usually has one
    /// to hand from a ``GeometryProxy``.
    ///
    /// An ``ImagePaint`` reads the other half: its tiles start at the
    /// rectangle's origin, in cells from the top-leading corner of what is
    /// filled, and the rectangle's size changes nothing, matching SwiftUI.
    ///
    /// - Parameter rect: The rectangle to resolve in: a ramp reads its size,
    ///   an image paint its origin.
    public func `in`(_ rect: CellRect) -> some ShapeStyle {
        _FixedExtentShapeStyle(
            base: self, extent: CellSize(width: rect.width, height: rect.height), origin: rect.origin)
    }
}

// The guess `Documentation/Colour and styling/Opacity as composition.md` exists to remove.
/// ``ShapeStyle/opacity(_:)``'s style. Fades its base and hands back what comes
/// back, so it composes with everything — including a gradient, whose every stop
/// is faded rather than only the two the eye lands on.
///
/// This used to `resolve(with: palette).opacity(opacity, over: palette.background)`
/// — mix each colour toward the page's background and answer with a concrete
/// colour. Two things were wrong with that once `Color` could carry an alpha.
///
/// It was a guess: a
/// style faded here is composited at the cell, over whatever is actually behind
/// it, and the palette's background is only that when nothing else is. A faded
/// label over a coloured panel came out mixed toward the page.
///
/// And it made `ShapeStyle.opacity(_:)` and ``Color/opacity(_:)`` two different
/// operations wearing one name — one storing alpha and deferring, the other
/// consuming it against a surface — so which you got depended on whether the
/// value's static type happened to be `Color`.
///
/// Resolving is gone with it. A semantic colour stays semantic through a fade
/// now, so `.foregroundStyle(.primary.opacity(0.6))` still follows the theme.
struct _OpacityShapeStyle<Base: ShapeStyle>: ShapeStyle {
    let base: Base
    let opacity: Double

    typealias Resolved = Never

    func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        base._paint(in: environment).faded(opacity)
    }
}

/// ``ShapeStyle/in(_:)``'s style. A colour has no extent to fix, so this is a
/// ramp's modifier, and an image paint's, that happens to be spelled on every
/// style — as it is in SwiftUI.
struct _FixedExtentShapeStyle<Base: ShapeStyle>: ShapeStyle {
    let base: Base
    /// The size a ramp is resolved over.
    let extent: CellSize
    /// Where an image paint's tiles start.
    let origin: CellPoint

    typealias Resolved = Never

    func _paint(in environment: EnvironmentValues) -> Paint {  // swiftlint:disable:this identifier_name
        base._paint(in: environment).mappingUnshadowed { drawn in
            switch drawn.kind {
            case .color, .shadowed, .blended, .frosted:
                return drawn
            case .image(var source):
                source.tileOrigin = origin
                return .image(source)
            case .gradient(var ramp):
                ramp.extent = extent
                return .gradient(ramp)
            case .mesh(var mesh):
                mesh.extent = extent
                return .mesh(mesh)
            }
        }
    }
}

// MARK: - Erasure

/// A type-erased ``ShapeStyle`` — the idiom for choosing a style at runtime:
///
/// ```swift
/// .foregroundStyle(urgent ? AnyShapeStyle(.red) : AnyShapeStyle(warmGradient))
/// ```
///
/// Erased to the *resolution*, not to a box of the style: what a caller can do
/// with a `ShapeStyle` is ask what it paints, so that is all this keeps.
///
/// The one thing it keeps besides is whether the style it erased raises the
/// prominence of content drawn over it as a background (``SelectionShapeStyle``
/// does), so `.background(isSelected ? AnyShapeStyle(.selection) :
/// AnyShapeStyle(.fill))` raises its content when selected, as SwiftUI's
/// documentation of `ShapeStyle.selection` spells it.
public struct AnyShapeStyle: ShapeStyle {
    public typealias Resolved = Never

    private let resolved: @Sendable (EnvironmentValues) -> Paint

    /// Whether the erased style raises the prominence of what it is behind
    /// (``BackgroundProminenceRaising``).
    private let raises: Bool

    public init<S: ShapeStyle>(_ style: S) {
        resolved = { style._paint(in: $0) }
        raises = (style as? any BackgroundProminenceRaising)?.raisesBackgroundProminence ?? false
    }

    public func _paint(in environment: EnvironmentValues) -> Paint { resolved(environment) }  // swiftlint:disable:this identifier_name
}

/// What it erased says, on and off from one value to the next.
extension AnyShapeStyle: BackgroundProminenceRaising {
    package var raisesBackgroundProminence: Bool { raises }
}
