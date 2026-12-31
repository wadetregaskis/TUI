//  🖥️ TUI — A Terminal UI framework for Swift
//  View+ZIndex.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Z-Index View

/// A view that carries an explicit z-index for sibling draw ordering.
///
/// `_ZIndexView` is produced by the ``View/zIndex(_:)`` modifier. It renders
/// transparently as its wrapped content; the z-index is metadata consumed by
/// overlapping container views — notably ``ZStack`` — to decide the order in
/// which children are drawn.
///
/// - Important: Framework infrastructure. Created by ``View/zIndex(_:)``; do
///   not instantiate directly.
nonisolated struct _ZIndexView<Content: View>: View {
    /// The z-index value. Higher values draw later (on top).
    ///
    /// Public because it witnesses the `public` `ZIndexProviding` requirement.
    let zIndexValue: Double

    /// The wrapped content view.
    let content: Content

    @MainActor var body: some View {
        content
    }

    /// Static witness used by the child-layout path to detect a z-index wrapper
    /// without a runtime `as? ZIndexProviding` cast. See ``View/_providesZIndex``.
    @MainActor static var _providesZIndex: Bool { true }
}

@MainActor extension _ZIndexView: ZIndexProviding {}

// MARK: - Equatable Conformance

extension _ZIndexView: Equatable where Content: Equatable {
    static func == (lhs: _ZIndexView<Content>, rhs: _ZIndexView<Content>) -> Bool {
        lhs.zIndexValue == rhs.zIndexValue && lhs.content == rhs.content
    }
}

// MARK: - Z-Index Modifier

extension View {
    // It had to be the outermost modifier until 2026-09-20:
    // `.zIndex(1).padding(0)` lost its place in the draw order, because the
    // static witness that gates the container's search answered `false` for
    // every wrapper type and the search never started.
    /// Controls the display order of this view relative to overlapping
    /// siblings.
    ///
    /// A container draws its children in ascending order of their z-index,
    /// so a higher value brings a view to the front. Children left at the
    /// default `0` keep their natural tree order.
    ///
    /// ```swift
    /// ZStack {
    ///     Text("background")
    ///     Text("front").zIndex(1)   // drawn on top
    /// }
    /// ```
    ///
    /// That holds in a ``VStack``, an ``HStack``, a `Grid` and a ``Layout``
    /// too, whose children overlap wherever an ``View/offset(x:y:)-(Int,Int)``, a
    /// negative padding or the layout's own placement puts one over another: a
    /// raised view stays over a later sibling moved onto it, and takes the
    /// clicks where it is drawn. A ``LazyVStack`` and a ``LazyHStack`` order
    /// the rows they draw the same way; a row their window leaves out draws
    /// nothing. Where nothing overlaps, the modifier has no visible effect.
    ///
    /// It need not be the outermost modifier: single-content wrappers forward
    /// the static witness that gates the container's search, so a z-index
    /// survives any number of them — `.padding()`, `.foregroundStyle()`,
    /// `.onAppear {}` and the rest. A
    /// z-index is the one piece of metadata safe to read through a wrapper
    /// unconditionally, because it is dimension-independent: the number means
    /// the same thing whatever size the view ends up at. An alignment guide is
    /// not, and still has to be outermost — see
    /// ``View/alignmentGuide(_:computeValue:)-(HorizontalAlignment,_)`` and its
    /// vertical twin.
    ///
    /// - Parameter value: The relative drawing order. Higher draws later.
    /// - Returns: A view with the given z-index.
    nonisolated public func zIndex(_ value: Double) -> some View {
        _ZIndexView(zIndexValue: value.isNaN ? 0 : value, content: self)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension _ZIndexView: SingleContentWrapper {
    var wrappedContent: Content { content }
}

/// A z-index on several views is each one's: `ZStack { Group { a; b
/// }.zIndex(1); c }` draws both `a` and `b` over `c`, and an `HStack` lays the
/// members side by side, as SwiftUI's modifier on a `Group` reaches each.
@MainActor extension _ZIndexView: ContentRewrapping {
    func rewrapping<V: View>(_ view: V) -> any View {
        _ZIndexView<V>(zIndexValue: zIndexValue, content: view)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ZIndexView: ChildViewProvider where Content: ChildViewProvider {}

/// Each of a row's cells at the z-index, as each member is.
@MainActor extension _ZIndexView: GridRowProviding where Content: GridRowProviding {}

// MARK: - In a Form

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A z-index written on a form row is the row's the form lays out, which keeps
/// its place, as SwiftUI's form keeps it.
@MainActor extension _ZIndexView: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _ZIndexView<V>(zIndexValue: zIndexValue, content: row)
    }
}
