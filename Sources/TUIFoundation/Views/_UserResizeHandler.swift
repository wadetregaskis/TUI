//  🖥️ TUI — A Terminal UI framework for Swift
//  _UserResizeHandler.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// Drives one user-resizable view: the arrow keys, and the drag anchor the
/// mouse path reads.
///
/// Deliberately the same shape as ``_SplitDividerHandler``, which has been
/// resizing split columns for longer: it records raw INTENT and lets the layout
/// clamp, which is what keeps the arrow keys stepping from the size actually on
/// screen rather than from a stored wish the layout never honoured.
final class _UserResizeHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused = true

    /// What the user has asked for, or `nil` while the layout's own size stands.
    var requestedWidth: Int?
    var requestedHeight: Int?

    /// The size the view rendered at last frame — the base a keyboard step
    /// moves from before anything has been requested.
    var currentWidth = 0
    var currentHeight = 0

    /// The size when the current drag began, or `nil` when none is in progress.
    var dragStartWidth: Int?
    var dragStartHeight: Int?

    /// Where the press landed, in the coordinates of the region that captured
    /// the gesture. Every later event in the gesture is localised to that same
    /// region, so the difference is the cell delta to apply — see
    /// `handleResizeEvent`.
    var dragOrigin: (x: Int, y: Int)?

    /// Whether the pointer is over one of the resize edges.
    var isHovered = false

    var axes: ResizableAxes = .all
    var widthBounds: ResizeBounds = .unbounded
    var heightBounds: ResizeBounds = .unbounded

    init(focusID: String) { self.focusID = focusID }

    /// As much as there is, on an axis with no maximum: what End asks for.
    var wholeWidth: Int { Int.max }
    var wholeHeight: Int { Int.max }

    /// The width a step or a drag moves from: what was asked for, else what is
    /// on screen, which is also what "as much as there is" came to.
    var baseWidth: Int { requestedWidth.flatMap { $0 < wholeWidth ? $0 : nil } ?? currentWidth }
    var baseHeight: Int { requestedHeight.flatMap { $0 < wholeHeight ? $0 : nil } ?? currentHeight }

    // A step up from as much as there is leaves it at that, so that the view
    // still fills a terminal made larger later.

    func resizeWidth(by delta: Int) {
        guard axes.contains(.horizontal) else { return }
        if delta > 0, let requestedWidth, requestedWidth >= wholeWidth { return }
        requestedWidth = widthBounds.clamping(baseWidth + delta)
    }

    func resizeHeight(by delta: Int) {
        guard axes.contains(.vertical) else { return }
        if delta > 0, let requestedHeight, requestedHeight >= wholeHeight { return }
        requestedHeight = heightBounds.clamping(baseHeight + delta)
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        // Shift is the "further" modifier everywhere else that steps a value
        // (the split divider, Stepper, Slider), so it is five here too.
        let step = event.shift ? 5 : 1
        switch event.key {
        case .left: resizeWidth(by: -step)
        case .right: resizeWidth(by: step)
        case .up: resizeHeight(by: -step)
        case .down: resizeHeight(by: step)
        // With no height to change, the page keys pass on, to the scroll view
        // round it.
        case .pageUp, .pageDown:
            guard axes.contains(.vertical) else { return false }
            resizeHeight(by: event.key == .pageUp ? -5 : 5)
        case .home:
            if axes.contains(.horizontal) { requestedWidth = widthBounds.minimum }
            if axes.contains(.vertical) { requestedHeight = heightBounds.minimum }
        case .end:
            // No maximum means "as much as the layout will give", which the
            // clamp downstream resolves — asking for `Int.max` is how you say
            // that without inventing a number here.
            if axes.contains(.horizontal) { requestedWidth = widthBounds.maximum ?? wholeWidth }
            if axes.contains(.vertical) { requestedHeight = heightBounds.maximum ?? wholeHeight }
        case .escape:
            // Back to the size the layout wanted. Nothing else clears these:
            // a resize is meant to persist, so there has to be one gesture that
            // says "never mind".
            guard requestedWidth != nil || requestedHeight != nil else { return false }
            requestedWidth = nil
            requestedHeight = nil
        default:
            return false
        }
        return true
    }
}
