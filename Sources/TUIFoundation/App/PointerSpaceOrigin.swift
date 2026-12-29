//  🖥️ TUI — A Terminal UI framework for Swift
//  PointerSpaceOrigin.swift
//
//  Where a view handling the pointer is in the coordinate space it was asked
//  to report locations in, and an event's location measured there.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIView

/// How a pointer location measured from a view's own top-left becomes one in
/// another space, at the time an event arrives.
///
/// Made each frame by the view handling the pointer — a gesture's attachment,
/// `onContinuousHover`, `onMouseEvent` — for the space it was asked to report
/// in: nothing for `.local`; the region's composited origin for `.global`
/// (`RegionOrigin`); for a named space, where the space's owner found the
/// view's geometry marker (`GeometryAsk`, role `.pointer`). A name nothing
/// declared around the view is answered in the global space, as SwiftUI's is
/// — and so is a name no owner has found the view in, its marker dropped on
/// the way up (a `Table` cell): the global space,
/// for hover and mouse handlers as for a gesture (`GesturePointer`), never the
/// view's own.
package final class PointerSpaceOrigin {
    private let region: RegionOrigin?
    private let ask: GeometryAsk?

    /// - Parameters:
    ///   - spaces: The named spaces to find the view in.
    ///   - global: Whether `.global` is asked too.
    package init?(named spaces: [CoordinateSpace], global: Bool, context: RenderContext) {
        guard let dispatcher = context.environment.mouseEventDispatcher, global || !spaces.isEmpty else {
            return nil
        }
        // For `.global`, and for a named space's fallback to it — which a
        // handler that says where its region is (`handlerID`) can answer; a
        // gesture's locations fall back through `GesturePointer` instead.
        region = global || !spaces.isEmpty ? RegionOrigin(dispatcher: dispatcher) : nil
        if !spaces.isEmpty, let ask = context.makeGeometryAsk(role: .pointer) {
            for space in spaces { ask.want(space) }
            // The same frame's answer, for a gesture (`location(ofGlobal:in:)`).
            ask.want(.global)
            self.ask = ask
            // The ask is made afresh each frame, and an event converts with
            // the frame's own: a memo serving this view's subtree would hand
            // the next event a stale one, so nothing above may keep it.
            context.environment.volatileReadTracker?.recordUnkeyedRead()
        } else {
            self.ask = nil
        }
    }

    /// The id of the region whose composited origin is the global answer.
    package var handlerID: HitTestRegion.HandlerID? {
        get { region?.handlerID }
        set { region?.handlerID = newValue }
    }

    /// Registers the named spaces' ask and stamps the view's marker, once the
    /// view has rendered into `buffer`.
    package func stamp(into buffer: inout FrameBuffer, context: RenderContext) {
        guard let ask else { return }
        ask.finishRecording(size: buffer.cellSize)
        if context.geometryCoordinator?.register(ask) == true {
            buffer.hitTestRegions.append(.geometryMarker(ask.id))
        }
    }

    /// What to add to a point measured from the view's top-left to measure it
    /// in `space` instead — for a named space no owner found the view in, the
    /// global space's, when the handler said which region is the view's —
    /// and `nil` when nothing says.
    package func offset(in space: CoordinateSpace) -> CellPoint? {
        switch space {
        case .local:
            return CellPoint(x: 0, y: 0)
        case .global:
            return globalOffset
        case .named:
            return ask?.observation(in: space)?.origin ?? globalOffset
        }
    }

    /// Where a point in the global space is in `space`, a named one, as of the
    /// frame that last drew the view — `nil` when no frame has found the view.
    ///
    /// For a gesture, whose locations in the view's own space are measured
    /// from where the view was at the press. A view can move while it's
    /// dragged, so ``offset(in:)``, where it is now, doesn't go with those.
    package func location(ofGlobal point: CellPoint, in space: CoordinateSpace) -> CellPoint? {
        guard let view = ask?.observation(in: space)?.origin, let global = ask?.observation(in: .global)?.origin
        else { return nil }
        return CellPoint(x: point.x - global.x + view.x, y: point.y - global.y + view.y)
    }

    /// The region's composited origin, once a handler has said which region
    /// is the view's.
    private var globalOffset: CellPoint? {
        guard let region, region.handlerID != nil else { return nil }
        let origin = region.offset
        return CellPoint(x: origin.x, y: origin.y)
    }
}

/// Where `event`, measured from its region's top-left, is in `space`: moved by
/// where `origin` found the region's view there (the global space for a name
/// no owner found it in) — or left where it is when nothing says, a handler
/// with no region to measure from. In `.local`, a row is `localUnitsPerRow`
/// of the view's units: a canvas's square ones (``FrameBuffer/canvasUnitsPerRow``),
/// otherwise one, a cell; every other space is another view's, in cells.
func pointerLocation(
    of event: MouseEvent, in space: CoordinateSpace, origin: PointerSpaceOrigin?, localUnitsPerRow: Double = 1
) -> CGPoint {
    let cell = pointerCell(of: event, in: space, origin: origin)
    let y = Double(cell.y) + event.subcellY
    return CGPoint(x: Double(cell.x) + event.subcellX, y: space == .local ? y * localUnitsPerRow : y)
}

/// The cell of ``pointerLocation(of:in:origin:)``.
func pointerCell(of event: MouseEvent, in space: CoordinateSpace, origin: PointerSpaceOrigin?) -> CellPoint {
    guard space != .local, let offset = origin?.offset(in: space) else {
        return CellPoint(x: event.x, y: event.y)
    }
    return CellPoint(x: event.x + offset.x, y: event.y + offset.y)
}

extension CoordinateSpace {
    /// Whether this is a named space — one a view declared, or a scroll view's.
    var isNamed: Bool {
        if case .named = self { return true }
        return false
    }
}
