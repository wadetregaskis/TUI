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

    /// Where the app keeps the size, if it does: `nil` for a view that keeps
    /// its own, in ``requestedWidth`` and ``requestedHeight``. Those are then a
    /// copy of the app's, taken as each frame is drawn and each gesture begins
    /// (``takeSize()``), and given back as they change (``storeSize()``).
    var size: Binding<ProposedViewSize>?

    /// Told `true` as the user begins to resize the view, and `false` as they
    /// finish.
    var onEditingChanged: ((Bool) -> Void)?

    /// What was asked for when the edit under way began, for Escape to put
    /// back; `nil` with none under way.
    private var sizeBeforeEditing: ProposedViewSize?

    /// What has been asked for of each axis.
    var request: ProposedViewSize { ProposedViewSize(width: requestedWidth, height: requestedHeight) }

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

    /// The window's size, less any bars across it.
    var windowWidth = 80
    var windowHeight = 24

    /// As much as there is, on an axis with no maximum: what End asks for, and
    /// the most an arrow or a drag does. An app that keeps the size is given a
    /// number it can use: the window's.
    var wholeWidth: Int { size == nil ? Int.max : max(windowWidth, widthBounds.minimum) }
    var wholeHeight: Int { size == nil ? Int.max : max(windowHeight, heightBounds.minimum) }

    /// The room the view was given in the last frame. A size asked for past
    /// it stays asked for, so that the view grows into a terminal made larger.
    var offeredWidth = Int.max
    var offeredHeight = Int.max

    /// The room the last measure since the last frame gave it.
    private var measuredRoom: (width: Int, height: Int)?

    /// Takes the room a measure gives: a stack draws the view in no more than
    /// it took when measured, and measures it last in the room the views
    /// beside it leave.
    func noteMeasured(width: Int, height: Int) { measuredRoom = (width, height) }

    /// Settles the room for the frame being drawn in a `width` by `height`
    /// place of a window `windowWidth` by `windowHeight`. Where nothing
    /// measured the view and the window is the size it was, a stack kept the
    /// size it measured before, and the room is as it was.
    func settleRoom(width: Int, height: Int, windowWidth: Int, windowHeight: Int) {
        let kept = (windowWidth, windowHeight) == (self.windowWidth, self.windowHeight) && offeredWidth != .max
        let room = measuredRoom ?? (kept ? (offeredWidth, offeredHeight) : (0, 0))
        (offeredWidth, offeredHeight) = (max(width, room.width), max(height, room.height))
        (self.windowWidth, self.windowHeight) = (windowWidth, windowHeight)
        measuredRoom = nil
    }

    /// The width a step or a drag moves from: what was asked for, up to the
    /// room there is for it, else what is on screen, which is also what "as
    /// much as there is" came to. From past the room, every step until it was
    /// back inside it did nothing.
    var baseWidth: Int {
        requestedWidth.flatMap { $0 < wholeWidth ? min($0, offeredWidth) : nil } ?? currentWidth
    }
    var baseHeight: Int {
        requestedHeight.flatMap { $0 < wholeHeight ? min($0, offeredHeight) : nil } ?? currentHeight
    }

    // A step up from as much as there is leaves it at that, so that the view
    // still fills a terminal made larger later.

    func resizeWidth(by delta: Int) {
        guard axes.contains(.horizontal) else { return }
        if delta > 0, let requestedWidth, requestedWidth >= wholeWidth || requestedWidth > offeredWidth { return }
        requestedWidth = allowed(width: baseWidth + delta)
    }

    func resizeHeight(by delta: Int) {
        guard axes.contains(.vertical) else { return }
        if delta > 0, let requestedHeight, requestedHeight >= wholeHeight || requestedHeight > offeredHeight { return }
        requestedHeight = allowed(height: baseHeight + delta)
    }

    /// `width` within the bounds, and no more than there is.
    func allowed(width: Int) -> Int { widthBounds.clamping(min(width, wholeWidth)) }
    func allowed(height: Int) -> Int { heightBounds.clamping(min(height, wholeHeight)) }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        guard size != nil else { return resize(by: event) }
        switch event.key {
        case .enter:
            // The edit is finished, and the size stays.
            guard sizeBeforeEditing != nil else { return false }
            endEditingIfNeeded()
            return true
        case .escape:
            return cancelEditing()
        default:
            // Before the edit begins, so that it begins from the app's size.
            takeSize()
            let (before, shown) = (request, (width: baseWidth, height: baseHeight))
            guard resize(by: event) else { return false }
            beginEditingIfNeeded(from: before)
            // An axis at the layout's own size, asked for the size it already
            // has, keeps the layout's: it isn't made into a number.
            if before.width == nil, baseWidth == shown.width { requestedWidth = nil }
            if before.height == nil, baseHeight == shown.height { requestedHeight = nil }
            storeSize()
            return true
        }
    }

    /// The keys that change the size, whoever keeps it.
    private func resize(by event: KeyEvent) -> Bool {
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

// MARK: - A size the app keeps

extension _UserResizeHandler {
    /// Takes the size the app keeps, which it may have changed.
    func takeSize() {
        guard let kept = size?.wrappedValue else { return }
        requestedWidth = kept.width
        requestedHeight = kept.height
    }

    /// Gives the app the size as it now is, if that is news.
    func storeSize() {
        guard let size else { return }
        if size.wrappedValue != request { size.wrappedValue = request }
    }

    /// Says an edit has begun, unless one is under way, from `before` or the
    /// size as it is.
    func beginEditingIfNeeded(from before: ProposedViewSize? = nil) {
        guard sizeBeforeEditing == nil else { return }
        sizeBeforeEditing = before ?? request
        onEditingChanged?(true)
    }

    /// Says the edit under way is over, if there is one.
    func endEditingIfNeeded() {
        guard sizeBeforeEditing != nil else { return }
        sizeBeforeEditing = nil
        onEditingChanged?(false)
    }

    /// Puts back the size the edit under way began from, and ends it: a drag's
    /// too, whose later events then move nothing. `false` with none under way.
    private func cancelEditing() -> Bool {
        guard let before = sizeBeforeEditing else { return false }
        requestedWidth = before.width
        requestedHeight = before.height
        storeSize()
        dragStartWidth = nil
        dragStartHeight = nil
        dragOrigin = nil
        endEditingIfNeeded()
        return true
    }

    /// Focus moving on is how the keyboard lets go, as a release is the
    /// pointer's.
    func onFocusLost() { endEditingIfNeeded() }
}
