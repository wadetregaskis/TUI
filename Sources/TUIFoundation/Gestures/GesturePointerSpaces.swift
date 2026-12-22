//  🖥️ TUI — A Terminal UI framework for Swift
//  GesturePointerSpaces.swift
//
//  Which named coordinate spaces a gesture reports pointer locations in, so
//  the view it is attached to can be found in them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIView

// MARK: - Reporting

/// A gesture that reports pointer locations in a coordinate space of its own
/// choosing — `DragGesture`, `SpatialTapGesture` — or one made of such
/// gestures, which reports what its parts do.
///
/// A location in the view's own space or the global one is arithmetic on the
/// event. One in a NAMED space (`.named(_:)`, `.scrollView`) needs to know
/// where the view is in that space, which only the view that owns the space
/// can say: the attachment stamps a geometry marker for the owner to find
/// (`GeometryCoordinator`), and the location is converted with what the owner
/// found when the frame the event arrives over was drawn.
@MainActor
protocol PointerSpaceReporting {
    /// The spaces this gesture's parts report locations in.
    var pointerSpaces: [CoordinateSpace] { get }
}

/// The spaces `gesture` reports locations in, none if it reports none: a gesture
/// of the app's own reports what its `body` does.
@MainActor
func pointerSpaces<G: Gesture>(of gesture: G) -> [CoordinateSpace] {
    if let reporting = gesture as? any PointerSpaceReporting { return reporting.pointerSpaces }
    return G.Body.self == Never.self ? [] : pointerSpaces(of: gesture.body)
}

/// The named spaces `gesture` reports locations in — what its attachment must
/// be found in.
@MainActor
func namedPointerSpaces(of spaces: [CoordinateSpace]) -> [CoordinateSpace] {
    var named: [CoordinateSpace] = []
    for space in spaces {
        guard case .named = space, !named.contains(space) else { continue }
        named.append(space)
    }
    return named
}

@MainActor extension DragGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { [coordinateSpace] }
}

@MainActor extension SpatialTapGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { [coordinateSpace] }
}

@MainActor extension SimultaneousGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: first) + TUIFoundation.pointerSpaces(of: second) }
}

@MainActor extension SequenceGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: first) + TUIFoundation.pointerSpaces(of: second) }
}

@MainActor extension ExclusiveGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: first) + TUIFoundation.pointerSpaces(of: second) }
}

@MainActor extension _EndedGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: content) }
}

@MainActor extension _ChangedGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: content) }
}

@MainActor extension _MapGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: content) }
}

@MainActor extension _ModifiersGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: content) }
}

@MainActor extension GestureStateGesture: PointerSpaceReporting {
    var pointerSpaces: [CoordinateSpace] { TUIFoundation.pointerSpaces(of: base) }
}

@MainActor extension AnyGesture: PointerSpaceReporting {}

extension Optional: PointerSpaceReporting where Wrapped: Gesture {
    var pointerSpaces: [CoordinateSpace] {
        switch self {
        case .some(let wrapped): TUIFoundation.pointerSpaces(of: wrapped)
        case .none: []
        }
    }
}
