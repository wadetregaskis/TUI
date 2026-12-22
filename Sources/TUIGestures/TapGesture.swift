//  🖥️ TUI — A Terminal UI framework for Swift
//  TapGesture.swift
//
//  SwiftUI's `TapGesture` and `SpatialTapGesture`, with the thresholds macOS
//  15.8's SwiftUI was measured to use.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// The measured rules: `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`. A disabled
// view's taps: `Documentation/Historical/Input, keys and gestures/Gestures, taps and the press a
// control takes.md`, B-F2-2.
/// A gesture that succeeds after one click, or after a quick run of them.
///
/// Build the gesture, attach its callbacks, and hand it to a view with
/// ``View/gesture(_:including:)``:
///
/// ```swift
/// struct TapGestureView: View {
///     @State private var tapped = false
///
///     var tap: some Gesture {
///         TapGesture(count: 1)
///             .onEnded { _ in self.tapped = !self.tapped }
///     }
///
///     var body: some View {
///         Text(tapped ? "On" : "Off")
///             .gesture(tap)
///     }
/// }
/// ```
///
/// A tap is a click of the left mouse button, recognized on its release, with
/// the rules SwiftUI's measured on macOS 15.8:
///
/// - the release has to land on the view, and the pointer may not stray
///   more than five columns or two rows from the press — about the 40 points
///   macOS allows;
/// - the button may be held for at most 0.75 seconds;
/// - for a `count` above one, each next click has to be released within 0.35
///   seconds of the release before it — a press that comes in time but is
///   held past that gives the tap up then, with the button still down.
///
/// A tap that waits for a second click holds up whatever gesture it takes
/// precedence over until it fails: `.onTapGesture(count: 2)` inside
/// `.onTapGesture` delays the single tap by the double-tap interval, so that a
/// double-click runs only the double tap — as on macOS. When it is the second
/// click that gives the double tap up, held too long or strayed, the single
/// tap runs once, for the first click, and not again for the second — as on
/// macOS too. A click on another view meanwhile does not give the double tap
/// up: it waits out its interval, and the single tap runs for the first click
/// then — or, if that click left a gesture of its own waiting ahead of the
/// single tap, a second double tap inside it, once that one has given up too.
/// A view that leaves meanwhile, removed or disabled, takes both taps with
/// it: neither hears the interval out, and the single tap never runs — as on
/// macOS. A gesture around the view is released when they are given up: at
/// the next press for a removed view, as on macOS; for a disabled one macOS
/// gives them up at once, and TUI at the next press, as for a removed one.
nonisolated public struct TapGesture: Gesture {
    /// How many clicks in a row the gesture waits for.
    public var count: Int

    /// Makes a gesture that succeeds after `count` clicks.
    ///
    /// - Parameter count: How many clicks in a row it takes: one for a single
    ///   click, two for a double-click.
    public init(count: Int = 1) {
        self.count = count
    }

    /// A tap carries no information beyond having happened.
    public typealias Value = Void

    /// A tap is a primitive gesture, so it has no body.
    public typealias Body = Never

    @MainActor public static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Void> {
        let node = inputs.node { TapGestureNode<Void>() }
        node.count = max(1, gesture.count)
        node.makeValue = { _ in () }
        return _GestureOutputs(node)
    }

    // MARK: Thresholds

    /// How far, in columns, the pointer may move from the press before a tap
    /// fails. macOS's SwiftUI keeps a tap through 40 points of travel and
    /// fails it at 45 (measured on macOS 15.8), which is five columns of a
    /// typical eight-point-wide cell.
    static let slopColumns = 5

    /// How far, in rows, the pointer may move from the press before a tap
    /// fails: the same 40 points over a typical seventeen-point-tall row.
    static let slopRows = 2

    /// The longest the button may be held for a press to count as a tap:
    /// 0.75 s, measured on macOS 15.8 (a 0.753 s press tapped, a 0.78 s one
    /// did not).
    static let maximumHold: Double = 0.75

    /// How soon after a release the next click must be released to continue
    /// a multi-tap: 0.35 s, measured on macOS 15.8 — shorter than the system's
    /// 0.5 s double-click interval, which SwiftUI's taps do not use. Release to
    /// release: a second press 0.12 s after the first release and held 0.15 s
    /// double-taps, held 0.25 s does not, and the tap gives up 0.35 s after the
    /// first release while that press is still down (also measured there).
    static let multiTapInterval: Double = 0.35
}

// Cells for points: §2.2 of `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
/// A tap that also says where the pointer was when it succeeded.
///
/// ```swift
/// struct TapGestureView: View {
///     @State private var location: CGPoint = .zero
///
///     var tap: some Gesture {
///         SpatialTapGesture()
///             .onEnded { event in
///                 self.location = event.location
///             }
///     }
///
///     var body: some View {
///         Text("Tapped at \(location.x), \(location.y)")
///             .gesture(tap)
///     }
/// }
/// ```
///
/// The location is the release's, a `CGPoint` as SwiftUI's is, measured in cells:
/// on a ``Canvas``, in its own space, in the units the canvas draws in.
/// It is recognized as ``TapGesture`` is, and like it reports nothing until it ends —
/// SwiftUI's `onChanged` on a spatial tap never runs either (measured on
/// macOS 15.8).
nonisolated public struct SpatialTapGesture: Gesture {
    /// Where a spatial tap landed.
    public struct Value: Equatable, Sendable {
        /// Where the pointer was released, in cells, or in a canvas's units on
        /// a ``Canvas``.
        public var location: CGPoint
    }

    /// How many clicks in a row the gesture waits for.
    public var count: Int

    /// The space that the tap's location is measured in.
    public var coordinateSpace: CoordinateSpace

    /// Makes a gesture that succeeds after `count` clicks, and reports where
    /// the last one landed in `coordinateSpace`.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes.
    ///   - coordinateSpace: Where the location is measured from: `.local`,
    ///     the view's own top-left cell, or `.global`.
    public init(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) {
        self.init(count: count, coordinateSpace: coordinateSpace.coordinateSpace)
    }

    // Owner's ruling of 2026-10-12: no deprecated SwiftUI API.
    /// Makes a spatial tap whose coordinate space is given as a
    /// ``CoordinateSpace`` value — the form SwiftUI deprecated for the
    /// protocol one, internal here: what the public form builds by.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes.
    ///   - coordinateSpace: `.local` or `.global`.
    @_disfavoredOverload
    init(count: Int = 1, coordinateSpace: CoordinateSpace = .local) {
        self.count = count
        self.coordinateSpace = coordinateSpace
    }

    /// A spatial tap is a primitive gesture, so it has no body.
    public typealias Body = Never

    @MainActor public static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Value> {
        let node = inputs.node { TapGestureNode<Value>() }
        node.count = max(1, gesture.count)
        let space = gesture.coordinateSpace
        node.makeValue = { Value(location: $0.preciseLocation(in: space)) }
        return _GestureOutputs(node)
    }
}

// MARK: - Recognizer

/// Recognizes `count` clicks, each short and close to its press, released on
/// the view — the recognizer behind ``TapGesture`` and ``SpatialTapGesture``.
final class TapGestureNode<Value>: GestureNode<Value> {
    var count = 1
    var makeValue: (GesturePointer) -> Value = { _ in fatalError("unconfigured tap") }

    /// Clicks completed in the sequence under way.
    private var clicks = 0

    /// Whether the button is down for a click of this sequence.
    private var pressing = false

    /// Where and when the current click's press landed.
    private var pressLocation = CellPoint.zero
    private var pressTime: Int64 = 0

    /// When the last click of the sequence was released, on the event clock.
    private var releaseTime: Int64 = 0

    /// The running timer: a first press that may not be held past it, or a
    /// release whose next click may not end after it. It runs from the
    /// event's own time, and the frame clock's ticks end it.
    private var timer = GestureTimer()

    override func receive(_ input: GestureInput, deliver: Bool) {
        switch input {
        case .pointer(let pointer):
            receive(pointer)
        case .tick(let now):
            if phase == .possible, timer.hasExpired(at: now) { fail() }
        }
    }

    private func receive(_ pointer: GesturePointer) {
        switch pointer.kind {
        case .down:
            let continues = phase == .possible && clicks > 0 && !pressing
                && pointer.timeNanos - releaseTime <= GestureTimer.nanos(TapGesture.multiTapInterval)
            if !continues {
                clicks = 0
                phase = .possible
                report(nil)
                // A sequence's first press may be held for the hold limit. A
                // later one runs on the wait its release started, which the
                // press does not stop: macOS gives a double tap up 0.35 s
                // after the first release with the second press still down.
                timer.arm(seconds: TapGesture.maximumHold, at: pointer.timeNanos)
            }
            pressing = true
            pressLocation = pointer.globalLocation
            pressTime = pointer.timeNanos
        case .moved:
            guard phase == .possible, pressing else { return }
            if strayed(to: pointer.globalLocation) { fail() }
        case .up:
            guard phase == .possible, pressing else {
                pressing = false
                return
            }
            pressing = false
            // The event-clock half of the timer: a release that arrives after
            // its deadline, before the frame that would have failed it.
            guard pointer.isInside, !strayed(to: pointer.globalLocation),
                pointer.timeNanos - pressTime <= GestureTimer.nanos(TapGesture.maximumHold),
                clicks == 0
                    || pointer.timeNanos - releaseTime <= GestureTimer.nanos(TapGesture.multiTapInterval)
            else {
                fail()
                return
            }
            clicks += 1
            if clicks >= count {
                clicks = 0
                timer.disarm()
                phase = .ended
                AmbientApp.renderState?.noteControlActivated()
                report(makeValue(pointer))
            } else {
                releaseTime = pointer.timeNanos
                timer.arm(seconds: TapGesture.multiTapInterval, at: pointer.timeNanos)
            }
        }
    }

    override func cancel() {
        fail()
    }

    override var deadline: Int64? { phase == .possible ? timer.deadline : nil }

    private func fail() {
        clicks = 0
        timer.disarm()
        phase = .failed
        report(nil)
    }

    /// Whether `location` is further from the press than a tap allows.
    private func strayed(to location: CellPoint) -> Bool {
        abs(location.x - pressLocation.x) > TapGesture.slopColumns
            || abs(location.y - pressLocation.y) > TapGesture.slopRows
    }
}

// MARK: - Timer

// Decisions B92: until 2026-10-18 the event clock and the frame clock were kept apart in a
// harness, so a deadline was set by the first tick after the event, up to a frame late.
/// A recognizer's timer: armed by an event with a duration, it runs out that
/// long after the event's own time, and the first frame-clock tick at or past
/// that ends it.
///
/// The event clock (when a report arrived) and the frame clock (what a frame
/// reads as now) are one clock in an app, `MonotonicClock`, and in each test
/// harness (`HeadlessApp`, `InputChainHarness`).
struct GestureTimer {
    private var expiry: Int64?

    // Hunt 11-20, FOCUS-1: an infinite wait trapped, a near-infinite one wrapped.
    /// Starts the timer: it runs out `seconds` after `start`, the time of
    /// the event that armed it, or never, for a wait the clock never reaches.
    ///
    /// `LongPressGesture(minimumDuration: .infinity)` is SwiftUI's idiom for
    /// "tell me only while it is pressed": it trapped `Int64(_:)` on the first
    /// press, and a wait just short of 292 years wrapped `&+` into an expiry in
    /// the past. `AnimationClock.deadline` saturates, and
    /// its `nil` leaves the timer running for good.
    mutating func arm(seconds: Double, at start: Int64) {
        expiry = AnimationClock.deadline(seconds, after: start)
    }

    mutating func disarm() {
        expiry = nil
    }

    /// Whether the timer has run out at `now`.
    func hasExpired(at now: Int64) -> Bool {
        guard let expiry else { return false }
        return now >= expiry
    }

    /// When the timer runs out, while it runs.
    var deadline: Int64? { expiry }

    /// `seconds` in nanoseconds, never negative, and saturating.
    static func nanos(_ seconds: Double) -> Int64 {
        AnimationClock.nanoseconds(max(0, seconds))
    }
}
