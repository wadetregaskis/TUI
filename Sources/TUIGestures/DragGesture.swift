//  🖥️ TUI — A Terminal UI framework for Swift
//  DragGesture.swift
//
//  SwiftUI's `DragGesture`, measured in cells, with a velocity read from the
//  times the terminal's motion reports arrive.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// Cells for points: §2.2 of `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
/// A gesture that follows the pointer while the mouse button is held down and
/// moved, reporting each step of the way.
///
/// Build the gesture, attach its callbacks, and hand it to a view with
/// ``View/gesture(_:including:)``:
///
/// ```swift
/// struct DragGestureView: View {
///     @State private var isDragging = false
///
///     var drag: some Gesture {
///         DragGesture()
///             .onChanged { _ in self.isDragging = true }
///             .onEnded { _ in self.isDragging = false }
///     }
///
///     var body: some View {
///         Text(isDragging ? "Dragging" : "Drag me")
///             .gesture(drag)
///     }
/// }
/// ```
///
/// The drag is the left mouse button, held and moved. It starts once the
/// pointer is `minimumDistance` cells from the press along either axis — at
/// the press itself when that is zero — and ends with the release, which
/// `onEnded` hears only if the drag started. Its value has SwiftUI's types,
/// measured in cells where SwiftUI's are in points. On a ``Canvas``, its
/// locations in the canvas's own space, and the translation and velocity made
/// from them, are in the units the canvas draws in, a column across and
/// ``EnvironmentValues/imageCellAspect`` down a row; `minimumDistance` is
/// cells there too.
nonisolated public struct DragGesture: Gesture {
    /// Where a drag has got to: where it began, where the pointer is now, and
    /// how fast it is moving.
    public struct Value: Equatable, Sendable {
        /// When the latest pointer report of the drag arrived.
        public var time: Date

        /// Where the pointer is now, in cells, or in a canvas's units on a
        /// ``Canvas``.
        public var location: CGPoint

        /// Where the pointer was pressed, in the units of ``location``.
        public var startLocation: CGPoint

        /// How fast the pointer is moving, in the units of ``location`` per
        /// second.
        ///
        /// Estimated from the times the terminal's motion reports arrived, as a
        /// Mac mouse's is from its events' timestamps: a least-squares fit of
        /// the moves of the last 100 ms, as UIKit's pan recognizer fits them.
        /// A pointer held still sends no reports, so the velocity is the last
        /// motion's — as macOS 15.8's is, measured.
        public internal(set) var velocity: CGSize

        /// How far the pointer has moved since the press: `location` less
        /// `startLocation`, axis by axis.
        public var translation: CGSize {
            CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
        }

        /// Where the drag would come to rest if the pointer were let go now:
        /// a quarter of a second on from `location` at the current
        /// `velocity`, the horizon SwiftUI's own `velocity` is defined
        /// against.
        public var predictedEndLocation: CGPoint {
            CGPoint(
                x: location.x + velocity.width * Self.predictionHorizon,
                y: location.y + velocity.height * Self.predictionHorizon)
        }

        /// The translation the drag would end with if the pointer were let go
        /// now, measured from `startLocation` to ``predictedEndLocation``.
        public var predictedEndTranslation: CGSize {
            let end = predictedEndLocation
            return CGSize(width: end.x - startLocation.x, height: end.y - startLocation.y)
        }

        /// How far ahead the prediction looks, in seconds. SwiftUI defines its
        /// velocity as four times the predicted end's distance from the
        /// location, so its prediction is a quarter-second one.
        static let predictionHorizon = 0.25
    }

    /// How far, in cells along either axis, the pointer must travel from the
    /// press before the drag begins.
    public var minimumDistance: CGFloat

    /// The space that the drag's locations are measured in.
    public var coordinateSpace: CoordinateSpace

    /// Makes a drag that begins once the pointer has moved `minimumDistance`
    /// cells, and that reports its locations in `coordinateSpace`.
    ///
    /// - Parameters:
    ///   - minimumDistance: How many cells, along either axis, the pointer
    ///     must move before the drag begins: one by default — the smallest
    ///     move a terminal reports, the nearest it comes to SwiftUI's ten
    ///     points.
    ///   - coordinateSpace: Where locations are measured from: `.local`, the
    ///     view's own top-left cell, or `.global`.
    public init(minimumDistance: CGFloat = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) {
        self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
    }

    // Owner's ruling of 2026-10-12: no deprecated SwiftUI API.
    /// Makes a drag whose coordinate space is given as a
    /// ``CoordinateSpace`` value — the form SwiftUI deprecated for the
    /// protocol one, internal here: what the public form builds by.
    ///
    /// - Parameters:
    ///   - minimumDistance: How many cells, along either axis, the pointer
    ///     must move before the drag begins.
    ///   - coordinateSpace: `.local` or `.global`.
    @_disfavoredOverload
    init(minimumDistance: CGFloat = 1, coordinateSpace: CoordinateSpace = .local) {
        self.minimumDistance = minimumDistance
        self.coordinateSpace = coordinateSpace
    }

    /// A drag is a primitive gesture, so it has no body.
    public typealias Body = Never

    @MainActor public static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Value> {
        let node = inputs.node { DragGestureNode() }
        node.minimumDistance = max(0, gesture.minimumDistance)
        node.coordinateSpace = gesture.coordinateSpace
        return _GestureOutputs(node)
    }
}

// MARK: - Recognizer

/// Recognizes a press moved at least a minimum distance, and follows it to
/// its release.
final class DragGestureNode: GestureNode<DragGesture.Value> {
    var minimumDistance: CGFloat = 1
    var coordinateSpace = CoordinateSpace.local

    private var start = CGPoint()
    /// The press in cells, which the minimum distance is counted in: on a
    /// canvas, whose locations are in its square units, too.
    private var startCell = CGPoint()
    private var velocity = CGSize()

    /// The press and the moves since, as far back as a fit reaches
    /// (``track(_:at:)``).
    private var samples: [DragSample] = []

    override func receive(_ input: GestureInput, deliver: Bool) {
        guard case .pointer(let pointer) = input else { return }
        let location = pointer.preciseLocation(in: coordinateSpace)
        switch pointer.kind {
        case .down:
            start = location
            startCell = pointer.preciseCellLocation(in: coordinateSpace)
            velocity = CGSize()
            samples.removeAll(keepingCapacity: true)
            samples.append(DragSample(time: pointer.timeNanos, location: location))
            if minimumDistance == 0 {
                phase = .active
                report(currentValue(at: location))
            } else {
                phase = .possible
                report(nil)
            }
        case .moved:
            guard phase == .possible || phase == .active else { return }
            track(location, at: pointer.timeNanos)
            if phase == .possible {
                let cell = pointer.preciseCellLocation(in: coordinateSpace)
                if max(abs(cell.x - startCell.x), abs(cell.y - startCell.y)) >= minimumDistance { phase = .active }
            }
            if phase == .active { report(currentValue(at: location)) }
        case .up:
            switch phase {
            case .active:
                track(location, at: pointer.timeNanos)
                phase = .ended
                report(currentValue(at: location))
            case .possible:
                cancel()
            default:
                break
            }
        }
    }

    override func cancel() {
        phase = .failed
        report(nil)
    }

    // Decisions B91: the velocity is a least-squares fit.
    /// Folds one report into the velocity. A report that did not move — a
    /// release where the last drag left the pointer — leaves it as it was.
    ///
    /// Otherwise the velocity is the least-squares slope of the press and
    /// the moves since, over the last ``DragSample/window`` up to this report.
    /// Anchored at the last report rather than at the
    /// clock, so a pointer held still keeps its velocity, which macOS 15.8
    /// was measured to do. A fit reads past several reports, so one pair of
    /// them close together cannot spike it: TUI stamps a report when it
    /// dispatches it, and reports the terminal sent over a frame and read at
    /// once arrive microseconds apart. When the window holds too little to
    /// fit — one report, after a pause; or a burst read at once and nothing
    /// before it — it reaches back to the report before it.
    private func track(_ location: CGPoint, at time: Int64) {
        guard let previous = samples.last, location != previous.location else { return }
        samples.append(DragSample(time: time, location: location))
        // What no later fit reaches: everything before the last report
        // older than the window, which a short window reaches back to.
        let horizon = time &- DragSample.window
        if let inside = samples.firstIndex(where: { $0.time >= horizon }), inside > 1 {
            samples.removeFirst(inside - 1)
        }
        if samples.count > DragSample.capacity { samples.removeFirst(samples.count - DragSample.capacity) }
        if let fitted = DragSample.fit(samples, horizon: horizon) { velocity = fitted }
    }

    private func currentValue(at location: CGPoint) -> DragGesture.Value {
        DragGesture.Value(time: Date(), location: location, startLocation: start, velocity: velocity)
    }
}

/// One report a drag's velocity is fitted to: when it arrived, and where.
struct DragSample {
    var time: Int64
    var location: CGPoint

    /// How far back a fit reads: 100 ms, UIKit's pan recognizer's window.
    static let window: Int64 = 100_000_000

    /// The shortest span of report times a fit is made over: reports closer
    /// together than 1 ms were read at once, not sent apart.
    static let minimumSpan: Int64 = 1_000_000

    /// The most reports kept: a terminal reporting a move per cell, across
    /// a fast drag, sends hundreds a second, and a fit over the last 64 of
    /// them is as good as one over 100 ms.
    static let capacity = 64

    /// The least-squares velocity of `samples`, in cells per second, over
    /// those at or after `horizon` — or, where those span less than
    /// ``minimumSpan``, over them and the one before. `nil` when even that
    /// spans no time at all.
    static func fit(_ samples: [Self], horizon: Int64) -> CGSize? {
        guard let last = samples.last else { return nil }
        var first = samples.firstIndex { $0.time >= horizon } ?? samples.count - 1
        if first > 0, last.time &- samples[first].time < minimumSpan { first -= 1 }
        let fitted = samples[first...]
        guard fitted.count >= 2 else { return nil }
        // Times in nanoseconds before the last report, so the sums stay
        // small whatever the clock reads, and whole numbers: a fit through
        // two reports comes out exact, 40 cells a second and not 39.999….
        let count = Double(fitted.count)
        var meanT = 0.0
        var meanX = 0.0
        var meanY = 0.0
        for sample in fitted {
            meanT += Double(sample.time &- last.time)
            meanX += sample.location.x
            meanY += sample.location.y
        }
        meanT /= count
        meanX /= count
        meanY /= count
        var spread = 0.0
        var alongX = 0.0
        var alongY = 0.0
        for sample in fitted {
            let t = Double(sample.time &- last.time) - meanT
            spread += t * t
            alongX += t * (sample.location.x - meanX)
            alongY += t * (sample.location.y - meanY)
        }
        guard spread > 0 else { return nil }
        return CGSize(width: alongX * 1_000_000_000 / spread, height: alongY * 1_000_000_000 / spread)
    }
}
