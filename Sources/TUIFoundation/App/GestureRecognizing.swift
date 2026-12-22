//  🖥️ TUI — A Terminal UI framework for Swift
//  GestureRecognizing.swift
//
//  What the gesture arena knows of a gesture: the reports and ticks it feeds
//  one, the phase it reads back, and how it ranks. The gestures themselves,
//  and their recognizers, are built on this.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Phase

/// Where a recognizer is in one gesture.
package enum GesturePhase: Equatable {
    /// Not engaged: no press has started it, or it finished and nothing new
    /// has begun.
    case idle

    /// Engaged and undecided. It may already have a value to report —
    /// a long press is `true` from the moment the button goes down — but it
    /// has not recognized, so it does not yet keep another gesture from
    /// recognizing.
    case possible

    /// Recognized and still going: a drag past its minimum distance. It
    /// claims the pointer from the gestures it takes precedence over.
    case active

    /// Succeeded. Terminal until the next press starts it again.
    case ended

    /// Failed or was cancelled. Terminal until the next press.
    case failed

    /// Whether the gesture is over, one way or the other.
    package var isTerminal: Bool { self == .ended || self == .failed }

    /// Whether the gesture has recognized, which is what takes the pointer
    /// away from every gesture it takes precedence over.
    package var hasRecognized: Bool { self == .active || self == .ended }
}

// MARK: - Input

/// One pointer report, in the cells of the view the gesture is attached to.
package struct GesturePointer {
    package enum Kind: Equatable {
        case down
        case moved
        case up
    }

    package var kind: Kind

    /// Where the pointer is, measured from the view's own top-left cell.
    package var location: CellPoint

    /// Where the pointer is, measured from the terminal's top-left cell.
    package var globalLocation: CellPoint

    /// The modifier keys the terminal reported with the event.
    package var modifiers: EventModifiers

    /// When the report arrived, on the run loop's monotonic clock.
    package var timeNanos: Int64

    /// Whether the pointer is over the view.
    package var isInside: Bool

    /// How far across its cell the pointer is, on a terminal that reports it.
    package var subcell = CGSize()

    /// Whether this press is already over: the press ``asDown`` makes of a
    /// release. A long press reads it as not pressing.
    package var isOver = false

    /// Where the view is in the named spaces its gesture reports locations
    /// in, as of the frame the event arrived over — `nil` when it reports in
    /// none.
    package var spaceOrigin: PointerSpaceOrigin?

    /// This report, standing in for a press: how the second gesture of a
    /// sequence takes the event that ended the first, or the first event
    /// after a first that ended on its clock. A release makes a press that
    /// is already over (``isOver``), and so does a press that already was:
    /// a sequence that is itself a second part hands its own second part the
    /// over press it was handed. Measured on macOS 15.8, a tap before a
    /// sequence of two zero-duration long presses ends both `false`; a press
    /// made live again ended the second `true`.
    package var asDown: Self {
        var down = self
        down.kind = .down
        down.isOver = isOver || kind == .up
        return down
    }

    /// The location in the requested coordinate space.
    ///
    /// A named space is the location moved by where the view's owner found the
    /// view in that space; a name nothing declared is the global space, as in
    /// SwiftUI — which is also the answer before any frame has found the view.
    package func location(in space: CoordinateSpace) -> CellPoint {
        switch space {
        case .local:
            return location
        case .global:
            return globalLocation
        case .named:
            guard let offset = spaceOrigin?.offset(in: space) else { return globalLocation }
            return CellPoint(x: location.x + offset.x, y: location.y + offset.y)
        }
    }

    /// How many units of the view's own space a row is: 1, a cell, except on a
    /// canvas, whose units are square (``FrameBuffer/canvasUnitsPerRow``).
    package var localUnitsPerRow = 1.0

    /// The location in the requested coordinate space, as a gesture reports it
    /// to the app: in the view's own units for `.local` — a canvas's are
    /// square — and in cells for every other space, each another view's. A
    /// recognizer's own decisions go by cells (``location(in:)``,
    /// ``preciseCellLocation(in:)``).
    package func preciseLocation(in space: CoordinateSpace) -> CGPoint {
        let cells = preciseCellLocation(in: space)
        guard space == .local else { return cells }
        return CGPoint(x: cells.x, y: cells.y * localUnitsPerRow)
    }

    /// The location in the requested coordinate space in cells, with the
    /// fraction of its cell: what a distance is measured in, on a canvas too.
    package func preciseCellLocation(in space: CoordinateSpace) -> CGPoint {
        let cell = location(in: space)
        return CGPoint(x: Double(cell.x) + subcell.width, y: Double(cell.y) + subcell.height)
    }
}

/// What a recognizer is fed: a pointer report, or the passing of time.
package enum GestureInput {
    case pointer(GesturePointer)

    /// The frame clock has reached this instant — what ends a long press, and
    /// what fails a tap waiting for a second click that never came.
    case tick(Int64)
}

// MARK: - What the arena arbitrates

/// A recognizer as the arena sees it: everything the arbitration between
/// gestures needs, none of which depends on the gesture or its value. The
/// recognizers themselves are the gestures' (`GestureNodeBase`).
@MainActor
package protocol GestureRecognizing: AnyObject {
    /// Where the gesture is.
    var phase: GesturePhase { get }

    /// The next instant the recognizer has to be told about, if any — a long
    /// press's minimum duration, a tap's wait for its next click.
    var deadline: Int64? { get }

    /// Feeds one input to the recognizer.
    ///
    /// - Parameters:
    ///   - input: The pointer report or clock tick.
    ///   - deliver: Whether the gesture's callbacks may run. `false` while a
    ///     gesture that takes precedence over this one is still undecided:
    ///     the recognizer keeps up, and holds what it would have reported
    ///     until ``flush()``.
    func receive(_ input: GestureInput, deliver: Bool)

    /// Runs what was held back while delivery was off, as of the current
    /// state: the value it has now, or its end.
    func flush()

    /// Ends the gesture without success: another gesture recognized ahead of
    /// it, its view went away, or its press was given to something else. A
    /// `@GestureState` it updated resets.
    func cancel()
}

/// One attached gesture as the arena sees it: who it is from frame to frame
/// (its identity as an object), and the recognizer it reports through.
@MainActor
package protocol GestureParticipating: AnyObject {
    /// The recognizer for the gesture as of the last frame that rendered it.
    var root: (any GestureRecognizing)? { get }

    /// Where the gesture's view is in the named spaces it reports locations
    /// in, as of the last frame that drew it — `nil` when it reports in none.
    var pointerSpaces: PointerSpaceOrigin? { get }

    /// How many units of the view's own space a row is, as of the last frame
    /// that drew it (``GesturePointer/localUnitsPerRow``).
    var localUnitsPerRow: Double { get }
}

/// How an attached gesture ranks against the gestures of the view it is
/// attached to.
package enum GesturePriority: Equatable {
    /// Below them: they go first, and it gets the pointer if they fail.
    case normal

    /// Above them: it goes first, and they get the pointer if it fails.
    case high

    /// Beside them: it sees every event whatever they do, and they whatever
    /// it does.
    case simultaneous
}
