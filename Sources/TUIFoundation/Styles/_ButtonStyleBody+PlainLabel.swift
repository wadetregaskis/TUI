//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+PlainLabel.swift
//
//  Whether a plain face's `@ViewBuilder` label fills its offer, asked of the
//  label as the face draws it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension _ButtonStyleBody {
    /// Whether a plain face's label fills its offer, asked of the label as
    /// ``renderViewLabel(_:context:)`` draws it: under the ink it is drawn in
    /// (and, where the label breathes, the picture hold), so the probe is as
    /// many environment applications deep as the drawing. Asked of the bare
    /// label it was one or two shallower, and a link's erased label noted its
    /// type at depths the drawing did not, so with `AnyView`s nested in it a
    /// probe's note was the drawing's other one (HUNT-DEPTH, 2026-12-05). The
    /// colour is the resting one: it changes the cells' ink, never their count.
    func plainLabelFills(
        _ labelView: AnyView, proposal: ProposedViewSize, context measureContext: RenderContext
    ) -> Bool {
        let labelContext = plainLabelContext(labelView, context: measureContext)
        let ink = viewLabelInk(context: measureContext)
        guard appearance.indicatesFocusInLabel else {
            return drawnViewFills(
                labelView.foregroundStyle(ink.label), width: labelContext.availableWidth, proposal: proposal,
                context: labelContext)
        }
        let resting = BorderRenderer.breathEnds(from: ink.label, on: ink.surface).bright
        return drawnViewFills(
            labelView.breathingForegroundStyle(resting, holdingPicturesAt: resting),
            width: labelContext.availableWidth, proposal: proposal, context: labelContext)
    }
}
