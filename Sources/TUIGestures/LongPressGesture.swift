//  🖥️ TUI — A Terminal UI framework for Swift
//  LongPressGesture.swift
//
//  SwiftUI's `LongPressGesture`, with the behaviour macOS 15.8's SwiftUI was
//  measured to have.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// A gesture that succeeds once the mouse button has been held down on a view
/// for long enough.
///
/// Build the gesture, attach its callbacks, and hand it to a view with
/// ``View/gesture(_:including:)``:
///
/// ```swift
/// struct LongPressGestureView: View {
///     @GestureState private var isDetectingLongPress = false
///     @State private var completedLongPress = false
///
///     var longPress: some Gesture {
///         LongPressGesture(minimumDuration: 3)
///             .updating($isDetectingLongPress) { currentState, gestureState, transaction in
///                 gestureState = currentState
///             }
///             .onEnded { finished in
///                 self.completedLongPress = finished
///             }
///     }
///
///     var body: some View {
///         Text(isDetectingLongPress ? "Pressing" : completedLongPress ? "Done" : "Press me")
///             .gesture(longPress)
///     }
/// }
/// ```
///
/// The press is the left mouse button, held on the view. As measured on
/// macOS 15.8, the gesture's value is `true` from the moment the button goes
/// down — `onChanged` and `updating(_:body:)` hear it then — and it ends,
/// still `true`, once the button has been held for `minimumDuration`, without
/// waiting for the release. Letting go first, or moving further than
/// `maximumDistance`, fails it. Second in a sequence, started by the release
/// that ended the first gesture, it is a press already over: it reports
/// nothing and fails, or, with no minimum duration, ends `false` (measured
/// on macOS 15.8).
///
/// The end lands on a frame the run loop wakes for at the deadline, so it is
/// as punctual as the frame clock.
nonisolated public struct LongPressGesture: Gesture {
    /// How long, in seconds, the button must stay down before the gesture
    /// succeeds.
    public var minimumDuration: Double

    // Cells for points: §2.1 of `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
    /// How far the pointer may wander from the press before the gesture
    /// fails, in cells along either axis — cells where SwiftUI counts points.
    public var maximumDistance: Int

    /// Makes a long press that succeeds after `minimumDuration` seconds, and
    /// fails if the pointer strays more than `maximumDistance` cells first.
    ///
    /// - Parameters:
    ///   - minimumDuration: How long, in seconds, the button must stay down
    ///     before the gesture succeeds.
    ///   - maximumDistance: How many cells, along either axis, the pointer may
    ///     move from the press before the gesture fails: one cell by default,
    ///     the nearest a terminal comes to SwiftUI's ten points.
    public init(minimumDuration: Double = 0.5, maximumDistance: Int = 1) {
        self.minimumDuration = minimumDuration
        self.maximumDistance = maximumDistance
    }

    /// Whether the press is under way: `true` from the moment the button goes
    /// down.
    public typealias Value = Bool

    /// A long press is a primitive gesture, so it has no body.
    public typealias Body = Never

    @MainActor public static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Bool> {
        let node = inputs.node { LongPressGestureNode() }
        node.minimumDuration = gesture.minimumDuration
        node.maximumDistance = max(0, gesture.maximumDistance)
        return _GestureOutputs(node)
    }
}

// MARK: - Recognizer

/// Recognizes a press held still for a minimum duration.
final class LongPressGestureNode: GestureNode<Bool> {
    var minimumDuration: Double = 0.5
    var maximumDistance = 1

    private var origin = CellPoint.zero
    private var timer = GestureTimer()

    override func receive(_ input: GestureInput, deliver: Bool) {
        switch input {
        case .pointer(let pointer):
            receive(pointer)
        case .tick(let now):
            guard phase == .possible, timer.hasExpired(at: now) else { return }
            timer.disarm()
            phase = .ended
            report(true)
        }
    }

    private func receive(_ pointer: GesturePointer) {
        switch pointer.kind {
        case .down:
            origin = pointer.globalLocation
            // A press already over — the release a sequence's second
            // gesture starts with — is not pressing.
            let pressing = !pointer.isOver
            if minimumDuration <= 0 {
                phase = .ended
                report(pressing)
            } else {
                phase = .possible
                timer.arm(seconds: minimumDuration, at: pointer.timeNanos)
                report(pressing)
            }
        case .moved:
            guard phase == .possible else { return }
            let location = pointer.globalLocation
            if max(abs(location.x - origin.x), abs(location.y - origin.y)) > maximumDistance {
                cancel()
            }
        case .up:
            // Released before the minimum duration: the press fails. Once it
            // has ended, the release adds nothing.
            if phase == .possible { cancel() }
        }
    }

    override func cancel() {
        timer.disarm()
        phase = .failed
        report(nil)
    }

    override var deadline: Int64? { phase == .possible ? timer.deadline : nil }
}
