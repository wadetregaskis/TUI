//  🖥️ TUI — A Terminal UI framework for Swift
//  Keyframes.swift
//
//  Keyframe timelines: a value's whole path over time, described by keyframes
//  and sampled at any instant — `KeyframeTimeline`, `Keyframes`,
//  `KeyframeTrack`, `KeyframeTrackContent`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Keyframes

/// A description of how a value moves over time, built from tracks of
/// keyframes.
public protocol Keyframes<Value> {
    /// The type of the value the keyframes move.
    associatedtype Value = Body.Value

    /// The type of `body`.
    associatedtype Body: Keyframes

    /// The tracks and keyframes these keyframes are made of.
    @KeyframesBuilder<Value> var body: Body { get }

    /// Adds this content's tracks to `resolved`. Not to be implemented by
    /// hand: keyframes of your own are their `body`.
    func _resolve(into resolved: inout _ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?)
}

extension Keyframes where Value == Body.Value {
    /// Keyframes of the app's own are their body.
    public func _resolve(
        into resolved: inout _ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?
    ) {
        body._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
    }
}

/// `Never` is the body of a keyframes type that resolves itself
/// (``KeyframeTrack``). Its `body` witness is the one `Never: View` declares.
extension Never: Keyframes {
    /// No value: there is no `Never`.
    public typealias Value = Never

    /// Never called.
    public func _resolve(
        into resolved: inout _ResolvedKeyframes<Never>, initialValue: Never, initialVelocity: Never?
    ) {}
}

/// Keyframes resolved into the tracks that change a value over time.
public struct _ResolvedKeyframes<Value> {
    /// One track: how long it runs, and how it writes its part of the value.
    struct Track {
        let duration: TimeInterval
        let apply: (inout Value, TimeInterval) -> Void
    }

    var tracks: [Track] = []

    /// The longest track's duration.
    var duration: TimeInterval { tracks.map(\.duration).max() ?? 0 }
}

/// Two keyframes types in sequence — what ``KeyframesBuilder`` builds from a
/// block of them. Their tracks all run from the start, in the order written.
nonisolated struct _KeyframesSequence<First: Keyframes, Second: Keyframes>: Keyframes
where First.Value == Second.Value {
    typealias Value = First.Value

    let first: First
    let second: Second

    // An explicit return keeps this out of the inferred `@KeyframesBuilder`.
    // swiftlint:disable:next implicit_return
    var body: Never { return fatalError("_KeyframesSequence resolves itself") }

    func _resolve(into resolved: inout _ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?) {
        first._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
        second._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
    }
}

/// No keyframes — what an empty ``KeyframesBuilder`` block builds.
struct _EmptyKeyframes<Value>: Keyframes {
    // An explicit return keeps this out of the inferred `@KeyframesBuilder`.
    // swiftlint:disable:next implicit_return
    var body: Never { return fatalError("_EmptyKeyframes resolves itself") }

    func _resolve(into resolved: inout _ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?) {}
}

// MARK: - Tracks

/// A run of keyframes that moves one property of a value, or the whole value.
nonisolated public struct KeyframeTrack<Root, Value, Content>: Keyframes
where Value == Content.Value, Content: KeyframeTrackContent {
    private let keyPath: WritableKeyPath<Root, Value>
    private let content: Content

    /// Makes a track that moves the whole value.
    ///
    /// - Parameter content: The keyframes the value passes through, in
    ///   order.
    public init(@KeyframeTrackContentBuilder<Root> content: () -> Content) where Root == Value {
        self.keyPath = \Root.self
        self.content = content()
    }

    /// Makes a track that moves the property at `keyPath`, leaving the rest
    /// of the value alone.
    ///
    /// - Parameters:
    ///   - keyPath: The property to animate.
    ///   - content: The keyframes the property passes through, in order.
    public init(
        _ keyPath: WritableKeyPath<Root, Value>,
        @KeyframeTrackContentBuilder<Value> content: () -> Content
    ) {
        self.keyPath = keyPath
        self.content = content()
    }

    /// A track has no body: it resolves itself.
    public typealias Body = Never

    /// Never called: a track resolves itself. (The explicit `return` keeps
    /// this out of the inferred `@KeyframesBuilder`.)
    public var body: Never { return fatalError("KeyframeTrack resolves itself") }  // swiftlint:disable:this implicit_return

    /// Adds this track: its keyframes, from where the initial value has the
    /// property, writing the property.
    public func _resolve(
        into resolved: inout _ResolvedKeyframes<Root>, initialValue: Root, initialVelocity: Root?
    ) {
        var keyframes = _ResolvedKeyframeTrackContent<Value>()
        content._resolve(into: &keyframes)
        let curve = KeyframeCurve(from: initialValue[keyPath: keyPath], keyframes: keyframes.keyframes)
        let keyPath = self.keyPath
        resolved.tracks.append(
            _ResolvedKeyframes<Root>.Track(duration: curve.duration) { root, time in
                root[keyPath: keyPath] = curve.value(at: time)
            })
    }
}

// MARK: - Track content

/// Keyframes that, in order, trace the path one animatable value takes.
public protocol KeyframeTrackContent<Value> {
    /// The animatable value the keyframes move.
    associatedtype Value: Animatable = Body.Value

    /// The type of the content's body.
    associatedtype Body: KeyframeTrackContent

    /// The keyframes this content is made of.
    @KeyframeTrackContentBuilder<Value> var body: Body { get }

    /// Adds this content's keyframes to `resolved`. Not to be implemented by
    /// hand: content of your own is its `body`.
    func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>)
}

extension KeyframeTrackContent where Value == Body.Value {
    /// Content of the app's own is its body.
    public func _resolve(into resolved: inout _ResolvedKeyframeTrackContent<Value>) {
        body._resolve(into: &resolved)
    }
}

/// A track's keyframes, in order.
public struct _ResolvedKeyframeTrackContent<Value: Animatable> {
    var keyframes: [Keyframe<Value>] = []
}

/// One keyframe: where it goes, how long it takes, and how it gets there.
struct Keyframe<Value: Animatable> {
    enum Kind {
        case linear(UnitCurve)
        case cubic(startVelocity: Value?, endVelocity: Value?)
        case spring(Spring, startVelocity: Value?)
        case move
    }

    let target: Value
    /// `nil` for a spring that settles in its own time.
    let duration: TimeInterval?
    let kind: Kind
}

// MARK: - The timeline

/// A value's whole path over time, set out by keyframes, that you can read
/// at any moment.
///
/// An ``Animation`` moves a value between the two ends a change of state gives
/// it. Keyframes don't: their tracks say where the value is at every moment,
/// from start to finish. A timeline lasts a fixed time, and you can ask it
/// for the value at any point along it:
///
/// ```swift
/// let keyframes = KeyframeTimeline(initialValue: 0.0) {
///     CubicKeyframe(100, duration: 0.3)
///     CubicKeyframe(0, duration: 0.7)
/// }
/// let value = keyframes.value(time: 0.45)
/// ```
///
/// Each track starts from the initial value and writes its part of it, in
/// the order the tracks are written. Where two move the same property, the
/// later one wins.
///
/// The curves match SwiftUI's: adjacent cubic keyframes form a Catmull–Rom
/// spline, a cubic keyframe takes its starting velocity from a keyframe of
/// another kind before it, a spring keyframe without a duration runs until it
/// is within 0.0001 of its target, and a spring that is cut short hands on the
/// value and velocity it had reached. A time before the start clamps to the
/// start (whereas SwiftUI extrapolates a spring backwards).
public struct KeyframeTimeline<Value> {
    private let initialValue: Value
    private let resolved: _ResolvedKeyframes<Value>

    /// Makes a timeline that starts at `initialValue` and moves as `content`
    /// says.
    public init(initialValue: Value, @KeyframesBuilder<Value> content: () -> some Keyframes<Value>) {
        self.initialValue = initialValue
        var resolved = _ResolvedKeyframes<Value>()
        content()._resolve(into: &resolved, initialValue: initialValue, initialVelocity: nil)
        self.resolved = resolved
    }

    /// How long the timeline lasts, in seconds: as long as its longest track.
    public var duration: TimeInterval { resolved.duration }

    /// The value `time` seconds after the start.
    public func value(time: Double) -> Value {
        var value = initialValue
        for track in resolved.tracks { track.apply(&value, time) }
        return value
    }

    /// The value `progress` of the way through, where 0 is the start and 1
    /// the end.
    public func value(progress: Double) -> Value {
        value(time: progress * duration)
    }
}
