//  🖥️ TUI — A Terminal UI framework for Swift
//  AxisDragGesture.swift
//
//  A drag along one axis that gives up the moment the pointer goes the other
//  way first, so that what lies under it still hears clicks and drags across;
//  and the filing of a gesture over some of a container's content's cells.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIView

/// A drag along `axis` alone, in whole cells: it begins once the pointer has
/// moved a cell along `axis` at least as far as across it, and fails — giving
/// the press to whatever is ranked after it — when the pointer first moves
/// further across, or is let go without moving.
///
/// What a split view's divider files over a header row it is drawn as: a drag
/// up or down moves the divider, and a click on a title, or a drag along the
/// header, is the header's (``fileHandleGesture(_:key:over:pointerShape:into:context:)``).
nonisolated package struct AxisDragGesture: Gesture {
    package typealias Value = DragGesture.Value
    package typealias Body = Never

    /// The axis the drag follows.
    package var axis: Axis

    package init(axis: Axis) {
        self.axis = axis
    }

    @MainActor package static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Value> {
        let node = inputs.node { AxisDragGestureNode() }
        node.axis = gesture.axis
        return _GestureOutputs(node)
    }
}

/// Recognizes a press moved along one axis, and follows it to its release.
final class AxisDragGestureNode: GestureNode<DragGesture.Value> {
    var axis = Axis.vertical
    private var start = CGPoint()

    override func receive(_ input: GestureInput, deliver: Bool) {
        guard case .pointer(let pointer) = input else { return }
        let cell = pointer.location(in: .local)
        let location = CGPoint(x: Double(cell.x), y: Double(cell.y))
        switch pointer.kind {
        case .down:
            start = location
            phase = .possible
            report(nil)
        case .moved:
            if phase == .possible {
                let dx = abs(location.x - start.x)
                let dy = abs(location.y - start.y)
                let (along, across) = axis == .vertical ? (dy, dx) : (dx, dy)
                // A diagonal first step counts as along: a drag across a
                // header keeps to its row far more surely than a drag down
                // keeps to its column.
                if along >= 1, along >= across {
                    phase = .active
                } else if across >= 1 {
                    cancel()
                    return
                }
            }
            if phase == .active { report(value(at: location)) }
        case .up:
            switch phase {
            case .active:
                phase = .ended
                report(value(at: location))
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

    private func value(at location: CGPoint) -> DragGesture.Value {
        DragGesture.Value(time: Date(), location: location, startLocation: start, velocity: CGSize())
    }
}

// MARK: - Filing over a container's content

extension FrameBuffer {
    /// Files `gesture` over `rect` of this buffer, ahead of everything it
    /// already holds there, as ``View/highPriorityGesture(_:including:)`` files
    /// one over a view: a handle a container draws over its content's own cells —
    /// a split view's divider over the header row below it.
    ///
    /// The gesture is in front of the content's controls in the gesture arena, so
    /// it decides a press first, and the controls hear the press only once it
    /// gives up: a gesture that gives up early (``AxisDragGesture``) leaves them
    /// their clicks and drags. With `pointerShape`, the region shows it wherever
    /// the content under it shows none of its own.
    ///
    /// Its recognisers are kept at `key` in the context's state storage. Nothing
    /// is filed while measuring, and a disabled view files the gesture as disabled,
    /// as an attached one does.
    @MainActor
    package mutating func fileHandleGesture(
        _ gesture: some Gesture, key: StateStorage.StateKey, over rect: (x: Int, y: Int, width: Int, height: Int),
        pointerShape: PointerShape?, context: RenderContext
    ) {
        guard !context.isMeasuring, rect.width > 0, rect.height > 0,
            let dispatcher = context.environment.mouseEventDispatcher, let storage = context.stateStorage
        else { return }
        let owner = ObjectIdentifier(type(of: gesture))
        guard context.environment.isEnabled else {
            let existing: StateBox<GestureParticipants>? = storage.existingStorage(for: key)
            if let participant = existing?.value.existingParticipant(for: owner) {
                dispatcher.fileDisabledGesture(participant, in: context)
            }
            return
        }
        let box: StateBox<GestureParticipants> = storage.storage(for: key, default: GestureParticipants())
        let participant = box.value.participant(for: owner)
        participant.update(gesture)
        let content = hitTestRegions
        let role = GestureRole(
            participant: participant, priority: .high, disablesSubviews: false, subtree: Set(content.map(\.handlerID)))
        let id = dispatcher.registerGesture(in: context, role)
        if let pointerShape {
            dispatcher.fileControlPointerShape(pointerShape, for: id, in: context)
            dispatcher.fileSeeThroughPointerShapes(for: id, over: content, in: context, always: true)
        }
        hitTestRegions.append(
            HitTestRegion(offsetX: rect.x, offsetY: rect.y, width: rect.width, height: rect.height, handlerID: id))
    }
}
