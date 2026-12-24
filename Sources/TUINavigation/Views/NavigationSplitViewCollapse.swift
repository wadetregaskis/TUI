//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationSplitViewCollapse.swift
//
//  A `NavigationSplitView` in a horizontally compact size class collapses
//  into a stack, as SwiftUI's does on iPhone (decisions A21, B3): one column
//  on top, the columns before it behind, a navigation bar to go back by, and
//  `preferredCompactColumn` saying which column is on top.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - preferredCompactColumn

extension NavigationSplitView where Content == EmptyView {
    /// Creates a two-column navigation split view, and says which column is
    /// on top when a narrow terminal folds it into one column.
    ///
    /// - Parameters:
    ///   - preferredCompactColumn: The column on top once folded into one;
    ///     written back as the reader goes back and forth.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - detail: The last column, showing what was chosen.
    public init(
        preferredCompactColumn: Binding<NavigationSplitViewColumn>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = EmptyView()
        self.detail = detail()
        self.isThreeColumn = false
        self.columnVisibility = nil
        self.preferredCompactColumn = preferredCompactColumn
    }

    /// Creates a two-column navigation split view, and says whether the
    /// sidebar shows when there is room and which column is on top when a
    /// narrow terminal folds it into one.
    ///
    /// - Parameters:
    ///   - columnVisibility: Whether the sidebar is showing; written back when the reader hides or shows it.
    ///   - preferredCompactColumn: The column on top once folded into one;
    ///     written back as the reader goes back and forth.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - detail: The last column, showing what was chosen.
    public init(
        columnVisibility: Binding<NavigationSplitViewVisibility>,
        preferredCompactColumn: Binding<NavigationSplitViewColumn>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = EmptyView()
        self.detail = detail()
        self.isThreeColumn = false
        self.columnVisibility = columnVisibility
        self.preferredCompactColumn = preferredCompactColumn
    }
}

extension NavigationSplitView {
    /// Creates a three-column navigation split view, and says which column is
    /// on top when a narrow terminal folds it into one column.
    ///
    /// - Parameters:
    ///   - preferredCompactColumn: The column on top once folded into one;
    ///     written back as the reader goes back and forth.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - content: The middle column, showing what the sidebar chose.
    ///   - detail: The last column, showing what was chosen.
    public init(
        preferredCompactColumn: Binding<NavigationSplitViewColumn>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder content: () -> Content,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.isThreeColumn = true
        self.columnVisibility = nil
        self.preferredCompactColumn = preferredCompactColumn
    }

    /// Creates a three-column navigation split view, and says which leading
    /// columns show when there is room and which column is on top when a
    /// narrow terminal folds it into one.
    ///
    /// - Parameters:
    ///   - columnVisibility: Which leading columns are showing; written back when the reader changes them.
    ///   - preferredCompactColumn: The column on top once folded into one;
    ///     written back as the reader goes back and forth.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - content: The middle column, showing what the sidebar chose.
    ///   - detail: The last column, showing what was chosen.
    public init(
        columnVisibility: Binding<NavigationSplitViewVisibility>,
        preferredCompactColumn: Binding<NavigationSplitViewColumn>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder content: () -> Content,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.isThreeColumn = true
        self.columnVisibility = columnVisibility
        self.preferredCompactColumn = preferredCompactColumn
    }
}

// MARK: - State

/// What a collapsed split keeps between frames, at
/// ``SplitViewStateIndex/collapse``.
@MainActor
final class SplitViewCollapseState {
    /// The column on top of a split with no `preferredCompactColumn` binding.
    /// A split with a binding never reads it.
    var column = NavigationSplitViewColumn.sidebar

    /// The path the columns above the sidebar make, and the screens
    /// `NavigationLink`s pushed above the column on top: what the navigation
    /// bar goes back along, whose titles its trail names, and what a link in
    /// a column pushes onto.
    let coordinator = NavigationCoordinator()

    /// The values `NavigationLink`s in the column on top pushed onto the
    /// collapsed stack, above it, as on iPhone — empty with none.
    var links: [AnyHashable] = []

    /// How far up the stack the column on top was when the links were
    /// pushed: they are the screens above THAT column, and go when another
    /// column comes to the top.
    var linksDepth = 0

    /// The column on top's way to the next column, which its lists run when a
    /// row is chosen. One box for the split's life, so the environment value
    /// that carries it is the same value every frame and the memos below the
    /// column stay on.
    let advance = DismissAction.Box()

    /// The column on top's `\.dismiss`, going back a column — boxed for the
    /// same reason.
    let dismiss = DismissAction.Box()
}

/// Where a collapsed split's column on top is kept — the app's binding, else
/// the split's own state — and the columns it moves among. Read when a key or
/// a list moves along the stack, not when the closure doing so was made, so
/// the move steps from the column on top at that moment.
@MainActor
struct CompactColumnPosition {
    let binding: Binding<NavigationSplitViewColumn>?
    let state: SplitViewCollapseState
    /// The columns from the bottom of the stack: the sidebar, the content
    /// column in a three-column split, and the detail.
    let columns: [NavigationSplitViewColumn]

    /// How far up the stack the column on top is. A two-column split has no
    /// content column, and what follows its sidebar is the detail.
    var depth: Int {
        let column = binding?.wrappedValue ?? state.column
        if columns.count == 2, column == .content { return 1 }
        return columns.firstIndex(of: column) ?? 0
    }

    /// Makes `path` — the columns above the sidebar, then the links — the
    /// collapsed stack: a path no longer than the columns now above the
    /// sidebar puts that column on top and drops the links; a longer one keeps
    /// the column and makes the rest the links.
    func show(path: [AnyHashable], state: SplitViewCollapseState) {
        let columnDepth = depth
        if path.count <= columnDepth {
            state.links = []
            show(depth: path.count)
        } else {
            state.links = Array(path.dropFirst(columnDepth))
            state.linksDepth = columnDepth
        }
    }

    /// Puts the column at `depth` on top, through the binding when there is
    /// one.
    func show(depth: Int) {
        let column = columns[max(0, min(depth, columns.count - 1))]
        if let binding {
            binding.wrappedValue = column
        } else {
            state.column = column
        }
    }
}

// MARK: - Rendering

/// Identity tag for a screen a link pushed onto a collapsed split, with its
/// place among the links as the index, as a navigation stack's screens have
/// their depths: each keeps its own `@State`, retained while covered.
private enum LinkedScreen {}

extension _NavigationSplitViewCore {
    /// Whether the split is collapsed: its horizontal size class is compact,
    /// or its width has no room for the columns its visibility shows
    /// (``hasRoom(for:width:)``).
    ///
    /// The second is the stack SwiftUI's split becomes on an iPad narrowed
    /// into a compact width, here with no size class written: laid out side
    /// by side, three columns at their minimum drew 32 cells wide in a
    /// 20-cell terminal, a divider and the detail past its edge and the
    /// divider still a Tab stop there. Collapsed, every column stays reachable,
    /// which leaving the sidebar out, as macOS does for a window too narrow
    /// for it, would not: a terminal has no window to widen and no overlay to
    /// show the sidebar in. The split expands again when the room comes back,
    /// its visibility as it was, and a split showing its detail alone never
    /// collapses for room.
    func isCollapsed(_ context: RenderContext) -> Bool {
        if context.environment.horizontalSizeClass == .compact { return true }
        let toggleState = existingState(SplitViewToggleState.self, at: SplitViewStateIndex.toggle, context)
        let shown = calculateVisibleColumns(visibility: resolveVisibility(toggleState: toggleState))
        return !hasRoom(for: shown, width: context.availableWidth)
    }

    /// The split collapsed into a stack: the column on top, full width, under
    /// a navigation bar when it is not the sidebar.
    ///
    /// The columns behind it render too, off-screen and isolated from focus
    /// and keys as a navigation stack's root is, so their `@State` is there to
    /// come back to and their titles name the bar's trail. The columns ahead of
    /// it do not: a detail is not drawn, nor its `task` run, until something
    /// brings it to the top, as on iPhone. Their state is kept all the same
    /// (``retainColumnsAhead(_:context:)``), so a split that collapses and
    /// expands again finds its columns as they were. Column visibility is ignored, as
    /// SwiftUI ignores it in a collapsed split; so are the handles, the widths
    /// and the sidebar chords.
    func renderCollapsed(context: RenderContext) -> FrameBuffer {
        let toggleState = beginToggleRender(context: context)
        let position = CompactColumnPosition(
            binding: preferredCompactColumn,
            state: context.stateStorage?.storage(
                for: StateStorage.StateKey(identity: context.identity, propertyIndex: SplitViewStateIndex.collapse),
                default: SplitViewCollapseState()
            ).value ?? SplitViewCollapseState(),
            columns: isThreeColumn ? [.sidebar, .content, .detail] : [.sidebar, .detail])
        let depth = position.depth
        let top = position.columns[depth]
        let focusManager = context.environment.focusManager
        declareFocusRegistrations(context: context, focusManager: focusManager)

        // The screens links pushed above the column on top, if any: then the
        // last of them is on top, and the column is behind it.
        let state = position.state
        if state.linksDepth != depth { state.links = [] }
        let link = state.links.last
        let stackDepth = depth + state.links.count

        let width = max(0, context.availableWidth)
        let columnHeight = max(0, context.availableHeight - (stackDepth > 0 ? NavigationBar.height : 0))
        let coordinator = state.coordinator
        if !context.isMeasuring {
            // The path is the columns above the sidebar and then the links,
            // read and written at the moment the bar goes back along it or a
            // link pushes onto it.
            coordinator.read = {
                position.columns.dropFirst().prefix(position.depth).map { AnyHashable($0) } + state.links
            }
            coordinator.write = { path in position.show(path: path, state: state) }
            // The links in the columns register under this pass, as a
            // navigation stack's do, and those that did not are swept at its end.
            coordinator.beginRegistrationPass()
            // What popped linked screens declared goes with them.
            coordinator.forgetDestinations(above: stackDepth)
            coordinator.forgetTitles(offPath: coordinator.read())
        }
        defer { if !context.isMeasuring { coordinator.endRegistrationPass() } }
        if !context.isMeasuring {
            renderColumnsBehind(
                position.columns.prefix(link == nil ? depth : depth + 1), coordinator: coordinator,
                context: context.withAvailableSize(width: width, height: columnHeight))
            retainColumnsAhead(position.columns.dropFirst(depth + 1), context: context)
        }

        // Each column keeps its own focus section, so going forward a column
        // and back restores the focus the column you left was holding, as a
        // navigation stack's depths do. Before the column renders, so it
        // registers into its section with any deeper one already gone.
        let section =
            context.isMeasuring
            ? nil
            : coordinator.enterSection(
                depth: stackDepth, context: context,
                sectionID: { level in
                    level <= depth
                        ? focusSectionID(for: position.columns[level], context: context)
                        : "nav-split-link-\(level)-\(context.identity.path)"
                })
        var columnContext = context.withAvailableSize(width: width, height: columnHeight)
        if let section {
            columnContext = columnFocusContext(columnContext, sectionID: section, focusManager: focusManager)
        }
        wireCompactActions(position: position, depth: depth, hasLink: link != nil, columnContext: &columnContext)
        // A link in the column pushes onto this stack, and a destination
        // declared in it registers here at this column's depth.
        columnContext.environment.navigationCoordinator = coordinator
        columnContext.environment.navigationScreenDepth = depth

        // Where the bar's Escape handler goes: behind everything the column
        // registers (see `NavigationBar.render`).
        let escapeHandlerSlot = context.environment.keyEventDispatcher?.handlerCount ?? 0
        // The column's own preferences, for the bar to read the title it set.
        // Collecting observes this pass's preferences, and is declared to any
        // value-memoizing ancestor, as a navigation stack's collection is.
        let collectsTitle = stackDepth > 0 && !context.isMeasuring
        let preferences = columnContext.environment.preferenceStorage
        if collectsTitle {
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            preferences?.push()
        }
        var screenContext = columnContext.withChildIdentity(type: LinkedScreen.self, index: state.links.count)
        screenContext.environment.navigationScreenDepth = stackDepth
        if !context.isMeasuring {
            renderCoveredLinks(state.links.dropLast(), over: depth, coordinator: coordinator, context: columnContext)
        }
        let column =
            if let link {
                observingBodyClosure(of: Self.self, context: screenContext) {
                    coordinator.destination(for: link, atDepth: stackDepth)
                }.map {
                    TUIView.renderToBuffer($0, context: screenContext)
                } ?? FrameBuffer()
            } else {
                renderColumn(top, context: columnContext, toggleState: toggleState)
            }
        let published = collectsTitle ? preferences?.pop() : nil
        if !context.isMeasuring {
            // The keyboard stays in the split when the section that held it
            // went with the columns the collapse put away.
            endToggleRender(
                toggleState: toggleState, visibleColumns: [top], context: context, focusManager: focusManager)
        }

        let content = NavigationBar.padded(column, toWidth: width, height: columnHeight)
        guard stackDepth > 0 else { return content }
        var barContext = context
        if let section { barContext.environment.activeFocusSectionID = section }
        var buffer = NavigationBar(coordinator: coordinator).render(
            title: published?[NavigationTitleKey.self] ?? "",
            subtitle: published?[NavigationSubtitleKey.self] ?? "",
            hidesBack: published?[NavigationBackButtonHiddenKey.self] ?? false,
            hidesTitle: published?[ToolbarTitleRemovedKey.self] == true || context.environment.toolbarTitleRemoved,
            width: width, escapeHandlerSlot: escapeHandlerSlot, context: barContext)
        buffer.appendVertically(content)
        return buffer
    }

    /// Renders the columns behind the one on top, off-screen, for their
    /// `@State` and their titles: each records its `navigationTitle` at its
    /// depth, for the bar's trail.
    private func renderColumnsBehind(
        _ behind: ArraySlice<NavigationSplitViewColumn>, coordinator: NavigationCoordinator,
        context: RenderContext
    ) {
        guard !behind.isEmpty else { return }
        // Their links and destinations are this stack's, as the column on
        // top's are: a destination a column behind declared still says what
        // a link it pushed shows.
        var context = context
        context.environment.navigationCoordinator = coordinator
        // Not a demand for a frame but a refusal to be cached, as a navigation
        // stack's root render is: served from a memo, the columns behind would
        // not render, and `endRenderPass` would prune the `@State` this exists
        // to keep.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        for (depth, column) in zip(behind.indices, behind) {
            var backdrop = context.isolatedForBackground()
            backdrop.environment.navigationScreenDepth = depth
            let preferences = backdrop.environment.preferenceStorage
            preferences?.push()
            _ = backdrop.withThrowawayFrameDemand { hidden in renderColumnContent(column, context: hidden) }
            coordinator.recordTitle(preferences?.pop()[NavigationTitleKey.self] ?? "", atDepth: depth, buried: true)
        }
    }

    /// Keeps the state of the linked screens under the one on top, pushed over
    /// the column at `column`, and runs their bodies when what they read
    /// changes, as a navigation stack does its covered screens'
    /// (`_NavigationStackCore.renderCoveredScreens`).
    private func renderCoveredLinks(
        _ covered: ArraySlice<AnyHashable>, over column: Int, coordinator: NavigationCoordinator,
        context: RenderContext
    ) {
        for (index, link) in zip(1..., covered) {
            var screen = context.withChildIdentity(type: LinkedScreen.self, index: index)
            screen.environment.navigationScreenDepth = column + index
            // Its own identity too: a retained subtree is its root's strict
            // descendants.
            screen.stateStorage?.markActive(screen.identity)
            screen.stateStorage?.retainSubtree(screen.identity)
            let declared = observingBodyClosure(of: Self.self, context: screen) {
                coordinator.declared(for: link, atDepth: column + index)
            }
            guard let declared else { continue }
            coordinator.renderCovered(
                declared.view, declaration: declared.declaration, depth: column + index, at: screen
            ) { hidden in _ = TUIView.renderToBuffer(declared.view, context: hidden) }
        }
    }

    /// Keeps the state of the columns ahead of the one on top, as a tab view
    /// keeps its hidden tabs': not drawn, so no `task` of theirs starts, but
    /// their `@State` stays.
    /// Pruned, a split that collapsed with its sidebar on top, for a terminal
    /// narrowed for a moment or a compact size class, expanded again with its
    /// content and detail started over. Each column is a branch of its own
    /// (``columnIdentityContext(of:column:in:)``), where it renders whether
    /// the split is collapsed or not.
    private func retainColumnsAhead(_ ahead: ArraySlice<NavigationSplitViewColumn>, context: RenderContext) {
        guard let stateStorage = context.stateStorage else { return }
        for column in ahead {
            // The branch itself as well as what is below it: a retained subtree
            // is its root's strict descendants.
            let branch = context.identity.branch(sectionName(of: column))
            stateStorage.markActive(branch)
            stateStorage.retainSubtree(branch)
        }
    }

    /// Hands the column on top its ways along the stack: `\.dismiss` goes back
    /// a column, and its lists show the next column when a row is chosen
    /// (``EnvironmentValues/compactColumnAdvance``).
    private func wireCompactActions(
        position: CompactColumnPosition, depth: Int, hasLink: Bool, columnContext: inout RenderContext
    ) {
        let state = position.state
        if depth > 0 || hasLink {
            state.dismiss.action = { state.coordinator.pop() }
            columnContext.environment.dismiss = DismissAction(box: state.dismiss)
        }
        // A linked screen's lists are not a column's: choosing a row there
        // shows no next column.
        guard !hasLink, depth < position.columns.count - 1 else {
            // The last column has no next one, and an enclosing collapsed
            // split's is not this split's.
            if columnContext.environment.compactColumnAdvance != nil {
                columnContext.environment.compactColumnAdvance = nil
            }
            return
        }
        let focusManager = columnContext.environment.focusManager
        let columnSection = columnContext.environment.activeFocusSectionID
        state.advance.action = {
            // Not from a sheet or a popover over the split, whose lists are in
            // the column's environment too — but from a split in a sheet, yes.
            guard focusManager?.holdsKeyboard(outside: columnSection) != true else { return }
            position.show(depth: position.depth + 1)
        }
        columnContext.environment.compactColumnAdvance = CompactColumnAdvance(box: state.advance)
    }
}
