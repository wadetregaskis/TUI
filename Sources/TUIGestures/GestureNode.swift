//  🖥️ TUI — A Terminal UI framework for Swift
//  GestureNode.swift
//
//  The recognizers a gesture is built into. A `Gesture` is a value rebuilt
//  with its view every frame; its recognizer is the object that remembers
//  where the pointer went between them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - Recognizers

/// The type-erased half of a recognizer: what the arena needs of it
/// (``GestureRecognizing``), and what a gesture made of others needs of its
/// parts, none of which depends on the value type.
@MainActor
class GestureNodeBase: GestureRecognizing {
    /// Where the gesture is.
    var phase = GesturePhase.idle

    /// Bumped each time the recognizer computes its value afresh, so a wrapper
    /// can tell a new report from the one it already acted on — including a
    /// value equal to the last one, which `updating(_:body:)` still hears.
    var version = 0

    /// Feeds one input to the recognizer.
    ///
    /// - Parameters:
    ///   - input: The pointer report or clock tick.
    ///   - deliver: Whether the gesture's callbacks may run. `false` while a
    ///     gesture that takes precedence over this one is still undecided:
    ///     the recognizer keeps up, and holds what it would have reported
    ///     until ``flush()``.
    func receive(_ input: GestureInput, deliver: Bool) {}

    /// Runs what was held back while delivery was off, as of the current
    /// state: the value it has now, or its end.
    func flush() {}

    /// Ends the gesture without success: another gesture recognized ahead of
    /// it, its view went away, or its press was given to something else. A
    /// `@GestureState` it updated resets.
    func cancel() {
        phase = .failed
    }

    /// The next instant the recognizer has to be told about, if any — a long
    /// press's minimum duration, a tap's wait for its next click.
    var deadline: Int64? { nil }

    /// Starts a fresh gesture if the last one is over, as the press that
    /// begins a new one does.
    func beginIfFinished() {
        if phase == .idle || phase.isTerminal { phase = .possible }
    }
}

/// A recognizer that reports values of type `Value`.
@MainActor
class GestureNode<Value>: GestureNodeBase {
    /// The value the gesture currently reports: provisional while it is
    /// possible, its last while active, its final once ended. `nil` when it
    /// has nothing to report.
    var value: Value?

    /// Records a newly computed value.
    func report(_ newValue: Value?) {
        value = newValue
        version &+= 1
    }
}

// MARK: - Cache

/// The recognizers of one attached gesture, kept between frames by their place
/// in the gesture tree.
///
/// Each build of the gesture value — the latest frame's, when the arena next
/// looks (``GestureParticipant``) — is handed the recognizers the last build
/// left; a place whose gesture changed type gets a new one, and a place no
/// longer visited drops its recognizer at the end of the build.
@MainActor
final class GestureNodeCache {
    private struct Key: Hashable {
        let path: Int
        let type: ObjectIdentifier
    }

    private var nodes: [Key: GestureNodeBase] = [:]
    private var visited: [Key: GestureNodeBase] = [:]

    func node<Node: GestureNodeBase>(at path: Int, _ make: () -> Node) -> Node {
        let key = Key(path: path, type: ObjectIdentifier(Node.self))
        let node = (nodes[key] as? Node) ?? make()
        visited[key] = node
        return node
    }

    /// Ends a build: what this build's gesture visited is what the next build
    /// will find.
    func commit() {
        swap(&nodes, &visited)
        visited.removeAll(keepingCapacity: true)
    }
}
