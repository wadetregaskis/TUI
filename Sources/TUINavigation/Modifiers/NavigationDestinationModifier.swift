//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationDestinationModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - navigationDestination(for:destination:)

extension View {
    /// Associates a destination view with a type of data, for a
    /// ``NavigationStack`` to present when a value of that type is pushed.
    /// Matches SwiftUI's signature exactly.
    ///
    /// ```swift
    /// NavigationStack {
    ///     List(recipes) { recipe in
    ///         NavigationLink(recipe.name, value: recipe)
    ///     }
    ///     .navigationDestination(for: Recipe.self) { recipe in
    ///         RecipeView(recipe: recipe)
    ///     }
    /// }
    /// ```
    ///
    /// Apply this inside the stack — on the root view or anything within it.
    /// The stack finds it as the modifier renders, so a type whose destination
    /// modifier has never been on screen has nothing to show; declaring them on
    /// the root, as above, is what SwiftUI's own documentation recommends and
    /// what keeps every type reachable.
    ///
    /// - Parameters:
    ///   - data: The type of value to present a destination for.
    ///   - destination: A view builder that makes the screen for one value.
    nonisolated public func navigationDestination<D: Hashable, C: View>(
        for data: D.Type,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        NavigationDestinationModifier(content: self, dataType: ObjectIdentifier(data), destination: destination)
    }
}

// MARK: - Modifier

/// Registers `destination` with the enclosing stack's coordinator, and renders
/// its content unchanged.
nonisolated struct NavigationDestinationModifier<Content: View, D: Hashable, C: View>: View {
    let content: Content
    /// The type of value this presents, named as the coordinator files it.
    ///
    /// Not the `D.Type` it arrives as, though that names the same type: the
    /// per-pass memos key no view that holds a metatype. Swift stores one in
    /// no bytes where its type has a single value and as a pointer where it
    /// may have more (a type parameter's, like this), the runtime reports
    /// every one as the pointer, and the value hash cannot tell which layout
    /// it would be reading — so it hashes neither. Held as a metatype, this
    /// modifier went unkeyed, and so did every view holding it: the
    /// navigation stack whose root it sits on, and whatever holds the stack.
    let dataType: ObjectIdentifier
    let destination: (D) -> C

    @MainActor var body: Never {
        fatalError("NavigationDestinationModifier renders via Renderable")
    }
}

@MainActor extension NavigationDestinationModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Register on render passes only — a measure pass would install the
        // same builder a second time within one frame for no gain. The
        // registration deliberately does NOT declare a render side effect: it
        // persists in the coordinator across frames, so a memoized subtree that
        // stops re-registering keeps working. What re-registration buys is
        // freshness — the closure captures whatever the surrounding view held
        // when it ran — and the stack renders its root and its covered screens
        // whenever what they read changes precisely so that stays true while a
        // screen is pushed.
        if !context.isMeasuring, let coordinator = context.environment.navigationCoordinator {
            let build = destination
            // The screen it is declared on: the closest to the root wins. Out
            // of a stack's screens (a collapsed split's columns) every one is
            // at the same place, and the last declared wins, as before.
            let depth = context.environment.navigationScreenDepth ?? 0
            coordinator.register(dataType, depth: depth) { AnyView(build($0)) }
        }
        return TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension NavigationDestinationModifier: Layoutable {
    /// Measures as its content: the registration is the whole of this
    /// modifier's effect, and it contributes no geometry.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension NavigationDestinationModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        NavigationDestinationModifier<V, D, C>(content: view, dataType: dataType, destination: destination)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension NavigationDestinationModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension NavigationDestinationModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension NavigationDestinationModifier: GridRowProviding where Content: GridRowProviding {}
