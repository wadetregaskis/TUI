//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawsBox.swift
//
//  A view that draws a box round all it shows, whose edge a split view's
//  divider beside it can be.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A view that draws a box round all it shows — a `Panel`, a `Dialog`, a
/// `.border()`, a `GroupBox` with no label — so that a split view's divider
/// beside it can be the box's edge rather than a rule of its own, as a
/// detented sheet's grabber is drawn into such a view's top edge
/// (``SheetContentDrawsBox``).
///
/// A promise about the usual case, not a guarantee: a box can hug content
/// narrower than its pane, or a style can draw none. The divider reads the
/// edge it is drawn over, and draws its own rule wherever no box's line is.
@MainActor
package protocol DrawsBox {}
