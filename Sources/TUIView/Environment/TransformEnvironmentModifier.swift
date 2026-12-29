//  🖥️ TUI — A Terminal UI framework for Swift
//  TransformEnvironmentModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIStyling

// MARK: - Transform Environment Modifier

/// A modifier that CHANGES an environment value rather than replacing it.
///
/// The difference from ``EnvironmentModifier`` is entirely one of timing: a set
/// value is known when the view is built, a transformed one cannot be, because
/// it is a function of whatever the enclosing environment happens to hold when
/// this subtree renders. So the value is computed here, at render time —
/// read, transformed and written back through ONE projection of the key path —
/// and noted for the render cache by the same function `EnvironmentModifier`
/// notes with, so the cache is kept honest about it in one place.
///
/// Done inline rather than by rendering an `EnvironmentModifier` as a child:
/// no extra node in the identity path, no second dispatch. Nor by building one
/// and calling its methods, which is what this did: that copied the content
/// into a new modifier on every visit, and read the value through the key
/// path and then wrote it through it again — two projections, the second
/// re-reading the value before its write — where one does both.
nonisolated package struct TransformEnvironmentModifier<Content: View, V>: View {
    // The two word-sized fields, then the content last, so nothing follows it
    // whatever its size: the content first left seven undefined bytes before
    // the key path over a scroll view (`ContainerLayoutPaddingTests`), which
    // the per-pass memos' value hash read then and must skip now.

    /// The key path to transform.
    package let keyPath: WritableKeyPath<EnvironmentValues, V>

    /// The transformation to apply to the inherited value.
    package let transform: (inout V) -> Void

    /// The content view.
    package let content: Content

    /// Creates a new transforming environment modifier.
    package init(
        content: Content,
        keyPath: WritableKeyPath<EnvironmentValues, V>,
        transform: @escaping (inout V) -> Void
    ) {
        self.content = content
        self.keyPath = keyPath
        self.transform = transform
    }

    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor package var body: some View {
        content
    }

    /// The context the content is drawn and measured in: `context` with the
    /// transform applied — exactly what an ``EnvironmentModifier`` injecting
    /// the transformed value makes of it.
    ///
    /// Run on both walks, and it must produce the same value on each or the
    /// measured size would describe a different environment than the drawn one.
    /// It does, because the only inputs are the inherited value and the
    /// caller's closure.
    ///
    /// The value is written into the copy before it is noted, where an
    /// `EnvironmentModifier` notes first and writes after. The order cannot be
    /// seen: the note reads only `context` — the environment above — never
    /// the copy, and the key path's setter writes only the copy.
    ///
    /// A key path that reaches through a class — `\.model.count`, with the
    /// model an object in the environment — is copied out and written back
    /// instead. Through ONE access, the access to the object's property would
    /// be held across the caller's closure, and a closure that reads that same
    /// property (`{ $0 = model.count + 1 }`) would trap for exclusivity.
    @MainActor package func transformed(_ context: RenderContext) -> RenderContext {
        var environment = context.environment
        let value: V
        if keyPath is ReferenceWritableKeyPath<EnvironmentValues, V> {
            var copy = environment[keyPath: keyPath]
            transform(&copy)
            environment[keyPath: keyPath] = copy
            value = copy
        } else {
            value = applying(transform, to: &environment[keyPath: keyPath])
        }
        switch noteEnvironmentChange(value, at: keyPath, context: context) {
        case .comparable: break
        case .uncomparable: environment.hasUncomparableEnvironmentValue = true
        case .handler(let latest): environment[keyPath: keyPath] = latest
        }
        // Derived from `context.environment`, as `EnvironmentModifier`'s is.
        var modified = context.withDerivedEnvironment(environment)
        modified.environmentApplicationDepth += 1
        return modified
    }
}

/// `transform` applied to `value` in place, and the value it leaves.
///
/// What lets ``TransformEnvironmentModifier`` read, transform and write back
/// through ONE access to `&environment[keyPath:]` and still have the value
/// to note: the copy is taken inside that access.
private func applying<V>(_ transform: (inout V) -> Void, to value: inout V) -> V {
    transform(&value)
    return value
}

@MainActor extension TransformEnvironmentModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: transformed(context))
    }
}

@MainActor extension TransformEnvironmentModifier: Layoutable {
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: transformed(context))
    }
}

// MARK: - Uncomparable Environment Values

extension EnvironmentValues {
    private struct DeclinesFocusKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether `.focusable(false)` above took this subtree out of focus, so
    /// nothing in it can ever hold the focus and nothing needs room to show it:
    /// a plain button here keeps no cells for the focus bullet it would never
    /// draw, and is its label alone, as SwiftUI's is.
    ///
    /// Not ``isFocusSuppressed``, which `.hidden()` sets too: a hidden view
    /// keeps the shape it has when shown, or hiding it would move the layout.
    /// Set in the measure as well as the render, so the two agree.
    package var declinesFocus: Bool {
        get { self[DeclinesFocusKey.self] }
        set { self[DeclinesFocusKey.self] = newValue }
    }
}

extension EnvironmentValues {
    private struct KeepsHiddenStateKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether the state of a branch a conditional turns away from is kept
    /// rather than dropped — set by `View.keepsStateWhileHidden(_:)` for its
    /// content, and read by ``ConditionalView``, which otherwise drops the
    /// branch it left the moment it flips, as SwiftUI gives a view inserted
    /// again fresh state.
    package var keepsHiddenState: Bool {
        get { self[KeepsHiddenStateKey.self] }
        set { self[KeepsHiddenStateKey.self] = newValue }
    }
}

extension EnvironmentValues {
    private struct FocusSuppressedKey: EnvironmentKey {
        static let defaultValue = false
    }

    // Module split step A3.
    /// Whether a control rendered here should stay OUT of the focus ring while
    /// everything else about it goes on working.
    ///
    /// Set by `View.hidden()`. A hidden view is not somewhere Tab can land — it
    /// has no picture to land on — but it is otherwise alive: its `@State`
    /// persists, its `.onAppear` fires, its `.keyboardShortcut` still works (a
    /// hidden button holding a shortcut is a real SwiftUI idiom), and a
    /// `.sheet` it presents still presents.
    ///
    /// This is why `.hidden()` cannot use `isolatedForBackground()`, which
    /// swaps the focus manager wholesale: a presentation's own section
    /// registration and `grabInput` would go to the throwaway too, and the
    /// sheet would draw with nothing able to reach it. The flag separates the
    /// two — individual controls consult it, SECTIONS ignore it — which is the
    /// distinction "hidden" needs and "inert" (`View.dimmed()`) deliberately
    /// does not.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// in TUI reads it.
    @usableFromInline
    package var isFocusSuppressed: Bool {
        get { self[FocusSuppressedKey.self] }
        set { self[FocusSuppressedKey.self] = newValue }
    }
}

extension EnvironmentValues {
    private struct UncomparableEnvironmentKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether some ancestor injected an environment value that nothing can
    /// compare: not `Equatable`, and not an object or an `Optional`'s `nil`,
    /// which compare as an environment stamp compares them.
    ///
    /// Change detection at the modifier is what lets the render cache key stay
    /// free of the environment (see `EnvironmentModifier.noteEnvironmentChange`),
    /// and it needs a comparison. A value that cannot be compared could change
    /// under a memoised subtree with nothing to notice, so subtrees below one
    /// decline to cache — losing memoisation there, rather than serving pixels
    /// rendered under a value that has since changed.
    @usableFromInline package var hasUncomparableEnvironmentValue: Bool {
        get { self[UncomparableEnvironmentKey.self] }
        set { self[UncomparableEnvironmentKey.self] = newValue }
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: An environment value reaches a subtree whether it was set one level
///   up or two, so publishing it around each member is the same thing as
///   publishing it once around the pair. What changes is only that the members
///   stay the enclosing container's own children.
@MainActor extension EnvironmentModifier: ContentRewrapping {
    @usableFromInline package var wrappedContent: Content { content }

    /// Its content's context: the value it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    @usableFromInline package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { contentContext(context) }

    @usableFromInline package func rewrapping<Inner: View>(_ view: Inner) -> any View {
        EnvironmentModifier<Inner, V>(content: view, keyPath: keyPath, value: value)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension EnvironmentModifier: ChildViewProvider where Content: ChildViewProvider {}

/// - Note: An environment value reaches a subtree whether it was set one level
///   up or two, so publishing it around each member is the same thing as
///   publishing it once around the pair. What changes is only that the members
///   stay the enclosing container's own children.
@MainActor extension TransformEnvironmentModifier: ContentRewrapping {
    @usableFromInline package var wrappedContent: Content { content }

    /// Its content's context: the transformed value it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    @usableFromInline package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { transformed(context) }

    @usableFromInline package func rewrapping<Inner: View>(_ view: Inner) -> any View {
        TransformEnvironmentModifier<Inner, V>(content: view, keyPath: keyPath, transform: transform)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension TransformEnvironmentModifier: ChildViewProvider where Content: ChildViewProvider {}

// MARK: - Removal Transitions

/// Each draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension EnvironmentModifier: DrawsContentUnchanged {}
@MainActor extension TransformEnvironmentModifier: DrawsContentUnchanged {}

// MARK: - Filling the Offer

/// Each answers its content's ``View/_fillsItsOffer``: a value written into the
/// environment lays nothing out anew, so a scroll view keeps its answer under
/// `.scrollIndicatorPlacement(_:)`, `.scrollIndicators(_:)` and every other
/// modifier that only sets a value. Answered `false`, a column did not measure
/// such a scroll view again in the share of its height the render deals it, and
/// a `TabView` drew one a row short of fitting under a header with its bar's
/// column taken out of its rows ("row 10" wrapped onto two lines).
@MainActor extension EnvironmentModifier {
    @usableFromInline package static var _fillsItsOffer: Bool { Content._fillsItsOffer }
}

@MainActor extension TransformEnvironmentModifier {
    package static var _fillsItsOffer: Bool { Content._fillsItsOffer }
}
