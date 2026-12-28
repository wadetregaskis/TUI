//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutCore+Composite.swift
//
//  How `_LayoutCore` draws what its subviews drew at the places its layout
//  gave them: through the glide while one is on its way, else in z-order.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

@MainActor extension _LayoutCore {
    // Within one z-index SwiftUI draws in the order of the layout's content, whatever order the
    // subviews were placed in (measured: `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED,
    // LAYOUT-ORDER)/layoutplace.out`). TUI's placement order is recorded as deviation L24 and awaits the owner.
    /// `pictures`, each of `children`'s drawing at its place in `places` (a
    /// `nil` draws nothing), on a canvas `width` by `height`.
    ///
    /// While a subview is on its way to where the layout now places it under
    /// an animation, each is drawn where it is (`StackGlide`). Otherwise in
    /// ascending z-index, as SwiftUI draws a layout's subviews, and placement
    /// order within one; the placement order alone where none has one.
    func composited(
        _ children: [ChildView], pictures: [FrameBuffer?], at places: [ChildPlacement], departing: [ChildView],
        width: Int, height: Int, context: RenderContext
    ) -> FrameBuffer {
        if let gliding = context.glidingStackBuffer(
            children, buffers: pictures, at: places, departing: departing, width: width, height: height)
        {
            return gliding
        }
        // A blank canvas at the size the layout reported, so an arrangement
        // that leaves gaps keeps them — and so the measure it just gave its
        // parent is the size it actually occupies.
        var result = FrameBuffer(emptyWithWidth: width, height: height)
        var drawingOrder = Array(children.indices)
        if children.contains(where: { $0.zIndex != 0 }) {
            drawingOrder.sort { (children[$0].zIndex, $0) < (children[$1].zIndex, $1) }
        }
        let composite = CompositeEnvironment(context.environment)
        var showingThrough: [AnimatedCellRun] = []
        var laid = LaidLayers()
        for index in drawingOrder {
            guard let rendered = pictures[index] else { continue }
            let at = (x: places[index].x, y: places[index].y)
            // In place: `composited` rebuilds every line of the canvas per
            // call, so folding n children through it is n × canvas even though
            // each child covers a couple of rows. One that lands on another is
            // laid only where it draws, as a `ZStack`'s layers are.
            if laid.add(rendered, at: at) {
                showingThrough += result.runsShowingThrough(rendered, at: at, whereItDraws: true)
                result.composite(drawnCellsOf: rendered, at: at, in: composite)
            } else {
                result.compositeCarryingClaimsOverNothing(with: rendered, at: at, in: composite)
            }
        }
        // An earlier subview's runs a later one shows the field of, whose frames turn
        // it: punched under the later one, they ask for a render at their steps.
        if !showingThrough.isEmpty {
            context.requestWake(
                token: "layout-base-run-\(context.identity.path)",
                forNextStepOf: showingThrough.map { ($0.clock, $0.frameTicks) })
        }
        return result
    }
}
