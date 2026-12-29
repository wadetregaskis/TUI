//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

// Measured: `Tools/SwiftUIProbes/Alignment guides/layout1.out`, case D.
/// Internal modifier that layers an overlay view on top of the base content.
///
/// The overlay is laid out **inside the base's frame**: the base is rendered
/// with the space this modifier was given, the overlay is then offered the size
/// the base came back at, positioned in it by `alignment`, and cut to it. The
/// result is the base's size on both axes — an overlay never resizes what it is
/// laid over, which is the whole difference between `.overlay` and a `ZStack`.
///
/// The exception is an axis the base has no extent on at all: there is no frame
/// to lay the overlay in, so the overlay is drawn whole and is what the
/// modifier measures — a base whose entire payload floats (an `OffsetView`
/// renders no in-flow lines). An `EmptyView` base is not that case but
/// nothing: SwiftUI draws no overlay on one (measured), an `EmptyView` being
/// no view at all to the modifier, as it is no member to a container.
nonisolated package struct OverlayModifier<Base: View, Overlay: View>: View {
    /// The base content.
    let base: Base

    /// The overlay content.
    let overlay: Overlay

    /// The alignment of the overlay within the base bounds.
    let alignment: Alignment

    /// Whether the cells the overlay leaves clear — its padding, a spacer —
    /// blank the base's, for a mark of the framework's own that has to stand
    /// off what it covers. `false` for an app's, as in SwiftUI: the base shows.
    var blanksCover = false

    @MainActor package var body: Never {
        fatalError("OverlayModifier renders via Renderable")
    }
}

// MARK: - In a Form

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// An overlay written on a form row is drawn over the row the form lays out,
/// which keeps its place, as SwiftUI's form keeps it (measured).
@MainActor extension OverlayModifier: FormRowRewrapping {
    package var formRowContent: Base { base }

    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        OverlayModifier<V, Overlay>(base: row, overlay: overlay, alignment: alignment, blanksCover: blanksCover)
    }
}

// MARK: - Seeing Through the Wrapper

// Hunt H-63, measured: `Tools/SwiftUIProbes/Traits through layers and menus (H-63)/traits.out`.
// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// The base's traits are the overlaid view's: a z-index, a tag, a row badge, a
/// layout priority and a spacing preference written on the base reach the
/// container that reads them through `.overlay { }`, as SwiftUI's do
/// (measured). Written on a group, it is put round each member, as SwiftUI's
/// is.
///
/// ``SingleContentWrapper/_keepsContentGeometry`` stays `false`: an overlay
/// answers the guide query itself, with its base's guide
/// (`WrapperGuidePropagation.swift`).
@MainActor extension OverlayModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    package var wrappedContent: Base { base }

    /// Its base is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Equatable Conformance

// Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a package one
// joins the overloads that every `==` in the package's tests is checked against (TC3-API-COST).
extension OverlayModifier: Equatable where Base: Equatable, Overlay: Equatable {}

// MARK: - Renderable

@MainActor extension OverlayModifier: Renderable {
    /// The base at this modifier's identity, then the overlay laid out in its
    /// frame and composited over it — `LayerComposite.composite(_:over:alignment:context:modifierType:)`.
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard Base.self != EmptyView.self else { return FrameBuffer() }
        return LayerComposite.composite(
            overlay, over: TUIView.renderToBuffer(base, context: context), alignment: alignment,
            context: context, modifierType: Self.self, blanksCover: blanksCover)
    }
}

// MARK: - Layoutable

@MainActor extension OverlayModifier: Layoutable {
    // Until 2026-09-20 this answered `max(base, overlay)` on each axis.
    /// The base's size, flexibility and all: the overlay is laid out inside it
    /// and ``renderToBuffer(context:)`` cuts the composite back to it, so the
    /// overlay cannot contribute a cell — see `LayerComposite.size(_:baseSize:proposal:context:modifierType:)`
    /// for the axis the base has no extent on.
    ///
    /// It does not answer `max(base, overlay)` on each axis, which is a
    /// `ZStack`'s rule rather than an overlay's: under that rule a badge wider
    /// than the thing it badges widened the view it was laid on, and with it
    /// every sibling in the enclosing stack.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard Base.self != EmptyView.self else { return ViewSize.fixed(0, 0) }
        return LayerComposite.size(
            overlay, baseSize: measureChild(base, proposal: proposal, context: context),
            proposal: proposal, context: context, modifierType: Self.self)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension OverlayModifier: ChildViewProvider where Base: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension OverlayModifier: GridRowProviding where Base: GridRowProviding {}
