//  🖥️ TUI — A Terminal UI framework for Swift
//  ModifierKeyAlternateModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

// MARK: - modifierKeyAlternate

extension View {
    /// Builds a view to use in place of the modified view when the user
    /// presses the modifier key(s) indicated by the given set.
    ///
    /// ```swift
    /// Button("Go Forward") { forward() }
    ///     .modifierKeyAlternate(.option) {
    ///         Button("Go to Page…") { goToPage() }
    ///     }
    /// ```
    ///
    /// The alternate is drawn while every key in `modifiers` is held, and the
    /// modified view the rest of the time. A view can have several alternates
    /// on different keys; when more than one matches the held keys, the one
    /// on the most keys prevails, wherever it sits in the chain.
    ///
    /// The modified view keeps its `@State` and its lifecycle while the
    /// alternate is drawn — its `onDisappear` does not run, nor its `.task`
    /// restart — and if the focus was in it when the alternate took its
    /// place, the focus goes back to it as the keys are released — unless it
    /// has been moved somewhere else in the meantime.
    ///
    /// ## Where it works
    ///
    /// A terminal reports a modifier key held on its own only under the kitty
    /// keyboard protocol's "report all keys as escape codes" enhancement,
    /// which TUI turns on wherever the terminal answers its query. Read
    /// ``EnvironmentValues/terminalCapabilities``'
    /// ``TerminalCapabilities/Feature/modifierKeys`` to know: where it is not supported
    /// the modified view is always drawn and the alternate never is, so give
    /// whatever the alternate does another route.
    ///
    /// SwiftUI also turns an alternate inside a menu into an alternate menu
    /// item, and gives it the modified view's keyboard shortcut with the
    /// alternate's modifiers added. Here an alternate in a menu replaces the
    /// row while the keys are held, like anywhere else, and takes no shortcut
    /// of its own: write one on it with ``View/keyboardShortcut(_:modifiers:)``.
    ///
    /// - Parameters:
    ///   - modifiers: The modifier keys to associate with the alternate view.
    ///     While all these keys are held, the alternate replaces the modified
    ///     view.
    ///   - alternate: A view builder for the modified view's alternate.
    /// - Returns: A modified view with an alternate view to use while specific
    ///   modifier keys are held down.
    nonisolated public func modifierKeyAlternate<V: View>(
        _ modifiers: EventModifiers, @ViewBuilder _ alternate: () -> V
    ) -> some View {
        ModifierKeyAlternateModifier(content: self, modifiers: modifiers, alternate: alternate())
    }
}

// MARK: - The modifier

/// A view that can say which of the alternates in its chain the held keys
/// match most specifically — so the outermost of several can defer to a more
/// specific one inside it.
@MainActor
protocol ModifierKeyAlternating {
    /// The modifier set of the most specific alternate in this chain that
    /// `held` matches, or `nil` when none does.
    func mostSpecificMatch(held: EventModifiers) -> EventModifiers?
}

/// The view behind ``View/modifierKeyAlternate(_:_:)``.
///
/// Draws the modified view at its own identity and the alternate one level
/// below, so the two never share a state slot.
///
/// While an alternate is drawn the modified view is not, and left at that a
/// tap of the modifier key would cost it its `@State` — a counter reset to
/// zero for one frame of "Go to…" — and its lifecycle: `onDisappear` run and
/// `.task` restarted. So it is walked unseen beside its alternate
/// (``walkHidden(context:)``), and comes back as it was. The focus comes back
/// too: see ``ModifierKeyMonitor`` and its held focus.
nonisolated struct ModifierKeyAlternateModifier<Content: View, Alternate: View>: View, ModifierKeyAlternating {
    let content: Content
    let modifiers: EventModifiers
    let alternate: Alternate

    @MainActor var body: Never {
        fatalError("ModifierKeyAlternateModifier renders via Renderable")
    }

    /// Whether `held` includes every one of this alternate's keys.
    @MainActor private func matches(_ held: EventModifiers) -> Bool {
        !modifiers.isEmpty && held.isSuperset(of: modifiers)
    }

    @MainActor func mostSpecificMatch(held: EventModifiers) -> EventModifiers? {
        let inner = (content as? any ModifierKeyAlternating)?.mostSpecificMatch(held: held)
        guard matches(held) else { return inner }
        guard let inner, inner.rawValue.nonzeroBitCount > modifiers.rawValue.nonzeroBitCount else {
            return modifiers
        }
        return inner
    }

    /// Whether this alternate is the one to draw for `held`: it matches, and
    /// no alternate inside it matches on more keys.
    @MainActor func showsAlternate(held: EventModifiers) -> Bool {
        guard matches(held) else { return false }
        return mostSpecificMatch(held: held) == modifiers
    }

    /// The context the alternate draws in: one level below this view.
    @MainActor private func alternateContext(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: Alternate.self, index: 0)
    }
}

@MainActor extension ModifierKeyAlternateModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let monitor = context.environment.modifierKeyMonitor else {
            return TUIView.renderToBuffer(content, context: context)
        }
        // What is drawn depends on keys that change between frames with no
        // state changing, so no memo may keep it: an unkeyed read, NOT a read
        // of the pulse, which would keep the animation clock ticking, and the
        // whole scene rendering on every tick, for as long as this is on
        // screen. A change of the keys asks for its own frame
        // (`ModifierKeyMonitor.record`, through `noteDrawnFrom` below).
        context.environment.volatileReadTracker?.recordUnkeyedRead()
        if !context.isMeasuring {
            monitor.noteDrawnFrom()
            keepModifiedView(context: context, monitor: monitor)
        }
        guard showsAlternate(held: monitor.current) else {
            return TUIView.renderToBuffer(content, context: context)
        }
        if !context.isMeasuring { walkHidden(context: context) }
        return TUIView.renderToBuffer(alternate, context: alternateContext(context))
    }

    // Decisions-D1K B-D1K-2.
    /// Walks the modified view while its alternate stands in for it, into a
    /// picture nobody sees: its state stays active, and its lifecycle goes on
    /// — an `onDisappear` does not run, nor a `.task` restart, at every tap
    /// of the key. Out of the focus ring and every key
    /// channel, as a backdrop is (`isolatedForBackground()`), and asking for no
    /// frame (`withThrowawayFrameDemand`): the alternate is what is drawn,
    /// and takes the keys.
    ///
    /// The first in a chain to show its alternate walks the rest of the
    /// chain, so an inner alternate renders here too, at this identity, and
    /// answers for its own keys alone — perhaps that none of them is held.
    /// That answer does not undo this one's claim on the focus: see
    /// ``ModifierKeyMonitor/modifiedViewShown(at:focusManager:)``.
    private func walkHidden(context: RenderContext) {
        context.isolatedForBackground().withThrowawayFrameDemand { hidden in
            _ = TUIView.renderToBuffer(content, context: hidden)
        }
    }

    /// Keeps the modified view's state, and its focus, through the frames an
    /// alternate replaces it. Render path only; the claims are per pass.
    ///
    /// Asked of every modifier in a chain that renders. Drawn, every one of
    /// them gives the same answer — whether ANY alternate in the chain shows
    /// — since each asks the chain inside it, and an outer one that shows
    /// draws its alternate rather than the rest. Walked unseen beneath an
    /// outer one that shows (``walkHidden(context:)``), an inner one may
    /// answer that none does, on keys that do not overlap the outer one's;
    /// the monitor keeps the claim an alternate made at this identity in the
    /// same walk. Each step is idempotent, so a chain of two makes the same
    /// claims as one.
    private func keepModifiedView(context: RenderContext, monitor: ModifierKeyMonitor) {
        let focusManager = context.environment.focusManager
        guard mostSpecificMatch(held: monitor.current) != nil else {
            monitor.modifiedViewShown(at: context.identity, focusManager: focusManager)
            return
        }
        let chain = self
        monitor.alternateShown(at: context.identity, focusManager: focusManager) {
            chain.mostSpecificMatch(held: $0) != nil
        }
    }
}

@MainActor extension ModifierKeyAlternateModifier: Layoutable {
    /// Measures whichever of the two it would draw.
    ///
    /// The choice is the same unkeyed read as the render's, and recorded as
    /// one: a size a memoised ancestor kept across frames (`EquatableView`, a
    /// `ForEach` row) would otherwise be the modified view's while the
    /// alternate draws, and a wider alternate would be cut to fit it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let monitor = context.environment.modifierKeyMonitor else {
            return measureChild(content, proposal: proposal, context: context)
        }
        context.environment.volatileReadTracker?.recordUnkeyedRead()
        if showsAlternate(held: monitor.current) {
            return measureChild(alternate, proposal: proposal, context: alternateContext(context))
        }
        return measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension ModifierKeyAlternateModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        ModifierKeyAlternateModifier<V, Alternate>(content: view, modifiers: modifiers, alternate: alternate)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension ModifierKeyAlternateModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension ModifierKeyAlternateModifier: GridRowProviding where Content: GridRowProviding {}
