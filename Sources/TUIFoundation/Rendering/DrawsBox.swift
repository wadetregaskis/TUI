//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawsBox.swift
//
//  A view that draws a box round all it shows, whose edge a detented sheet's
//  grabber, or a split view's divider beside it, can be; and the one walk
//  that finds one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// A view that draws a box round all it shows — a `Panel`, a `Dialog`, a
/// `.border()`, a `GroupBox` with no label — so that what would draw a rule
/// against it can use the box's edge instead: a detented sheet's grabber goes
/// into the box's top edge (`SheetGrabber`), and a split view's divider beside
/// it is the box's side (`SplitDividerJoin`).
///
/// A promise about the usual case, not a guarantee: a box can hug content
/// smaller than the space it is given, or a style can draw none. Each user
/// reads the edge it is drawn over, and draws its own rule wherever no box's
/// line is.
@MainActor
package protocol DrawsBox {}

// One trait and one walk for both of the box's users (FOLLOWUPS-1209): the
// sheet's grabber had a trait of its own, `SheetContentDrawsBox`, and its own
// walk, beside the split view's.
/// Whether `view` draws a box (``DrawsBox``): it, or the view inside the
/// presentation-trait wrappers round it (``PresentationTraitWrapper``: a
/// trait modifier, a view builder's `if`) and, with
/// `throughSingleContentWrappers`, inside the wrappers that hold one view (a
/// frame, a padding, an environment modifier). A view of the app's own is not
/// looked into: the box must be written where it is asked about.
///
/// A split view looks through the single-content wrappers, as it reads its
/// divider's edge back cell by cell and draws its rule wherever a padding
/// stands between the box and the divider. A sheet does not: a grabber that
/// finds no box's edge on the top row goes above it after all, a row past the
/// detent, so the box must be the content's own outside.
@MainActor
package func drawsBox(_ view: any View, throughSingleContentWrappers: Bool) -> Bool {
    var current = view
    while true {
        if current is any DrawsBox { return true }
        if let wrapper = current as? any PresentationTraitWrapper {
            current = wrapper.presentationTraitContent
        } else if throughSingleContentWrappers, let wrapper = current as? any SingleContentWrapper {
            current = wrapper.wrappedContent
        } else {
            return false
        }
    }
}
