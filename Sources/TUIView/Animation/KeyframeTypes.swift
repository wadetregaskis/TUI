//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyframeTypes.swift
//
//  The four keyframes, and the builders that put them, and tracks, together.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - The keyframes

/// A keyframe that moves straight to its value, at the pace its timing curve
/// sets.
nonisolated public struct LinearKeyframe<Value: Animatable>: KeyframeTrackContent {
    private let keyframe: Keyframe<Value>

    /// Makes a keyframe that reaches `to` after `duration` seconds.
    ///
    /// - Parameters:
    ///   - to: The value the keyframe ends at.
    ///   - duration: How long, in seconds, the keyframe takes to get there.
    ///   - timingCurve: How the pace changes along the way; the default keeps
    ///     it steady.
    public init(_ to: Value, duration: TimeInterval, timingCurve: UnitCurve = .linear) {
        keyframe = Keyframe(target: to, duration: duration, kind: .linear(timingCurve))
    }

    /// The keyframe itself.
    public var body: Self { self }

    /// Adds this keyframe.
    public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        resolved.keyframes.append(keyframe)
    }
}

/// A keyframe that curves smoothly to its value.
///
/// Leave out its velocities and they are worked out so that the motion has no
/// sudden changes of speed: a run of cubic keyframes traces a Catmull–Rom
/// spline through their values.
///
/// After a keyframe of another kind, such as a linear one, a cubic keyframe
/// starts at the speed that keyframe finished at. Before one, it finishes at
/// the speed the next keyframe starts at.
nonisolated public struct CubicKeyframe<Value: Animatable>: KeyframeTrackContent {
    private let keyframe: Keyframe<Value>

    /// Makes a keyframe that curves to `to` over `duration` seconds.
    ///
    /// - Parameters:
    ///   - to: The value the keyframe ends at.
    ///   - duration: How long, in seconds, the keyframe takes to get there.
    ///   - startVelocity: How fast the value is changing as the keyframe
    ///     begins, or `nil` to choose a speed that keeps the motion smooth.
    ///   - endVelocity: How fast the value is changing as the keyframe ends,
    ///     or `nil` to choose a speed that keeps the motion smooth.
    public init(
        _ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil
    ) {
        keyframe = Keyframe(
            target: to, duration: duration,
            kind: .cubic(startVelocity: startVelocity, endVelocity: endVelocity))
    }

    /// The keyframe itself.
    public var body: Self { self }

    /// Adds this keyframe.
    public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        resolved.keyframes.append(keyframe)
    }
}

/// A keyframe that springs towards its value.
nonisolated public struct SpringKeyframe<Value: Animatable>: KeyframeTrackContent {
    private let keyframe: Keyframe<Value>

    /// Makes a keyframe that springs towards `to`.
    ///
    /// - Parameters:
    ///   - to: The value the spring pulls towards.
    ///   - duration: How long, in seconds, the keyframe runs, or `nil` to run
    ///     until the spring has all but come to rest. Cut short, it hands on
    ///     the value it had reached.
    ///   - spring: The spring that sets how the value moves.
    ///   - startVelocity: How fast the value is changing as the keyframe
    ///     begins, or `nil` to carry on at the speed the keyframe before it
    ///     finished at.
    public init(
        _ to: Value, duration: TimeInterval? = nil, spring: Spring = Spring(),
        startVelocity: Value? = nil
    ) {
        keyframe = Keyframe(
            target: to, duration: duration, kind: .spring(spring, startVelocity: startVelocity))
    }

    /// The keyframe itself.
    public var body: Self { self }

    /// Adds this keyframe.
    public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        resolved.keyframes.append(keyframe)
    }
}

/// A keyframe that jumps straight to its value, taking no time.
nonisolated public struct MoveKeyframe<Value: Animatable>: KeyframeTrackContent {
    private let keyframe: Keyframe<Value>

    /// Makes a keyframe that jumps to `to`.
    ///
    /// - Parameter to: The value to jump to.
    public init(_ to: Value) {
        keyframe = Keyframe(target: to, duration: 0, kind: .move)
    }

    /// The keyframe itself.
    public var body: Self { self }

    /// Adds this keyframe.
    public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        resolved.keyframes.append(keyframe)
    }
}

// MARK: - What the builders build

/// Two runs of track content, one after the other.
nonisolated struct _KeyframeTrackSequence<First: KeyframeTrackContent, Second: KeyframeTrackContent>:
    KeyframeTrackContent
where First.Value == Second.Value {
    typealias Value = First.Value

    let first: First
    let second: Second

    var body: Self { self }

    func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        first._resolve(into: &resolved)
        second._resolve(into: &resolved)
    }
}

/// Track content repeated over a collection — a `for` loop in a builder.
nonisolated struct _KeyframeTrackArray<Element: KeyframeTrackContent>: KeyframeTrackContent {
    typealias Value = Element.Value

    let elements: [Element]

    var body: Self { self }

    func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        for element in elements { element._resolve(into: &resolved) }
    }
}

/// No keyframes.
struct _EmptyKeyframeTrackContent<Value: Animatable>: KeyframeTrackContent {
    var body: Self { self }

    func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {}
}

// MARK: - The builders

/// The result builder that turns the keyframes written in a closure into one
/// track's content.
@resultBuilder
public struct KeyframeTrackContentBuilder<Value: Animatable> {
    /// A keyframe, or other track content, as written.
    public static func buildExpression<K: KeyframeTrackContent>(_ expression: K) -> K
    where Value == K.Value {
        expression
    }

    /// The content of a `for` loop.
    public static func buildArray(_ components: [some KeyframeTrackContent<Value>]) -> some KeyframeTrackContent<Value> {
        _KeyframeTrackArray(elements: components)
    }

    /// The first branch of an `if`/`else`.
    public static func buildEither<First: KeyframeTrackContent, Second: KeyframeTrackContent>(
        first component: First
    ) -> Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        Conditional(storage: .first(component))
    }

    /// The second branch of an `if`/`else`.
    public static func buildEither<First: KeyframeTrackContent, Second: KeyframeTrackContent>(
        second component: Second
    ) -> Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        Conditional(storage: .second(component))
    }

    /// The first content of a block.
    public static func buildPartialBlock<K: KeyframeTrackContent>(first: K) -> K where Value == K.Value {
        first
    }

    /// The content so far, then the next.
    public static func buildPartialBlock(
        accumulated: some KeyframeTrackContent<Value>, next: some KeyframeTrackContent<Value>
    ) -> some KeyframeTrackContent<Value> {
        _KeyframeTrackSequence(first: accumulated, second: next)
    }

    /// An empty block.
    public static func buildBlock() -> some KeyframeTrackContent<Value> {
        _EmptyKeyframeTrackContent<Value>()
    }
}

extension KeyframeTrackContentBuilder {
    /// Track content from an `if`/`else`: the keyframes of whichever branch
    /// was taken.
    nonisolated public struct Conditional<ConditionalValue, First, Second>: KeyframeTrackContent
    where
        ConditionalValue == First.Value, First: KeyframeTrackContent, Second: KeyframeTrackContent,
        First.Value == Second.Value
    {
        enum Storage {
            case first(First)
            case second(Second)
        }

        let storage: Storage

        /// The animatable value the keyframes move.
        public typealias Value = ConditionalValue

        /// The content itself.
        public var body: Self { self }

        /// Adds the keyframes of the branch that was taken.
        public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<ConditionalValue>) {
            switch storage {
            case .first(let first): first._resolve(into: &resolved)
            case .second(let second): second._resolve(into: &resolved)
            }
        }
    }
}

/// The result builder that turns the keyframes or tracks written in a
/// closure into one set of keyframes.
///
/// It takes either keyframes, which become one track over the whole value, or
/// tracks (``KeyframeTrack``) — one per property.
@resultBuilder
public struct KeyframesBuilder<Value> {
    /// A keyframe, or other track content, as written.
    public static func buildExpression<K: KeyframeTrackContent>(_ expression: K) -> K
    where Value == K.Value {
        expression
    }

    /// The content of a `for` loop.
    public static func buildArray(_ components: [some KeyframeTrackContent<Value>]) -> some KeyframeTrackContent<Value> {
        _KeyframeTrackArray(elements: components)
    }

    /// The first branch of an `if`/`else`.
    public static func buildEither<First: KeyframeTrackContent, Second: KeyframeTrackContent>(
        first component: First
    ) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
    where Value == First.Value, First.Value == Second.Value {
        KeyframeTrackContentBuilder<Value>.Conditional(storage: .first(component))
    }

    /// The second branch of an `if`/`else`.
    public static func buildEither<First: KeyframeTrackContent, Second: KeyframeTrackContent>(
        second component: Second
    ) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
    where Value == First.Value, First.Value == Second.Value {
        KeyframeTrackContentBuilder<Value>.Conditional(storage: .second(component))
    }

    /// The first content of a block.
    public static func buildPartialBlock<K: KeyframeTrackContent>(first: K) -> K where Value == K.Value {
        first
    }

    /// The content so far, then the next.
    public static func buildPartialBlock(
        accumulated: some KeyframeTrackContent<Value>, next: some KeyframeTrackContent<Value>
    ) -> some KeyframeTrackContent<Value> {
        _KeyframeTrackSequence(first: accumulated, second: next)
    }

    /// An empty block of track content.
    public static func buildBlock() -> some KeyframeTrackContent<Value> where Value: Animatable {
        _EmptyKeyframeTrackContent<Value>()
    }

    /// Keyframes written without a track: one track over the whole value.
    public static func buildFinalResult<Content: KeyframeTrackContent>(
        _ component: Content
    ) -> KeyframeTrack<Value, Value, Content> where Value == Content.Value {
        KeyframeTrack { component }
    }

    /// Keyframes — a track, or a type of the app's own — as written.
    public static func buildExpression<Content: Keyframes>(_ expression: Content) -> Content
    where Value == Content.Value {
        expression
    }

    /// The first keyframes of a block.
    public static func buildPartialBlock<Content: Keyframes>(first: Content) -> Content
    where Value == Content.Value {
        first
    }

    /// The keyframes so far, then the next.
    public static func buildPartialBlock(
        accumulated: some Keyframes<Value>, next: some Keyframes<Value>
    ) -> some Keyframes<Value> {
        _KeyframesSequence(first: accumulated, second: next)
    }

    /// An empty block of keyframes.
    public static func buildBlock() -> some Keyframes<Value> {
        _EmptyKeyframes<Value>()
    }

    /// Keyframes, as they are.
    public static func buildFinalResult<Content: Keyframes>(_ component: Content) -> Content
    where Value == Content.Value {
        component
    }
}
