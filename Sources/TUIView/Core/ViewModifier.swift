//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewModifier.swift
//
//  SwiftUI's view modifier: a reusable piece of view composition, written as a
//  `body(content:)` that wraps whatever view it is applied to. This is the
//  protocol SwiftUI source conforms its own modifiers to. TUI's buffer-level
//  transform, which works on a rendered `FrameBuffer` instead, is
//  ``BufferModifier``.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - ViewModifier

/// A modifier that you apply to a view or another view modifier, producing a
/// different version of the original value.
///
/// Adopt it to make a reusable composition that applies to any view:
///
/// ```swift
/// struct BorderedCaption: ViewModifier {
///     func body(content: Content) -> some View {
///         content
///             .padding(1)
///             .border(.blue)
///     }
/// }
///
/// extension View {
///     func borderedCaption() -> some View {
///         modifier(BorderedCaption())
///     }
/// }
/// ```
///
/// A modifier may hold `@State` and read `@Environment`, as a view does. Its
/// state belongs to the place it is applied, so two views given the same
/// modifier each keep their own.
///
/// A modifier that also conforms to ``Animatable`` animates: a change to its
/// `animatableData` inside an animated transaction is drawn through every
/// frame between the two values, as an animatable view's is.
@preconcurrency @MainActor
public protocol ViewModifier {
    /// The type of view representing the body.
    associatedtype Body: View

    /// Gets the current body of the caller.
    ///
    /// - Parameter content: A proxy for the view the modifier is applied to.
    @ViewBuilder
    func body(content: Content) -> Body

    /// The content view type passed to ``body(content:)``.
    typealias Content = _ViewModifier_Content<Self>

    /// Static witness: whether this modifier conforms to ``Animatable``. The
    /// same shape, and the same reason, as ``BufferModifier/_isAnimatable``;
    /// named apart from it so a type can be both a view and a modifier (as
    /// ``ModifiedContent`` is) without the two answers colliding.
    ///
    /// Not to be implemented by hand: conform to ``Animatable`` instead.
    static var _isAnimatableModifier: Bool { get }

    /// Static witness: this modifier at the value the animation store says to
    /// draw it at, or `nil` when nothing is moving. See
    /// ``BufferModifier/_animated(_:owner:context:isMeasuring:)``.
    ///
    /// Not to be implemented by hand.
    @MainActor
    static func _animatedModifier(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self?

    /// Static witness: whether this modifier is an ``EnvironmentalModifier``,
    /// which has no body of its own and is resolved into one where it is
    /// applied. A constant, so the ordinary modifier's path pays nothing for
    /// the rare one.
    ///
    /// Not to be implemented by hand: conform to ``EnvironmentalModifier``.
    static var _isEnvironmentalModifier: Bool { get }

    /// Static witness: what an ``EnvironmentalModifier`` resolves to in
    /// `environment`, applied to `content`; `nil` for any other modifier.
    ///
    /// Not to be implemented by hand.
    @MainActor
    static func _resolvedBody(
        _ modifier: Self, content: AnyView, environment: EnvironmentValues
    ) -> AnyView?
}

extension ViewModifier {
    /// A modifier says nothing continuous about itself unless it is
    /// ``Animatable``.
    @inlinable
    public static var _isAnimatableModifier: Bool { false }

    /// A modifier with nothing continuous about it never needs substituting.
    @inlinable
    public static func _animatedModifier(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self? {
        nil
    }

    /// A modifier has a body of its own unless it is an
    /// ``EnvironmentalModifier``.
    @inlinable
    public static var _isEnvironmentalModifier: Bool { false }

    /// A modifier with a body of its own resolves to nothing else.
    @inlinable
    public static func _resolvedBody(
        _ modifier: Self, content: AnyView, environment: EnvironmentValues
    ) -> AnyView? {
        nil
    }

    /// Returns a new modifier that is the result of concatenating `self` with
    /// `modifier`: applying it is applying `self`, then `modifier` around that.
    ///
    /// - Parameter modifier: The modifier to apply after this one.
    /// - Returns: The two, as one modifier.
    nonisolated public func concat<T>(_ modifier: T) -> ModifiedContent<Self, T> {
        ModifiedContent(content: self, modifier: modifier)
    }
}

extension ViewModifier where Self: Animatable {
    /// An ``Animatable`` modifier's data is substituted before its body is
    /// built, exactly as an animatable view's is.
    @inlinable
    public static var _isAnimatableModifier: Bool { true }

    /// This modifier at the value the store says to draw it at.
    @MainActor
    public static func _animatedModifier(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self? {
        animatedValue(of: modifier, owner: owner, context: context, isMeasuring: isMeasuring)
    }
}

// MARK: - The content proxy

/// The view a ``ViewModifier`` is applied to, as its ``ViewModifier/body(content:)``
/// sees it.
///
/// Generic over the modifier rather than the content, as SwiftUI's is, so one
/// modifier type has one `Content` type whatever it is applied to: the view it
/// stands for is held erased.
nonisolated public struct _ViewModifier_Content<Modifier: ViewModifier>: View {
    /// The view the modifier was applied to.
    let content: AnyView

    init(_ content: AnyView) {
        self.content = content
    }

    @MainActor public var body: some View {
        content
    }
}

// MARK: - ModifiedContent

/// A value with a modifier applied to it — what ``View/modifier(_:)->ModifiedContent<Self,T>`` returns,
/// and what ``ViewModifier/concat(_:)`` builds from two modifiers.
///
/// It is a ``View`` when its content is a view and its modifier a
/// ``ViewModifier``, and itself a ``ViewModifier`` when both halves are.
public struct ModifiedContent<Content, Modifier> {
    /// The content that the modifier transforms into a new view or new view
    /// modifier.
    public var content: Content

    /// The view modifier.
    public var modifier: Modifier

    /// A structure that the defines the content and modifier needed to produce
    /// a new view or view modifier.
    ///
    /// - Parameters:
    ///   - content: The content that the modifier changes.
    ///   - modifier: The modifier to apply to the content.
    public init(content: Content, modifier: Modifier) {
        self.content = content
        self.modifier = modifier
    }
}

extension ModifiedContent: Equatable where Content: Equatable, Modifier: Equatable {}

/// A view whose body applies the ``ViewModifier`` in its `modifier` field: the
/// one place the property walk updates a modifier's properties (`PropertyPlans`),
/// and where a modifier's `_printChanges()` is answered (`BodyChangeReport`).
protocol AppliedModifierHolder {
    /// The type of the modifier it applies.
    static var appliedModifierType: Any.Type { get }

    /// Answers `request`, a `_printChanges()` call in the modifier's body,
    /// evaluated as this view's body at `context`.
    @MainActor func reportOnAppliedModifier(_ request: BodyChangeReport.Request, context: RenderContext)
}

extension ModifiedContent: AppliedModifierHolder where Content: View, Modifier: ViewModifier {
    static var appliedModifierType: Any.Type { Modifier.self }

    @MainActor func reportOnAppliedModifier(_ request: BodyChangeReport.Request, context: RenderContext) {
        // The modifier's `@State` is keyed in its field's scope, which the
        // plan's step for that field gives: the one it applies.
        // No step for it: the modifier holds no property. A step that is not
        // a struct's fields (an enum's case, an object): none can be named.
        var states: [(name: String, key: StateStorage.StateKey)]? = []
        if let plan = propertyPlan(for: Self.self), case .fields(let fields) = plan.action,
            let step = fields.steps.first(where: \.appliesModifier)
        {
            if case .fields(let modifier) = step.slot.action {
                states = BodyChangeReport.modifierStates(modifier, atPosition: step.position, of: context.identity)
            } else {
                states = nil
            }
        }
        BodyChangeReport.report(on: modifier, states: states, request: request, context: context)
    }
}

extension ModifiedContent: View where Content: View, Modifier: ViewModifier {
    /// The modifier's body, built around this content.
    public var body: some View {
        modifier.body(content: _ViewModifier_Content(AnyView(content)))
    }

    /// Forwarded from the modifier: this view animates exactly when its
    /// modifier does. Declared with the `View` conformance rather than in a
    /// separate conditional `Animatable` one, which could not supply the
    /// witness — see ``ModifiedView/_isAnimatable``.
    @inlinable
    public static var _isAnimatable: Bool { Modifier._isAnimatableModifier }

    /// An ``EnvironmentalModifier`` has no body to build around the content: it
    /// is resolved in the environment where it is applied, and the modifier it
    /// resolves to is applied instead. Drawn here rather than through `body`
    /// so every other modifier's body keeps its shape — a constant `false`
    /// the specialiser folds away.
    ///
    /// `resolve(in:)` is observed as a body is, at the identity what it
    /// resolves to is drawn at: it is evaluated here, in the walk, after the
    /// body that applied it has returned, so without the scope a write to
    /// what it read asked for no frame.
    @MainActor
    public static func _renderSelf(_ view: Self, context: RenderContext) -> FrameBuffer? {
        guard Modifier._isEnvironmentalModifier else { return nil }
        let resolvedContext = context.withChildIdentity(type: AnyView.self, index: 0)
        guard let resolved = resolvedBody(of: view, context: context, at: resolvedContext) else { return nil }
        return renderToBuffer(resolved, context: resolvedContext)
    }

    /// The measure-side twin of ``_renderSelf(_:context:)``.
    @MainActor
    public static func _measureSelf(
        _ view: Self, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize? {
        guard Modifier._isEnvironmentalModifier else { return nil }
        let resolvedContext = context.withChildIdentity(type: AnyView.self, index: 0)
        guard let resolved = resolvedBody(of: view, context: context, at: resolvedContext) else { return nil }
        return measureChild(resolved, proposal: proposal, context: resolvedContext)
    }

    /// The modifier `view`'s environmental modifier resolves to in
    /// `context`'s environment, applied to its content, observed at
    /// `resolvedContext`.
    @MainActor
    private static func resolvedBody(
        of view: Self, context: RenderContext, at resolvedContext: RenderContext
    ) -> AnyView? {
        observingBodyClosure(of: Self.self, context: resolvedContext) {
            Modifier._resolvedBody(view.modifier, content: AnyView(view.content), environment: context.environment)
        }
    }

    /// Forwarded to the modifier, keyed by this view's type so two of the
    /// same modifier around one view keep separate animations.
    @MainActor
    public static func _animated(
        _ view: Self, context: RenderContext, isMeasuring: Bool
    ) -> Self? {
        guard let animated = Modifier._animatedModifier(
            view.modifier, owner: Self.self, context: context, isMeasuring: isMeasuring)
        else { return nil }
        var copy = view
        copy.modifier = animated
        return copy
    }
}

extension ModifiedContent: ViewModifier where Content: ViewModifier, Modifier: ViewModifier {
    /// The first modifier, then the second around it.
    public func body(content: _ViewModifier_Content<Self>) -> some View {
        content.modifier(self.content).modifier(self.modifier)
    }
}

extension ModifiedContent: Animatable where Content: Animatable, Modifier: Animatable {
    /// The content's data, then the modifier's.
    public typealias AnimatableData = AnimatablePair<Content.AnimatableData, Modifier.AnimatableData>

    /// The content's and the modifier's animatable data, together.
    public var animatableData: AnimatableData {
        get { AnimatablePair(content.animatableData, modifier.animatableData) }
        set {
            content.animatableData = newValue.first
            modifier.animatableData = newValue.second
        }
    }
}

// MARK: - EmptyModifier

/// A modifier that leaves the view it is applied to as it is — the identity
/// that conditional modifier code starts from.
nonisolated public struct EmptyModifier: ViewModifier, Sendable {
    /// The empty modifier.
    public static let identity = Self()

    /// Creates the empty modifier.
    public init() {}

    /// The content, unchanged.
    @MainActor public func body(content: Content) -> some View {
        content
    }
}

// MARK: - Applying a modifier

extension View {
    /// Applies a modifier to a view and returns a new view.
    ///
    /// - Parameter modifier: The modifier to apply to this view.
    /// - Returns: This view with the modifier applied.
    nonisolated public func modifier<T: ViewModifier>(_ modifier: T) -> ModifiedContent<Self, T> {
        ModifiedContent(content: self, modifier: modifier)
    }
}

// MARK: - EnvironmentalModifier

/// A modifier that must resolve to a concrete modifier in an environment before
/// use.
///
/// Where it is applied, ``resolve(in:)`` is handed the environment in force
/// there, and the modifier it returns is applied to the content in its place.
///
/// ```swift
/// struct AdaptiveIndent: EnvironmentalModifier {
///     func resolve(in environment: EnvironmentValues) -> some ViewModifier {
///         Indent(columns: environment.horizontalSizeClass == .compact ? 1 : 4)
///     }
/// }
/// ```
public protocol EnvironmentalModifier: ViewModifier where Body == Never {
    /// The type of modifier to use after being resolved.
    associatedtype ResolvedModifier: ViewModifier

    /// Resolve to a concrete modifier in the given `environment`.
    ///
    /// - Parameter environment: The environment where the modifier is applied.
    /// - Returns: The modifier to apply there.
    func resolve(in environment: EnvironmentValues) -> ResolvedModifier
}

extension EnvironmentalModifier {
    /// Never called: an environmental modifier is resolved, not built.
    nonisolated public func body(content: Content) -> Never {
        fatalError("\(Self.self) is resolved through resolve(in:), not built through body(content:)")
    }

    /// This modifier is resolved where it is applied.
    @inlinable
    public static var _isEnvironmentalModifier: Bool { true }

    /// The modifier this one resolves to in `environment`, applied to `content`.
    @MainActor
    public static func _resolvedBody(
        _ modifier: Self, content: AnyView, environment: EnvironmentValues
    ) -> AnyView? {
        AnyView(content.modifier(modifier.resolve(in: environment)))
    }
}
