//  🖥️ TUI — A Terminal UI framework for Swift
//  PreferenceLayerModifier.swift
//
//  `overlayPreferenceValue` and `backgroundPreferenceValue`: a layer built
//  from a preference the base's subtree published, laid in the base's frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// Lays a view built from a preference the base's subtree reduced over, or
/// under, the base — in the base's frame, as `.overlay` and
/// `.background(alignment:content:)` lay theirs.
nonisolated struct PreferenceLayerModifier<Base: View, K: PreferenceKey, Layer: View>: View {
    /// The base content, whose subtree publishes `K`.
    let base: Base

    /// Builds the layer from the subtree's value of `K`.
    let transform: (K.Value) -> Layer

    /// Where the layer goes in the base's frame.
    let alignment: Alignment

    /// Whether the layer goes behind the base rather than over it.
    let isBackground: Bool

    @MainActor var body: Never {
        fatalError("PreferenceLayerModifier renders via Renderable")
    }
}

@MainActor extension PreferenceLayerModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A measure collects no preferences, so there is no value to build the
        // layer from — and the layer cannot move the size, which is the base's.
        guard !context.isMeasuring else {
            return TUIView.renderToBuffer(base, context: context)
        }

        // The base's subtree in a scope of its own, so this reads what IT
        // published; popping merges that into the parent as normal. The layer
        // renders after the pop, so whatever it publishes lands in the parent
        // too — SwiftUI's "the values from both views are combined and made
        // visible to the parent".
        //
        // No memo declaration of its own: a writer in the base already declines
        // every ancestor memo (`PreferenceModifier`), and with none the value is
        // the key's default on every frame, which a cached buffer reproduces.
        let prefs = context.environment.preferenceStorage!
        prefs.push()
        let baseBuffer = TUIView.renderToBuffer(base, context: context)
        let value = prefs.pop()[K.self]

        // The base's size on every axis, which is what the measure promised:
        // with no frame on an axis there is nowhere to lay the layer, and
        // `.overlay`'s escape — drawing it whole — would draw a view the
        // measure never saw.
        guard baseBuffer.width > 0, baseBuffer.height > 0 else { return baseBuffer }
        guard let geometry = context.geometryCoordinator, geometry.hasAnchorSites else {
            return composite(value, over: baseBuffer, context)
        }

        // The anchors the base made are where its markers are, in the base's
        // cells — which are the layer's — before the layer is built: a reader
        // in it resolves them exactly, in this frame (`AnchorLayerScope`).
        // Where the reader itself is in the layer is found once the layer has
        // composited, and a reader that drew from a wrong answer — one not at
        // the layer's own origin, on its first frame — has the layer drawn once
        // more. The base is never drawn again: its anchors came from it.
        let layerContext = LayerComposite.layerContext(context, modifierType: Self.self)
        guard let scope = geometry.anchorLayer(over: baseBuffer, layer: layerContext.identity) else {
            return composite(value, over: baseBuffer, context)
        }
        let checkpoint = RenderWalkCheckpoint(context: layerContext)
        defer { checkpoint.keep() }
        // The layer's space is the base's frame, whose origin is this view's:
        // carried for the layer (started here when nothing above has), so a
        // reader is told where it is in the layer before it is drawn — at the
        // origin for a reader filling the layer, which is exact.
        let carried = context.carryingGeometryOrigin()
        let owner = geometry.enterOwner(
            of: [scope.space], from: context, in: carried, size: baseBuffer.cellSize)
        geometry.enterAnchorLayer(scope)
        var drawn = composite(value, over: baseBuffer, carried)
        geometry.leaveAnchorLayer(scope)
        geometry.leaveOwner(owner)
        guard geometry.resolve([scope.space], in: drawn, size: baseBuffer.cellSize) else { return drawn }
        geometry.noteCorrection(.layer)
        checkpoint.rollBack(context: layerContext)
        geometry.reenterOwner(owner)
        geometry.enterAnchorLayer(scope)
        drawn = composite(value, over: baseBuffer, carried)
        geometry.leaveAnchorLayer(scope)
        geometry.leaveOwner(owner)
        if geometry.resolve([scope.space], in: drawn, size: baseBuffer.cellSize) { geometry.noteResidual() }
        return drawn
    }

    /// The layer built from `value`, laid over (or under) `baseBuffer`.
    private func composite(_ value: K.Value, over baseBuffer: FrameBuffer, _ context: RenderContext) -> FrameBuffer {
        // Observed at the layer's identity, where it is drawn: the transform
        // is the layer's body, deferred until the preference is known, so what
        // it reads asks for a frame as a body's read does.
        let layer = RenderObservation.observingBodyClosure(of: Self.self, context: LayerComposite.layerContext(context, modifierType: Self.self)) {
            transform(value)
        }
        return isBackground
            ? LayerComposite.composite(
                layer, under: baseBuffer, alignment: alignment, context: context, modifierType: Self.self)
            : LayerComposite.composite(
                layer, over: baseBuffer, alignment: alignment, context: context, modifierType: Self.self)
    }
}

@MainActor extension PreferenceLayerModifier: Layoutable {
    /// The base's size: the layer is laid out inside it and cut to it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(base, proposal: proposal, context: context)
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension PreferenceLayerModifier: ContentRewrapping {
    var wrappedContent: Base { base }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        PreferenceLayerModifier<V, K, Layer>(base: view, transform: transform, alignment: alignment, isBackground: isBackground)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension PreferenceLayerModifier: ChildViewProvider where Base: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension PreferenceLayerModifier: GridRowProviding where Base: GridRowProviding {}
