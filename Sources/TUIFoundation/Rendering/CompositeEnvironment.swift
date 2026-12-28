//  🖥️ TUI — A Terminal UI framework for Swift
//  CompositeEnvironment.swift
//
//  What a compositor inside the tree reads from its environment to spend the
//  claims that land in it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIStyling
import TUIView

/// What a compositor inside the tree reads from its environment to spend the
/// claims that land in it: one value, so a compositor passes its environment
/// on whole rather than field by field, and a field added here reaches every
/// composite without another pass over the call sites.
package struct CompositeEnvironment {
    /// Resolves SGR 39, the terminal's own colours and the surface.
    package var palette: any Palette

    /// Whether the claims spent here mix in linear light: the compositor's
    /// ``EnvironmentValues/blendsInLinearLight``, inside a
    /// `drawingGroup(colorMode: .linear)`.
    package var linearLight: Bool

    /// The pictures this app has put in the terminal, so a translucent layer
    /// spent over one draws a copy of it with the layer applied
    /// (`OpacityBlend+Pictures.swift`); `nil` where there are none to know.
    package var images: TerminalImageStore?

    /// Returns the next per-layer ``OpacityRowReuse`` store scoped to the
    /// enclosing composite identity, or `nil` when row reuse is unavailable.
    var nextRowReuse: (() -> OpacityRowReuse?)?

    package init(palette: any Palette, linearLight: Bool, images: TerminalImageStore? = nil) {
        self.palette = palette
        self.linearLight = linearLight
        self.images = images
    }

    /// The compositor's own environment's.
    package init(_ environment: EnvironmentValues) {
        self.init(
            palette: environment.palette, linearLight: environment.blendsInLinearLight,
            images: environment.terminalImageStore)
    }

    /// Returns a copy wired to per-layer row reuse stores kept in
    /// `context.renderCache`'s ``LayerCompositeKeep`` for `ownerType` at
    /// `context.identity` (unchanged when measuring or without a cache).
    @MainActor
    func withRowReuse(context: RenderContext, ownerType: Any.Type) -> Self {
        guard !context.isMeasuring, let cache = context.renderCache else { return self }
        let store = cache.plainMemo.layerComposites
        // A hash, not the identity: two composites whose hashes collide share stores. That costs reuse and
        // nothing else, since a store serves a row only where the row's own line and everything its
        // resolution reads are what it kept (`OpacityRowReuse`). Bounded by
        // `LayerCompositeKeep.maxRowReusesPerSlot` a slot, and a slot no pass asked for is dropped at the next.
        let slot = context.identity.structuralHash ^ ObjectIdentifier(ownerType).hashValue
        var index = 0
        var copy = self
        copy.nextRowReuse = {
            let current = index
            index += 1
            guard let kept = store.rowReuse(at: slot, index: current, make: { OpacityRowReuse() }) else { return nil }
            // Only this function fills the slots, and only with `OpacityRowReuse`: typed `AnyObject` because
            // the keep is in a module below this one. No reuse is right for anything else, and it is said.
            guard let reuse = kept as? OpacityRowReuse else {
                assertionFailure("a layer composite's row-reuse slot holds \(type(of: kept))")
                return nil
            }
            return reuse
        }
        return copy
    }
}
