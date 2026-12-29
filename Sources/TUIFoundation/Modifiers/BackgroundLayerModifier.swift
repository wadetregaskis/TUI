//  🖥️ TUI — A Terminal UI framework for Swift
//  BackgroundLayerModifier.swift
//
//  `background(alignment:content:)`: views layered behind a view, in its
//  frame — `.overlay`'s mirror.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Layers a view behind the base content, laid out in the base's frame.
///
/// The base dominates layout exactly as under `.overlay`: the background is
/// offered the size the base came back at, placed in it by `alignment`, and cut
/// to it, and the result is the base's size. See
/// ``LayerComposite/composite(_:under:alignment:context:modifierType:)`` for what "behind"
/// means in a cell grid.
nonisolated struct BackgroundLayerModifier<Base: View, Background: View>: View {
    /// The base content.
    let base: Base

    /// The view drawn behind it.
    let background: Background

    /// The alignment of the background within the base's bounds.
    let alignment: Alignment

    @MainActor var body: Never {
        fatalError("BackgroundLayerModifier renders via Renderable")
    }
}

@MainActor extension BackgroundLayerModifier: Renderable {
    /// Nothing on an `EmptyView`, as under `.overlay` (``OverlayModifier``).
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard Base.self != EmptyView.self else { return FrameBuffer() }
        return LayerComposite.composite(
            background, under: TUIView.renderToBuffer(base, context: context), alignment: alignment,
            context: context, modifierType: Self.self)
    }
}

@MainActor extension BackgroundLayerModifier: Layoutable {
    /// The base's size, as ``OverlayModifier``'s is.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard Base.self != EmptyView.self else { return ViewSize.fixed(0, 0) }
        return LayerComposite.size(
            background, baseSize: measureChild(base, proposal: proposal, context: context),
            proposal: proposal, context: context, modifierType: Self.self)
    }
}

extension View {
    /// Draws the views you build behind this one.
    ///
    /// ```swift
    /// Text("Hello")
    ///     .padding(.horizontal, 1)
    ///     .background(alignment: .leading) {
    ///         Color.blue.frame(width: progress)
    ///     }
    /// ```
    ///
    /// This view dominates layout: the background is offered this view's size,
    /// placed in it by `alignment`, and cut to it. Every cell this view leaves
    /// without a background colour of its own shows the background's — a
    /// translucent one included, composited. A cell holds one glyph, so this
    /// view's letters hide the background's, and the background's show
    /// everywhere this view draws nothing: its padding, the room a frame gives
    /// it, a `Spacer` and the gaps between words. SwiftUI lets a background
    /// larger than the view draw outside it; a terminal buffer has no outside,
    /// so it is cut, as `.overlay`'s is.
    ///
    /// - Parameters:
    ///   - alignment: Where the background goes in this view's frame. Default
    ///     `.center`.
    ///   - content: The views to draw behind this view.
    /// - Returns: A view with the background behind it.
    nonisolated public func background<V: View>(
        alignment: Alignment = .center, @ViewBuilder content: () -> V
    ) -> some View {
        BackgroundLayerModifier(base: self, background: content(), alignment: alignment)
    }
}

// Measured: `Tools/SwiftUIProbes/Traits through layers and menus (H-63)/traits.out`. The layout
// priority the hunt sourced first: `Tools/SwiftUIProbes/Layout priority/priority.out`,
// `after-background`.
/// The base's traits are the view's, through `.background { }` as through
/// `.overlay { }` (``OverlayModifier``'s conformance says why; measured).
@MainActor extension BackgroundLayerModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Base { base }

    /// Its base is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// A background written on a form row goes behind the row the form lays out,
/// which keeps its place, as SwiftUI's does (measured).
@MainActor extension BackgroundLayerModifier: FormRowRewrapping {
    var formRowContent: Base { base }

    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        BackgroundLayerModifier<V, Background>(base: row, background: background, alignment: alignment)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension BackgroundLayerModifier: ChildViewProvider where Base: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension BackgroundLayerModifier: GridRowProviding where Base: GridRowProviding {}
