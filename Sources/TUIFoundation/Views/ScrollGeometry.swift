//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollGeometry.swift
//
//  Where a scroll view is in its content, in the terms SwiftUI hands
//  `onScrollGeometryChange` and `onScrollPhaseChange`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - ScrollGeometry

/// The geometry of a scroll view: how big its content is, where it is
/// scrolled to, and how much of it shows. Matches SwiftUI's type of the same
/// name, in cells.
///
/// The readings are SwiftUI's, measured on macOS 15:
///
/// - ``contentOffset`` is where the scroll view is in its content. Content
///   margins sit before the content's origin, so scrolled to the top with a
///   top margin of 2 it is `y: -2`; pushed past an edge
///   (``View/scrollOverscroll(top:bottom:)``) it goes further out, as
///   SwiftUI's does while rubber-banding.
/// - ``contentSize`` is the content's own size, margins not included.
/// - ``contentInsets`` are the content margins (and a `safeAreaPadding` along
///   the scrolling axes).
/// - ``containerSize`` is the area the content is seen through, less the
///   content margins. Here that area is the viewport less what the scroll
///   indicators take — a bar's column or row, the "N more" lines when they are
///   reserved — since a terminal's bars are cells of the viewport, not overlays.
///
/// So scrolled to the end of content taller than the view, ``visibleRect``
/// ends where the bottom inset does: `visibleRect.maxY == contentSize.height +
/// contentInsets.bottom`. ``bounds`` does not: it is ``containerSize`` from the
/// offset, so it stops the top and bottom insets short of that.
///
/// Content shorter than the view and placed lower down it by its alignment
/// anchor (``ScrollAnchorRole/alignment``) reports the room above it as more
/// top inset, with the offset above it, and that room does NOT come off
/// ``containerSize``: SwiftUI's reading, measured on macOS 15 — three 20-point
/// rows at the bottom of a 300-point view report a container of 300, a top
/// inset of 240 and an offset of -240, so ``visibleRect`` is 540 tall and
/// ``bounds`` is 300 tall from -240. With no content margins as well, ``bounds``
/// then ends where the content does: `bounds.maxY == contentSize.height`.
public struct ScrollGeometry: Equatable, Sendable {
    /// Where the scroll view is in its content: the column and row of the
    /// content at the top-leading corner of ``bounds``.
    public var contentOffset: CellPoint

    /// The size of the content, without its margins.
    public var contentSize: CellSize

    /// The content's margins: the space kept around it inside the scrollable
    /// area.
    public var contentInsets: EdgeInsets

    /// The size of the area the content is seen through, less the content
    /// margins among ``contentInsets`` (not the alignment room, which SwiftUI
    /// reports as inset without taking it off — see the type's discussion).
    public var containerSize: CellSize

    /// Creates a scroll geometry.
    public init(
        contentOffset: CellPoint, contentSize: CellSize, contentInsets: EdgeInsets,
        containerSize: CellSize
    ) {
        self.contentOffset = contentOffset
        self.contentSize = contentSize
        self.contentInsets = contentInsets
        self.containerSize = containerSize
    }

    /// ``containerSize`` at ``contentOffset``: the container's size, from the
    /// visible area's top-leading corner. SwiftUI's, measured — the origin is the
    /// offset itself, not moved in by the insets. So it is the insets' size
    /// without their place, whatever SwiftUI's documentation says of it being
    /// "within the content insets": under a top margin it starts on the margin
    /// (a margin of 2 over a 6-line view: 2 lines from -2), and under an
    /// alignment anchor's room it covers the room (three rows at the bottom of
    /// an 8-line view: 8 lines from -5).
    public var bounds: CellRect {
        CellRect(
            x: contentOffset.x, y: contentOffset.y,
            width: containerSize.width, height: containerSize.height)
    }

    /// The part of the content on screen: the whole visible area, insets
    /// included, at ``contentOffset``. Under an alignment anchor's room it is
    /// taller than the view by that room, as SwiftUI's is (measured).
    public var visibleRect: CellRect {
        CellRect(
            x: contentOffset.x, y: contentOffset.y,
            width: containerSize.width + contentInsets.leading + contentInsets.trailing,
            height: containerSize.height + contentInsets.top + contentInsets.bottom)
    }
}

extension ScrollGeometry: CustomDebugStringConvertible {
    public var debugDescription: String {
        "ScrollGeometry(contentOffset: (\(contentOffset.x), \(contentOffset.y)), "
            + "contentSize: \(contentSize.width)×\(contentSize.height), "
            + "contentInsets: (top: \(contentInsets.top), leading: \(contentInsets.leading), "
            + "bottom: \(contentInsets.bottom), trailing: \(contentInsets.trailing)), "
            + "containerSize: \(containerSize.width)×\(containerSize.height))"
    }
}

// MARK: - onScrollGeometryChange

extension View {
    /// Calls `action` when a value derived from the geometry of the first
    /// scroll view in this hierarchy changes. Matches SwiftUI's
    /// `onScrollGeometryChange(for:of:action:)`.
    ///
    /// ```swift
    /// ScrollView { … }
    ///     .onScrollGeometryChange(for: Bool.self) { geometry in
    ///         geometry.contentOffset.y < geometry.contentInsets.top
    ///     } action: { _, isBeyondTop in
    ///         showsTopShadow = isBeyondTop
    ///     }
    /// ```
    ///
    /// As in SwiftUI (measured): the action runs once when the scroll view first
    /// draws — with the same value as old and new — and then whenever the
    /// derived value changes. Only the first scroll view below this modifier
    /// reports to it: one inside that scroll view's content does not, and of
    /// two side by side, the one drawn first does.
    ///
    /// It runs as the scroll view draws, after the frame's scrolling has
    /// settled, so a state change it makes is seen on the next frame.
    ///
    /// - Parameters:
    ///   - type: The type of the derived value.
    ///   - transform: Derives the value from the scroll view's geometry.
    ///   - action: Receives the old and the new value.
    nonisolated public func onScrollGeometryChange<T: Equatable>(
        for type: T.Type,
        of transform: @escaping (ScrollGeometry) -> T,
        action: @escaping (T, T) -> Void
    ) -> some View {
        let observer = ScrollGeometryObserver(transform: transform, action: action)
        return transformEnvironment(\.scrollObservers) { $0.geometry.append(observer) }
    }
}

// MARK: - Observers

/// The scroll observers stated above a view, for the first scroll view below
/// them to report to — and to take, so that its content's scroll views do not.
///
/// Compared by how many there are, not by what they are: a new observer is
/// made with every evaluation of the body that states it, so identity would
/// call every frame a change and turn the memos below it off. Nothing between
/// the statement and the scroll view draws differently for a different
/// observer, and the scroll view that reports to them declares the report as a
/// render side effect, so no memo above it keeps a picture that skipped one.
struct ScrollObservers: Equatable {
    var geometry: [ScrollGeometryObserver] = []
    var phase: [ScrollPhaseObserver] = []
    var targetVisibility: [ScrollTargetVisibilityObserver] = []

    var isEmpty: Bool { geometry.isEmpty && phase.isEmpty && targetVisibility.isEmpty }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.geometry.count == rhs.geometry.count && lhs.phase.count == rhs.phase.count
            && lhs.targetVisibility.count == rhs.targetVisibility.count
    }
}

/// The scroll view that reports to an observer: the first to draw with it in
/// each pass.
///
/// A claim was once for the observer's life, which was a pass: the body that
/// states it ran again with every change below. A body is kept from frame to
/// frame now (`FrameBodyKeep`), its observers with it, and a scroll view put in
/// the claimant's place was refused for as long as it was.
nonisolated struct ScrollObserverClaim {
    private var claimant: ViewIdentity?
    private var pass: UInt32 = 0

    /// Whether the scroll view at `context`'s identity reports to the observer
    /// in this pass.
    @MainActor mutating func isHeld(in context: RenderContext) -> Bool {
        let current = context.stateStorage?.currentPass ?? 0
        if let claimant, pass == current { return claimant == context.identity }
        claimant = context.identity
        pass = current
        return true
    }
}

/// One `onScrollGeometryChange`: its transform and action, type-erased, and
/// the scroll view that has claimed it.
nonisolated final class ScrollGeometryObserver {
    /// Derives the value and compares it with the last one, keeping it; on a
    /// change — or on the first value, as old and new — returns the action to
    /// take, and otherwise `nil`.
    private let report: (ScrollGeometry, inout Any?) -> (() -> Void)?

    /// The scroll view this observer reports to: the first to draw with it.
    /// See ``ScrollObserverClaim``.
    @MainActor var claim = ScrollObserverClaim()

    init<T: Equatable>(
        transform: @escaping (ScrollGeometry) -> T, action: @escaping (T, T) -> Void
    ) {
        report = { geometry, last in
            let value = transform(geometry)
            guard let previous = last as? T else {
                last = value
                return { action(value, value) }
            }
            guard previous != value else { return nil }
            last = value
            return { action(previous, value) }
        }
    }

    /// Keeps `geometry`'s value in `last`, and returns what to do about a
    /// change — `nil` for none.
    @MainActor func report(_ geometry: ScrollGeometry, last: inout Any?) -> (() -> Void)? {
        report(geometry, &last)
    }
}

private struct ScrollObserversKey: EnvironmentKey {
    static var defaultValue: ScrollObservers { ScrollObservers() }
}

extension EnvironmentValues {
    /// The scroll observers stated above this view — see ``ScrollObservers``.
    var scrollObservers: ScrollObservers {
        get { self[ScrollObserversKey.self] }
        set { self[ScrollObserversKey.self] = newValue }
    }
}

// MARK: - The scroll view's side

extension _ScrollViewCore {
    /// What a render does once its frame is settled: records where its clamps
    /// and reveals left the offset a resize may give back
    /// (``settleChosenPosition(handler:context:)``) and the tail it shows, for
    /// the next frame's glue to be judged by, and tells the scroll observers
    /// where the view now is. Render passes only.
    func finishFrame(
        _ handler: ScrollViewHandler, contentWidth: Int, viewportHeight: Int, context: RenderContext
    ) {
        guard !context.isMeasuring else { return }
        settleChosenPosition(handler: handler, context: context)
        positionKeeper?.keep(handler, focusManager: context.environment.focusManager)
        handler.tailAsLastDrawn = handler.maxOffset
        if handler.glide != nil { handler.requestGlideFrame(context: context) }
        if handler.horizontal.glide != nil { handler.horizontal.requestGlideFrame(context: context, axis: "-x") }
        recordTargetingGeometry(handler: handler, contentWidth: contentWidth)
        reportScrollGeometry(
            handler: handler, contentWidth: contentWidth, viewportHeight: viewportHeight,
            context: context)
        reportScrollTargetVisibility(handler: handler, contentWidth: contentWidth, context: context)
        reportScrollPhase(
            geometry: {
                scrollGeometry(
                    handler: handler, contentWidth: contentWidth, viewportHeight: viewportHeight,
                    context: context)
            },
            handler: handler, context: context)
    }

    /// This view's geometry as the frame left it, from the content width and
    /// viewport height the render settled on.
    ///
    /// Content shorter than the viewport and drawn lower down it by the
    /// alignment anchor (``alignmentShift(handler:viewportHeight:context:)``)
    /// reports the room above it as a top inset, with the offset above it, as
    /// SwiftUI's does (measured: three 20-point rows at the bottom of a 300-point
    /// view report an offset of -240 and a top inset of 240).
    func scrollGeometry(
        handler: ScrollViewHandler, contentWidth: Int, viewportHeight: Int, context: RenderContext
    ) -> ScrollGeometry {
        var insets = resolvedContentMargins(context.environment)
        let aligned = alignmentShift(handler: handler, viewportHeight: viewportHeight, context: context)
        let across = insets.leading + insets.trailing
        let along = insets.top + insets.bottom
        // A view that does not scroll horizontally lays its content out at the
        // width it shows it, and that is its width.
        let contentWidthTotal = axes.contains(.horizontal) ? handler.horizontal.extent : contentWidth
        let horizontalOffset = axes.contains(.horizontal) ? handler.horizontal.scrollOffset : 0
        insets.top += aligned
        // The same for narrow content placed across (``horizontalAlignmentShift(contentWidth:viewportHeight:context:)``),
        // as a leading inset.
        insets.leading += axes.contains(.horizontal) ? handler.horizontalAlignmentShift : 0
        return ScrollGeometry(
            contentOffset: CellPoint(
                x: horizontalOffset - insets.leading,
                y: handler.scrollOffset + handler.overscrollState.excursion - insets.top),
            contentSize: CellSize(
                width: max(0, contentWidthTotal - across),
                height: max(0, handler.contentHeight - along)),
            contentInsets: insets,
            containerSize: CellSize(
                width: max(0, contentWidth - across), height: max(0, viewportHeight - along)))
    }

    /// Reports this frame's geometry to the `onScrollGeometryChange` observers
    /// stated above this view that it has claimed. Render passes only.
    func reportScrollGeometry(
        handler: ScrollViewHandler, contentWidth: Int, viewportHeight: Int, context: RenderContext
    ) {
        let observers = pageScrollObservers(context.environment).geometry
        guard !observers.isEmpty, !context.isMeasuring else { return }
        // A comparison a stored picture cannot make: see `OnGeometryChangeModifier`.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let geometry = scrollGeometry(
            handler: handler, contentWidth: contentWidth, viewportHeight: viewportHeight,
            context: context)
        if handler.geometryObserverValues.count != observers.count {
            handler.geometryObserverValues = Array(repeating: nil, count: observers.count)
        }
        for (index, observer) in observers.enumerated() where observer.claim.isHeld(in: context) {
            let before = handler.geometryObserverValues[index]
            guard let action = observer.report(geometry, last: &handler.geometryObserverValues[index]) else { continue }
            // Held where this drawing may be drawn again, and the value put
            // back if it is (`EffectStage`).
            context.performEffect(as: .geometry, action) { [weak handler] in
                guard let handler, handler.geometryObserverValues.indices.contains(index) else { return }
                handler.geometryObserverValues[index] = before
            }
        }
    }
}
