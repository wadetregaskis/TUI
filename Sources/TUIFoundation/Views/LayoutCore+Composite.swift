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

/// What a layout's subviews are drawn on: its size, and what becomes of one
/// that does not fit it.
struct LayoutCanvas {
    let width: Int
    let height: Int
    /// Whether it is drawn whole, past the edges, rather than cut at them: for
    /// a layout of no size (`_LayoutCore.placing(_:in:proposal:cache:)`).
    let drawsPast: Bool
}

@MainActor extension _LayoutCore {
    // Measured: `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutplace.out`.
    // Three overlapping subviews placed 0, 1, 2, or 2, 1, 0, or 1, 2, 0 are drawn in the content's order every
    // time, and `.zIndex(1)` on the first puts it on top. The owner's ruling (TUI-LAYOUT-ORDER, 2026-12-27):
    // z-index first, content order within one.
    /// `pictures`, each of `children`'s drawing at its place in `places` (a
    /// `nil` draws nothing), on `canvas`.
    ///
    /// While a subview is on its way to where the layout now places it under
    /// an animation, each is drawn where it is (`StackGlide`). Otherwise in
    /// ascending z-index, and within one in the order of the layout's content,
    /// as SwiftUI draws a layout's subviews: `turns` is each child's position
    /// in that content. The order the layout placed them in, which is the
    /// order of `children`, decides nothing here.
    ///
    /// A child that does not fit the canvas is cut at its edges, or drawn whole
    /// past them where the canvas says so.
    func composited(
        _ children: [ChildView], turns: [Int], pictures: [FrameBuffer?], at places: [ChildPlacement],
        departing: [ChildView], on canvas: LayoutCanvas, context: RenderContext
    ) -> FrameBuffer {
        // A layout that placed its subviews out of their order: put back in
        // it here, once, so the glide and the z-order below both go by it.
        // Most layouts place first to last, and pay one pass over `turns`.
        if !zip(turns, turns.dropFirst()).allSatisfy({ $0 < $1 }) {
            let inTurn = turns.indices.sorted { turns[$0] < turns[$1] }
            return composited(
                inTurn.map { children[$0] }, turns: inTurn.map { turns[$0] }, pictures: inTurn.map { pictures[$0] },
                at: inTurn.map { places[$0] }, departing: departing, on: canvas, context: context)
        }
        let (width, height) = (canvas.width, canvas.height)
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
            guard var rendered = pictures[index] else { continue }
            var at = (x: places[index].x, y: places[index].y)
            if canvas.drawsPast, !rendered.fits(at: at, inWidth: width, height: height) {
                let placement = rendered.splitPlacing(at: at, inWidth: width, height: height)
                // Before a later subview lands, which cuts what it covers of it.
                if !context.isMeasuring { result.overlays.append(contentsOf: placement.overflow) }
                (rendered, at) = (placement.inside, placement.insideOrigin)
            }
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
