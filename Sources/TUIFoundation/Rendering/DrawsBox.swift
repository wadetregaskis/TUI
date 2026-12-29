//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawsBox.swift
//
//  A view that draws a box round all it shows, whose top edge a detented
//  sheet's grabber can be; and the walk that finds one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// A view that draws a box round all it shows — a `Panel`, a `Dialog`, a
/// `.border()`, a `GroupBox` with no label — so that a detented sheet's
/// grabber goes into the box's top edge (`SheetGrabber`) rather than on a row
/// above it.
///
/// A promise about the usual case, not a guarantee: a style can draw no box.
/// The grabber reads the top row it is drawn over, and goes above it after
/// all where no box's edge is there.
///
/// The sheet asks before its content draws, as it draws the content a row
/// shorter for a grabber above it. A split view's divider asks what a pane
/// drew instead (`FrameBuffer.markDividerEdge(_:drawnIn:)`), so it finds a box
/// inside the app's own views, where this trait is not looked for.
@MainActor
package protocol DrawsBox {}

extension PresentationTraits {
    // One trait and one walk (FOLLOWUPS-1209): the sheet's grabber had a trait of
    // its own, `SheetContentDrawsBox`. The split view walked this one too, through
    // single-content wrappers, until PANEL-EDGE (2026-12-13) moved it onto the
    // marks a box leaves in its drawing.
    /// Whether `view` draws a box (``DrawsBox``): it, or the view inside the
    /// presentation-trait wrappers round it (``PresentationTraitWrapper``: a
    /// trait modifier, a view builder's `if`). A view of the app's own is not
    /// looked into, nor is a frame, a padding or another wrapper: the box must be
    /// the content's own outside, as a grabber that finds no box's edge on the
    /// top row goes above it after all, a row past the detent.
    @MainActor
    package static func drawsBox(_ view: any View) -> Bool {
        var current = view
        while true {
            if current is any DrawsBox { return true }
            guard let wrapper = current as? any PresentationTraitWrapper else { return false }
            current = wrapper.presentationTraitContent
        }
    }
}
