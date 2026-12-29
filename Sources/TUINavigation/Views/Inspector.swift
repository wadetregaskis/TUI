//  🖥️ TUI — A Terminal UI framework for Swift
//  Inspector.swift
//
//  `inspector(isPresented:content:)` and `inspectorColumnWidth`: a trailing
//  column beside a view, shown and hidden by a binding — or, placed by
//  `inspectorPlacement(_:)`, a leading column or a band above or below it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Modifiers

extension View {
    /// Shows an inspector beside this view while `isPresented` is true.
    /// Mirrors SwiftUI's `inspector(isPresented:content:)`.
    ///
    /// ```swift
    /// Editor()
    ///     .inspector(isPresented: $showingInspector) {
    ///         TextTraits()
    ///             .inspectorColumnWidth(28)
    ///     }
    /// ```
    ///
    /// The inspector is a trailing column, as on macOS in a regular size class:
    /// the view and the inspector side by side, with a divider between them
    /// that the reader can move — it is a focus stop (Left and Right move it a
    /// cell, five with Shift; Home and End take it to its limits) and the
    /// pointer drags it, as an ``HSplitView``'s is. The column starts at the width ``View/inspectorColumnWidth(_:)``
    /// names, or 30 columns, and the divider stops at the minimum and maximum
    /// ``View/inspectorColumnWidth(min:ideal:max:)`` names. The view keeps its
    /// state while the inspector comes and goes. TUI's
    /// ``View/inspectorPlacement(_:)`` puts the inspector at another edge
    /// instead: a column at the leading edge, or a band at the top or the
    /// bottom. The window's size never moves it. Where the reader moves the
    /// divider, the next launch puts it back, as an ``HSplitView``'s, unless
    /// ``View/splitViewRestoresSizes(_:)`` says otherwise.
    ///
    /// Taken on past the inspector's minimum, the divider puts the inspector
    /// away, writing `false` through `isPresented`: a drag that leaves less than
    /// half the minimum, or a key that moves the divider pressed again where it
    /// can go no further. Dragging back in the same drag brings the inspector
    /// back, and shown again later it has the size it had before.
    /// `interactiveDismissDisabled()` on the inspector's content stops the
    /// divider at the minimum instead.
    ///
    /// A `.frame(minWidth:)` on this view, written before `inspector`, is the
    /// least the divider leaves it (`minHeight:` with the inspector at the top
    /// or the bottom). To let the divider put this view away as well, write
    /// TUI's ``View/splitViewPaneCollapsed(_:)`` on it.
    ///
    /// The divider's middle row is a ▶ that hides the inspector — a still click
    /// on it, or Return or Space with the divider focused — writing `false`
    /// through `isPresented`, as a split view's leftmost divider carries a ◀.
    /// (At another edge, the arrow points that way.) To show it again, an app
    /// gives the reader a control of its own, as in SwiftUI; adds
    /// `InspectorCommands` to its commands, for View ▸ Show Inspector and its
    /// shortcut; or places TUI's `DefaultToolbarItem(kind: .inspectorToggle)`
    /// in a bar: a button that hides and shows the inspector it is declared
    /// round or in, else the window's first. The window puts none in its bars
    /// by default, as SwiftUI puts none in a toolbar. `.toolbar(removing:
    /// .inspectorToggle)` on or above this view takes the ▶ and the buttons
    /// away.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the inspector is shown.
    ///   - content: The inspector's content.
    nonisolated public func inspector<V: View>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View {
        _InspectorModifier(content: self, isPresented: isPresented, inspector: content())
    }

    // SwiftUI compatibility guide §2.1: interface measurements are `Int`, not `CGFloat`.
    /// Sets a fixed, preferred width for the inspector containing this view.
    /// Mirrors SwiftUI's `inspectorColumnWidth(_:)`.
    ///
    /// Apply it to the inspector's **content**. The width is in columns, as a
    /// terminal measures. As on macOS, a fixed
    /// width is where the column starts, and the reader can still move the
    /// divider.
    ///
    /// - Parameter width: The inspector column's width, in columns.
    nonisolated public func inspectorColumnWidth(_ width: Int) -> some View {
        _InspectorColumnWidthView(content: self, ideal: width)
    }

    /// Sets a flexible, preferred width for the inspector containing this
    /// view. Mirrors SwiftUI's `inspectorColumnWidth(min:ideal:max:)`.
    ///
    /// The column starts at `ideal`, and the divider stops where the column
    /// would be narrower than `min` or wider than `max` — the bounds an
    /// ``HSplitView`` pane's frame states, which is what the inspector's
    /// column is. Dragged on until less than half of `min` is left, it puts the
    /// inspector away (``View/inspector(isPresented:content:)``). With too little room for `min`, the column gives way.
    ///
    /// - Parameters:
    ///   - min: The narrowest the column should be, in columns.
    ///   - ideal: The width the column starts at, in columns.
    ///   - max: The widest the column should be, in columns.
    nonisolated public func inspectorColumnWidth(min: Int? = nil, ideal: Int, max: Int? = nil) -> some View {
        _InspectorColumnWidthView(content: self, minimum: min, ideal: ideal, maximum: max)
    }
}

// MARK: - The inspector

/// The view and its inspector, as two panes of a split: side by side for an
/// inspector at the leading or trailing edge, one above the other for one at
/// the top or the bottom (``View/inspectorPlacement(_:)``).
///
/// The view is the split's second child whether or not the inspector shows,
/// and wherever it is placed, so its identity — and with it its `@State` —
/// survives the inspector coming, going and moving.
nonisolated struct _InspectorModifier<Content: View, Inspector: View>: View {
    let content: Content
    let isPresented: Binding<Bool>
    let inspector: Inspector

    /// The column's width when the content names none — about the 270 points
    /// macOS opens an inspector at, in nine-point columns.
    @MainActor static var defaultWidth: Int { 30 }

    /// The band's height when the content names none, in rows: room for a
    /// handful of lines of detail, and most of a terminal left for the view.
    @MainActor static var defaultHeight: Int { 10 }

    @MainActor var body: some View {
        _InspectorHost(content: content, isPresented: isPresented, inspector: inspector)
    }
}

// MARK: - The inspector's host

/// Lays the view and its inspector out as a split at the edge the environment
/// places the inspector at, and publishes the inspector's toggle round them,
/// so a `DefaultToolbarItem(kind: .inspectorToggle)` declared in either toggles
/// this inspector; offers it to the window, for one declared round it; and
/// hands it to the split's divider beside the inspector, which draws an arrow
/// that hides it.
///
/// Renders the split at its own identity, so its one slot is in the range
/// reserved for it (`StateStorage.StateKey`).
///
/// No toggle where `.toolbar(removing: .inspectorToggle)` is on or above it,
/// or it is disabled, or measuring — and then a toolbar item declared inside
/// reaches no inspector further out.
struct _InspectorHost<Content: View, Inspector: View>: View, Renderable, Layoutable {
    let content: Content
    let isPresented: Binding<Bool>
    let inspector: Inspector

    var body: Never { fatalError("_InspectorHost renders via Renderable") }

    /// The view and the inspector as the panes of a split along the axis that
    /// `edge` crosses, the inspector at `edge`. One type for every edge, so
    /// that moving the inspector keeps the split's identity and the view's.
    private func split(at edge: Edge) -> some View {
        let shown = isPresented.wrappedValue
        let first = edge == .leading || edge == .top
        let pane = inspectorPane(at: edge)
        let axis: Axis = edge == .leading || edge == .trailing ? .horizontal : .vertical
        // The least the view states for itself, which the divider keeps it at.
        let least = SplitPaneBounds.of(content, along: axis).minimum
        return _SplitViewCore(
            axis: axis, layout: Int(edge.rawValue), edgePane: shown ? (edge, collapse) : nil
        ) {
            if shown && first { pane }
            // The view takes what the inspector leaves: a split gives a pane
            // that fills the rest, and two that hug an even share each.
            content.frame(
                minWidth: axis == .horizontal && least > 1 ? least : nil, maxWidth: .infinity,
                minHeight: axis == .vertical && least > 1 ? least : nil, maxHeight: .infinity, alignment: .topLeading)
            if shown && !first { pane }
        }
    }

    // Measured: SwiftUI's inspector is collapsed by its divider, writing
    // through `isPresented`, unless its content says
    // `interactiveDismissDisabled()`:
    // `Tools/SwiftUIProbes/Collapsing a split's pane by its divider
    // (SPLIT-COLLAPSE)/`.
    /// How the divider collapses the inspector: through `isPresented`; `nil`
    /// where its content says it is not to be dismissed by hand.
    private var collapse: SplitPaneCollapse? {
        let trait = PresentationTraits.outermost(InteractiveDismissDisabling.self, of: inspector)
        guard trait?.interactiveDismissIsDisabled != true else { return nil }
        let isPresented = isPresented
        return SplitPaneCollapse(
            isCollapsed: { !isPresented.wrappedValue }, set: { isPresented.wrappedValue = !$0 })
    }

    /// The inspector in the frame the split reads its bounds off: it starts at
    /// the ideal extent, and the divider stops at the others. A column's are
    /// those `inspectorColumnWidth` names; a band's, those a frame on the
    /// inspector's content states, as a ``VSplitView`` pane's frame does.
    private func inspectorPane(at edge: Edge) -> some View {
        guard edge == .top || edge == .bottom else {
            let width = PresentationTraits.outermost(InspectorColumnWidthProviding.self, of: inspector)
            return inspector.frame(
                minWidth: width?.minimumWidth,
                idealWidth: Swift.max(1, width?.idealWidth ?? _InspectorModifier<Content, Inspector>.defaultWidth),
                maxWidth: width?.maximumWidth.map { .fixed($0) } ?? .infinity, alignment: .topLeading)
        }
        let height = SplitPaneBounds.of(inspector, along: .vertical)
        return inspector.frame(
            minHeight: height.minimum > 1 ? height.minimum : nil,
            idealHeight: height.ideal ?? _InspectorModifier<Content, Inspector>.defaultHeight,
            maxHeight: height.maximum == .max ? .infinity : .fixed(height.maximum), alignment: .topLeading)
    }

    /// `context` for the split, with the inspector's toggle published.
    private func toggling(_ context: RenderContext) -> RenderContext {
        var inner = context
        inner.environment.inspectorToggleScope = .split(nil)
        inner.environment.edgePaneToggle = nil
        guard !context.isMeasuring, context.environment.isEnabled, !context.environment.inspectorToggleRemoved,
            let storage = context.stateStorage
        else { return inner }
        storage.markActive(context.identity)
        let action = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: InspectorToggleStateIndex.action),
            default: PanelToggle.Action()
        ).value
        let binding = isPresented
        action.perform = { binding.wrappedValue.toggle() }
        let toggle = PanelToggle(
            panel: .inspector, owner: context.identity, isShown: binding.wrappedValue, action: action,
            edge: context.environment.inspectorPlacement)
        PanelToggleOffer.offer(
            toggle, itemIdentity: context.withChildIdentity(erasedType: _InspectorToggleItemSlot.self, key: "bar").identity,
            context: context)
        inner.environment.inspectorToggleScope = .split(toggle)
        if toggle.isShown { inner.environment.edgePaneToggle = toggle }
        return inner
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(split(at: context.environment.inspectorPlacement), context: toggling(context))
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(split(at: context.environment.inspectorPlacement), proposal: proposal, context: toggling(context))
    }
}

/// The identity step a window's button for an inspector takes under the
/// inspector's.
enum _InspectorToggleItemSlot {}

/// ``_InspectorHost``'s `StateStorage` slots, at file scope because a
/// generic type cannot hold static stored properties.
private enum InspectorToggleStateIndex {
    /// The toggle's ``PanelToggle/Action``, kept so each render's toggle
    /// compares equal to the last while the inspector neither shows nor hides.
    static let action = -160
}

/// Content that has named its inspector column's width.
@MainActor
protocol InspectorColumnWidthProviding {
    var minimumWidth: Int? { get }
    var idealWidth: Int { get }
    var maximumWidth: Int? { get }
}

/// The wrapper ``View/inspectorColumnWidth(_:)`` produces. Renders and
/// measures as its content; carrying the width is its whole job.
nonisolated struct _InspectorColumnWidthView<Content: View>: View, InspectorColumnWidthProviding {
    let content: Content
    var minimum: Int?
    let ideal: Int
    var maximum: Int?

    @MainActor var minimumWidth: Int? { minimum }
    @MainActor var idealWidth: Int { ideal }
    @MainActor var maximumWidth: Int? { maximum }

    @MainActor var body: Never {
        fatalError("_InspectorColumnWidthView renders via Renderable")
    }
}

@MainActor extension _InspectorColumnWidthView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _InspectorColumnWidthView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// Seen through like the presentation traits, so the width is found with an
/// `interactiveDismissDisabled()` either side of it, as SwiftUI's example
/// writes them.
@MainActor extension _InspectorColumnWidthView: PresentationTraitWrapper {
    var presentationTraitContent: any View { content }
}

// Probe: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _InspectorColumnWidthView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _InspectorColumnWidthView<V>(content: view, minimum: minimum, ideal: ideal, maximum: maximum)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _InspectorColumnWidthView: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _InspectorColumnWidthView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _InspectorColumnWidthView: GridRowProviding where Content: GridRowProviding {}
