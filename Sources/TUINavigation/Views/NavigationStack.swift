//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStack.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - NavigationStack

// Covered lazy rows wait: a deliberate deviation, the owner's ruling A-NAVHIDDEN-1 (b),
// 2026-11-30; measured in `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-lazy.out`.
/// A view that displays a root view and lets you push additional views over it.
/// Matches SwiftUI's type of the same name.
///
/// ```swift
/// NavigationStack {
///     List(recipes) { recipe in
///         NavigationLink(recipe.name, value: recipe)
///     }
///     .navigationTitle("Recipes")
///     .navigationDestination(for: Recipe.self) { recipe in
///         RecipeView(recipe: recipe)
///             .navigationTitle(recipe.name)
///     }
/// }
/// ```
///
/// The stack shows its root until something is pushed; from then on it shows
/// the top of the path, under a navigation bar carrying the trail of
/// ``navigationTitle(_:)-(LocalizedStringKey)``s that got you there:
///
/// ```
///   Planets  ›  Mars  ›  Deimos  ›  Copernicus Rim
/// ```
///
/// Every crumb but the last is a `Button` — a Tab stop, and clicking or
/// activating one pops straight back to that depth rather than one screen at a
/// time. **Escape** and `@Environment(\.dismiss)` still pop one, from anywhere
/// in the pushed screen.
///
/// The trail gives way as the terminal narrows: first its middle is elided
/// (`Planets  ›  …  ›  Copernicus Rim`), keeping the two ends that orient you;
/// then, when even that will not fit, the bar falls back to a single **‹ Back**
/// button and the truncated title. The bar's height never changes through any of
/// this — see `ChromeStyle.barHeight(contentRows:)`.
///
/// ## Where the path lives
///
/// With no `path` argument the stack keeps the path itself, which is all most
/// apps need. Bind one when you want to read or change it — deep-linking, or
/// returning to the root from several screens down:
///
/// - `NavigationStack(path: $recipes)` — a homogeneous stack. `Data` is any
///   `RangeReplaceableCollection` of `Hashable` values.
/// - `NavigationStack(path: $path)` with a ``NavigationPath`` — a
///   heterogeneous stack, where different screens push different types.
///
/// ## TUI-specific behaviour
///
/// - The bar is exactly two rows (title row + rule) whatever the title is, so
///   the space left for content never depends on the content.
/// - The root keeps rendering while a screen is pushed — off-screen, and
///   isolated from focus and key events the way a modal's backdrop is. That is
///   what keeps the root's `@State` (a scroll position, a selection) alive to
///   come back to, and what keeps its `.navigationDestination(for:)`
///   registrations current. Its lazy containers (`List`, `Table`, the lazy
///   stacks and grids) draw no rows meanwhile, keeping the rows' state, their
///   scroll positions, selection and focus for the pop, whose frame draws them;
///   a covered row's `onChange`, `onAppear` and `.task` wait for it, and a
///   destination declared inside a lazy row is not found while it is covered.
///   SwiftUI's covered `List` and `Table` wait as well; its lazy stacks and
///   grids evaluate their changed rows, which TUI's do not, on purpose.
/// - A screen comes and goes at once, unless it zooms
///   (`.navigationTransition(.zoom(sourceID:in:))` on the screen, with
///   ``View/matchedTransitionSource(id:in:)`` on the view it zooms from): it is
///   then revealed from its source's frame, and folded back into it when it is
///   popped (``ZoomNavigationTransition``); a picture on it is scaled and moved
///   with the rectangle rather than cut by it.
public struct NavigationStack<Root: View> {

    /// Where the path is kept. Every case is normalised to the same pair of
    /// closures at render time, so the core has one path model to work with.
    enum PathStorage {
        /// The stack's own `@State` — `NavigationStack { … }`.
        case owned
        /// A path binding — a ``NavigationPath`` or a typed collection —
        /// erased to `AnyHashable` and back. `keeps` says which pushed values
        /// go into the binding; the rest (the screens a view-destination link
        /// or a `navigationDestination(isPresented:)` pushes) are kept beside
        /// it, in ``ownedPath``, as SwiftUI keeps them out of either kind of
        /// path.
        case bound(
            read: () -> [AnyHashable], write: ([AnyHashable]) -> Void, keeps: (AnyHashable) -> Bool)
    }

    let root: Root
    let storage: PathStorage

    /// The destination registry and path accessors. `@State` so it is ONE
    /// object across frames: a link rendered now installs a button action that
    /// must still find this stack's path when it fires later.
    @State private var coordinator = NavigationCoordinator()

    /// The path, when the stack owns it (``PathStorage/owned``); with a
    /// binding (``PathStorage/bound``), the whole path as last written, the
    /// screens kept out of the binding included.
    @State private var ownedPath: [AnyHashable] = []

    /// Creates a navigation stack that manages its own path.
    public init(@ViewBuilder root: () -> Root) {
        self.root = root()
        self.storage = .owned
    }

    /// Creates a navigation stack backed by a ``NavigationPath``, for screens
    /// driven by values of more than one type.
    ///
    /// - Parameters:
    ///   - path: The path to read and write.
    ///   - root: The view at the bottom of the stack.
    public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) {
        self.root = root()
        // A view destination's screen is pushed as a `NavigationViewToken`,
        // which is no value of the app's: in the path it counted in `count`
        // and made `codable` nil. SwiftUI keeps such a screen out of a
        // `NavigationPath` as out of a typed path (measured,
        // `Tools/SwiftUIProbes/Navigation path and view destinations/navpath.out`),
        // so the stack keeps it beside the binding.
        let keeps: (AnyHashable) -> Bool = { !($0.base is NavigationViewToken) }
        self.storage = .bound(
            read: { path.wrappedValue.elements },
            write: { path.wrappedValue = NavigationPath(erased: $0.filter(keeps)) },
            keeps: keeps)
    }

    /// Creates a navigation stack backed by a collection of hashable values.
    ///
    /// - Parameters:
    ///   - path: The collection of values to show screens for.
    ///   - root: The view at the bottom of the stack.
    public init<Data>(path: Binding<Data>, @ViewBuilder root: () -> Root)
    where
        Data: MutableCollection & RandomAccessCollection & RangeReplaceableCollection,
        Data.Element: Hashable
    {
        self.root = root()
        self.storage = .bound(
            read: { path.wrappedValue.map { PushedNavigationValue.erase($0) } },
            // A typed path can hold only its own element type, so only those
            // go back into it; the screens that are not values of it stay in
            // the stack (`accessors()`), as SwiftUI keeps them off the path.
            write: { erased in
                path.wrappedValue = Data(erased.compactMap { PushedNavigationValue.value(of: $0).base as? Data.Element })
            },
            keeps: { PushedNavigationValue.value(of: $0).base is Data.Element })
    }

    /// The content and behavior of this view.
    @MainActor public var body: some View {
        let accessors = accessors()
        return _NavigationStackCore(
            root: root,
            coordinator: coordinator,
            read: accessors.read,
            write: accessors.write)
    }

    /// The path accessors for whichever storage this stack was built with.
    @MainActor private func accessors() -> (read: () -> [AnyHashable], write: ([AnyHashable]) -> Void) {
        switch storage {
        case .owned:
            let binding = $ownedPath
            return ({ binding.wrappedValue }, { binding.wrappedValue = $0 })
        case .bound(let read, let write, let keeps):
            // The binding holds the values; a view-destination link's screen
            // and a `navigationDestination(isPresented:)`'s are not the app's
            // values. Written to a typed binding they were dropped, so such a
            // screen never appeared and its flag was set straight back to
            // false; written to a `NavigationPath` they counted as values.
            // They live in `ownedPath` beside the values they were pushed over.
            let shadow = $ownedPath
            return (
                {
                    let merged = Self.merging(shadow.wrappedValue, over: read(), keeps: keeps)
                    // The kept path follows what the app did to the binding,
                    // once, when it is read. Left as last written, a screen
                    // taken off with the value under it came back when the app
                    // pushed that value again: a pop to the root and a return
                    // to the screen showed the screen's destination once more.
                    // Nothing kept, nothing to remember: the binding says it all.
                    let kept = merged.contains { !keeps($0) } ? merged : []
                    if kept != shadow.wrappedValue { shadow.wrappedValue = kept }
                    return merged
                },
                { erased in
                    shadow.wrappedValue = erased
                    write(erased)
                }
            )
        }
    }

    // Measured: `Tools/SwiftUIProbes/Navigation path and view destinations/navpath.out`,
    // cases D to H.
    /// The path a bound stack shows: `shadow`, the whole path as last
    /// written, so long as the values in it are still the binding's own; then
    /// whatever the binding holds beyond them.
    ///
    /// A screen the binding cannot hold (`keeps` false) stays where it was
    /// pushed for as long as the values beneath it do. Where the app changed
    /// the binding itself, the path is the shadow up to the first value that
    /// no longer matches, and the binding's values from there: popping a value
    /// in the app's own code pops what was pushed over it too. A value the app
    /// appends takes the place of the screens kept over the last value still
    /// there, as SwiftUI's does; the stack's own pushes are in `shadow`
    /// already, so they go on top.
    static func merging(
        _ shadow: [AnyHashable], over typed: [AnyHashable], keeps: (AnyHashable) -> Bool
    ) -> [AnyHashable] {
        guard !shadow.isEmpty else { return typed }
        var merged: [AnyHashable] = []
        var matched = 0
        // How much of `merged` ends with the last value that matched; what
        // follows it is kept screens, which stay only if nothing is appended.
        var throughLastValue = 0
        for element in shadow {
            if !keeps(element) {
                merged.append(element)
                continue
            }
            guard matched < typed.count, typed[matched] == element else { break }
            merged.append(element)
            matched += 1
            throughLastValue = merged.count
        }
        if matched < typed.count { merged.removeSubrange(throughLastValue...) }
        merged.append(contentsOf: typed[matched...])
        return merged
    }
}
extension NavigationStack: View {}

// MARK: - Core

/// Renders the root, or the top of the path over it.
///
/// A `_*Core` because two things here are procedural and cannot be composed:
/// rendering the root purely for its side effects while showing something else,
/// and reading the screen's `navigationTitle` preference back out after
/// rendering it, to draw a bar whose height was fixed before either happened.
private struct _NavigationStackCore<Root: View>: View, Renderable, Layoutable {
    let root: Root
    let coordinator: NavigationCoordinator
    let read: () -> [AnyHashable]
    let write: ([AnyHashable]) -> Void

    var body: Never {
        fatalError("_NavigationStackCore renders via Renderable")
    }

    // MARK: Measurement

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let elements = read()
        var childContext = context
        childContext.environment.navigationCoordinator = coordinator
        // The screen's `containerRelativeFrame` container: the stack, less the
        // bar a pushed screen sits under. Set, not noted, from a measure.
        childContext = childContext.publishingContainerSize(
            CellSize(
                width: max(0, proposal.width ?? context.availableWidth),
                height: max(0, (proposal.height ?? context.availableHeight) - (elements.isEmpty ? 0 : NavigationBar.height))),
            noting: false)

        guard let top = elements.last else {
            let rootContext = childContext.withChildIdentity(type: type(of: root))
            defer { context.notePulledContainer(holding: { [rootContext.identity] }) }
            return measureChild(root, proposal: proposal, context: rootContext)
        }

        let bar = NavigationBar.height
        let inner = ProposedViewSize(
            width: proposal.width,
            height: proposal.height.map { max(0, $0 - bar) })
        childContext = childContext.withAvailableSize(
            width: childContext.availableWidth,
            height: max(0, childContext.availableHeight - bar))
        setScreenEnvironment(of: &childContext, depth: elements.count, stack: context)

        let screenChildContext = childContext.withChildIdentity(type: NavigationScreen.self, index: elements.count)
        // A lazy stack on the pushed screen is pulled through the bar
        // (`PulledChromeRelay`): files this stack as holding one, once the
        // screen is measured below, which files the lazy stack.
        defer { context.notePulledContainer(holding: { [screenChildContext.identity] }) }
        let destination = observingBodyClosure(of: Self.self, context: screenChildContext, observesWhenMeasuring: true) {
            coordinator.destination(for: top, atDepth: elements.count)
        }
        guard let destination else {
            return ViewSize(
                width: proposal.width ?? 0, height: bar,
                isWidthFlexible: true, isHeightFlexible: false)
        }
        let size = measureChild(
            destination, proposal: inner,
            context: screenChildContext)
        return ViewSize(
            width: size.width, height: size.height + bar,
            isWidthFlexible: size.isWidthFlexible, isHeightFlexible: size.isHeightFlexible)
    }

    // MARK: Rendering

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Re-point the coordinator at this frame's binding before anything in
        // the subtree can capture it. Render passes only: a measure pass would
        // install identical closures for no gain, and persistent state is not
        // a measure's to touch.
        if !context.isMeasuring {
            coordinator.read = read
            coordinator.write = write
            // The links below register their destinations under this pass,
            // and the ones that did not are swept at its end — after the
            // screens have rendered, against the path as it then stands.
            coordinator.beginRegistrationPass()
            // What popped screens declared goes with them, and so do the
            // names the bar's trail had for them.
            let standing = read()
            coordinator.forgetDestinations(above: standing.count)
            coordinator.forgetTitles(offPath: standing)
        }
        defer { if !context.isMeasuring { coordinator.endRegistrationPass() } }

        let elements = read()
        // Where the stack is, asked only on a frame it may zoom — before
        // anything renders, for the ordinal its marker's id is.
        let ask =
            !context.isMeasuring && coordinator.zoom.needsOrigin(depth: elements.count)
            ? context.makeGeometryAsk(role: .reader) : nil
        var base = context
        base.environment.navigationCoordinator = coordinator
        // The root's place; each pushed screen states its own (`renderScreen`).
        base.environment.navigationScreenDepth = 0
        // The screen's `containerRelativeFrame` container: the stack, less the
        // bar a pushed screen sits under.
        base = base.publishingContainerSize(
            CellSize(
                width: max(0, context.availableWidth),
                height: max(0, context.availableHeight - (elements.isEmpty ? 0 : NavigationBar.height))))

        // Each depth is its own focus section, so walking into a screen and
        // back restores the focus the level you left was holding — the same
        // thing a dismissed modal does. Without it the pop landed on whichever
        // control registered first, so returning from a planet always put the
        // focus back on the first planet rather than on the one you opened.
        //
        // Before anything renders: the level being returned TO registers its
        // focusables during this pass, and it must do so with the deeper
        // section already gone.
        let path = context.identity.path
        if !context.isMeasuring,
            let section = coordinator.enterSection(
                depth: elements.count, context: context,
                // Depth 0 has no section of its own: the root is the page's.
                sectionID: { depth in depth > 0 ? Self.sectionID(base: path, depth: depth) : nil })
        {
            base.environment.activeFocusSectionID = section
        }

        guard let top = elements.last else {
            let buffer = TUIView.renderToBuffer(
                root, context: base.withChildIdentity(type: type(of: root)))
            return zoomed(buffer, depth: 0, declared: nil, ask: ask, context: context)
        }

        // The root still renders — off-screen, and isolated from focus and key
        // events exactly as a modal's backdrop is. Its buffer (and with it
        // every hit-test region) is dropped, so nothing on it can be reached;
        // what survives is its `@State`, which `endRenderPass` would otherwise
        // prune the moment it stopped rendering, and its
        // `.navigationDestination(for:)` registrations, which stay current
        // because the closures are re-captured each frame.
        //
        // `withThrowawayFrameDemand` because the buffer is dropped WHOLE. A
        // root that read the pulse phase, or asked the scheduler for a
        // lattice, went on driving the loop at its own rate from behind the
        // screen covering it — the isolation above covers every channel by
        // which the invisible root could reach the USER, and left it the two
        // by which it reached the CLOCK.
        //
        // Its lazy containers draw none of their rows meanwhile, keeping their
        // state for the pop (`isCoveredByPushedScreen`): the owner's ruling
        // A-NAVHIDDEN-1 (b), 2026-11-30. The body still runs, as SwiftUI's
        // covered root's does; what the rows read waits for the pop, as a
        // covered `List`'s and `Table`'s rows do in SwiftUI.
        if !context.isMeasuring {
            var backdrop = base.isolatedForBackground()
            backdrop.environment.isCoveredByPushedScreen = true
            // Collect the root's title while it renders, because this is the
            // only place it is ever published — the bar draws for pushed
            // screens, so nothing else sees depth 0's name, and the crumb trail
            // would start with an anonymous "…" no matter how wide the terminal.
            let preferences = backdrop.environment.preferenceStorage
            // Declared like the screen's collection in `renderScreen`, and on
            // the LIVE tracker rather than the backdrop's throwaway: this one
            // is not a demand for a frame but a refusal to be cached, and it
            // is load-bearing. Served from a memo this whole branch is skipped,
            // the root does not render, and `endRenderPass` prunes the `@State`
            // the render exists to keep.
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            preferences?.push()
            _ = backdrop.withThrowawayFrameDemand { hidden in
                TUIView.renderToBuffer(root, context: hidden.withChildIdentity(type: type(of: root)))
            }
            coordinator.recordTitle(preferences?.pop()[NavigationTitleKey.self] ?? "", atDepth: 0, buried: true)
        }

        // The screens under the one on top keep their state while covered, as
        // SwiftUI's do: not drawn, but retained, so the prune at the end of the
        // pass leaves it. Each depth is its own identity (`NavigationScreen`),
        // so what is pushed over a screen starts afresh rather than with its
        // state, and a popped screen, retained no longer, is forgotten. The
        // identity is the depth and not the value, as SwiftUI's is: a value
        // replaced at a depth in one action, buried or on top, is the same
        // screen showing the new value, its state kept (measured,
        // `Tools/SwiftUIProbes/Navigation identities (H-69)/navident.out`).
        if !context.isMeasuring, elements.count > 1, let stateStorage = base.stateStorage {
            for depth in 1..<elements.count {
                // The screen's own identity as well as what is below it: a
                // retained subtree is its root's strict descendants.
                let screen = base.identity.child(type: NavigationScreen.self, index: depth)
                stateStorage.markActive(screen)
                stateStorage.retainSubtree(screen)
            }
        }
        let screen = renderScreen(top: top, depth: elements.count, context: base)
        return zoomed(screen.buffer, depth: elements.count, declared: screen.zoom, ask: ask, context: context)
    }

    /// `buffer` as the zoom running or starting draws it
    /// (``NavigationCoordinator/zoomed(_:depth:declared:origin:context:)``),
    /// with the stack's marker when it asked where it is.
    private func zoomed(
        _ buffer: FrameBuffer, depth: Int, declared: MatchedGeometryKey?, ask: GeometryAsk?, context: RenderContext
    ) -> FrameBuffer {
        guard !context.isMeasuring else { return buffer }
        var drawn = coordinator.zoomed(
            buffer, depth: depth, declared: declared, origin: { ask?.observation(in: .global)?.origin },
            context: context)
        if let ask {
            ask.finishRecording(size: buffer.cellSize)
            if context.geometryCoordinator?.register(ask) == true {
                drawn.hitTestRegions.append(.geometryMarker(ask.id))
            }
        }
        return drawn
    }

    /// A focus section per stack, per depth. Structural identity, never the
    /// pushed value: two stacks on one page must not share a section, and the
    /// same value pushed twice is two different places to come back to.
    static func sectionID(base: String, depth: Int) -> String {
        "navigation-\(base)-\(depth)"
    }

    /// Sets what a pushed screen reads of the stack it is on: measured as well
    /// as drawn. The screen a view destination pushes is one value for as long
    /// as its link is, so whatever its body was last evaluated in is what its
    /// `@Environment` reads in an action. Measured without this, by a stack
    /// around the navigation stack, its button's `dismiss()` was the window's.
    private func setScreenEnvironment(of screen: inout RenderContext, depth: Int, stack context: RenderContext) {
        // Escape and `\.dismiss` both mean "go back" from inside a pushed
        // screen, which is what SwiftUI's dismiss does in a stack.
        // One box for the stack's life, kept at its identity, not in the
        // coordinator, which its action holds: a new action each render
        // differed from the last on every frame, and every memo in a pushed
        // screen keyed by its environment missed on every frame
        // (`presentationDismissAction`).
        let coordinator = coordinator
        screen.environment.dismiss = presentationDismissAction(
            context: context, propertyIndex: StateStorage.StateKey.navigationStackDismissIndex
        ) {
            coordinator.pop()
        }
        screen.environment.navigationScreenDepth = depth
    }

    /// Renders the pushed screen with its navigation bar above it, and says
    /// which zoom it declared (``View/navigationTransition(_:)``).
    private func renderScreen(
        top: AnyHashable, depth: Int, context: RenderContext
    ) -> (buffer: FrameBuffer, zoom: MatchedGeometryKey?) {
        let width = max(0, context.availableWidth)
        let contentHeight = max(0, context.availableHeight - NavigationBar.height)

        var screenContext = context.withAvailableSize(width: width, height: contentHeight)
        setScreenEnvironment(of: &screenContext, depth: depth, stack: context)

        // Where the stack's Escape handler goes: BEHIND everything the screen is
        // about to register, although whether to register it at all is only
        // known once the screen has rendered (see `NavigationBar.render`). Read now, before
        // the first of the screen's handlers lands.
        let escapeHandlerSlot = context.environment.keyEventDispatcher?.handlerCount ?? 0

        // Collect the screen's own preferences so the bar can read the title it
        // set — and only the title IT set, not one an ancestor published.
        let preferences = screenContext.environment.preferenceStorage
        // Collecting observes this pass's preferences, as `onPreferenceChange`
        // does, and is declared to any value-memoizing ancestor for the same
        // reason: a served buffer runs no collection. Render passes only, like
        // every declaration.
        if !context.isMeasuring {
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            // The screen's top-bar items go in this bar, not the window's
            // (`NavigationBarItems`): inside an app, on a drawn walk.
            if context.environment.windowChrome != nil {
                coordinator.barItems.begin()
                screenContext.environment.navigationBarItems = coordinator.barItems
            }
        }
        preferences?.push()
        var screenChildContext = screenContext.withChildIdentity(type: NavigationScreen.self, index: depth)
        // A pulled view on the screen is handed the request below the bar,
        // and the stack draws the bar only while the band holds the screen's
        // first row.
        let relay = PulledChromeRelay(
            context: context, linesAbove: NavigationBar.height, linesBelow: { 0 },
            addressing: screenChildContext.identity)
        if let relay { screenChildContext = relay.contentContext(screenChildContext) }
        var content =
            observingBodyClosure(of: Self.self, context: screenChildContext) {
                coordinator.destination(for: top, atDepth: depth)
            }.map {
                TUIView.renderToBuffer(
                    $0, context: screenChildContext)
            } ?? FrameBuffer()
        // The screen's transition is this stack's alone: merged up, it was
        // the transition of the screen of a stack this one is in, which
        // folded that screen into this one's source when it was popped.
        var zoom: MatchedGeometryKey?
        let published = preferences?.pop { zoom = $0.removeValue(for: NavigationZoomKey.self) }
        let title = published?[NavigationTitleKey.self] ?? ""
        let subtitle = published?[NavigationSubtitleKey.self] ?? ""
        let hidesBack = published?[NavigationBackButtonHiddenKey.self] ?? false
        // `.toolbar(removing: .title)` in the screen, or on or above the stack.
        let hidesTitle =
            published?[ToolbarTitleRemovedKey.self] == true || context.environment.toolbarTitleRemoved

        // A band is as tall as the lines it holds, not the screen.
        content = NavigationBar.padded(content, toWidth: width, height: relay == nil ? contentHeight : content.height)

        var buffer = NavigationBar(coordinator: coordinator).render(
            title: title, subtitle: subtitle, hidesBack: hidesBack, hidesTitle: hidesTitle, width: width,
            escapeHandlerSlot: escapeHandlerSlot,
            items: screenContext.environment.navigationBarItems, context: context)
        buffer.appendVertically(content)
        return (relay.map { $0.banded(buffer, content: content) } ?? buffer, zoom)
    }
}

/// A pushed screen is the stack's child at its depth, among the others it
/// keeps, so a lazy stack on it is pulled only because the stack is a
/// container that forwards (`ScrollPlacing`).
extension _NavigationStackCore: ScrollPlacing {}

// MARK: - Identity tags

// Measured: `Tools/SwiftUIProbes/Navigation identities (H-69)/navident.out`, case 1.
/// Identity tag for a pushed screen, with its depth as the index: each depth
/// is a place of its own, so a screen pushed over another of the same shape
/// does not inherit its `@State`, and the one under it, retained while covered,
/// comes back with its own. Coming back must not find the screen's state filed
/// under the destination view's type either, which a tag of the stack's own
/// keeps it from.
///
/// Not the pushed value: SwiftUI keys a screen by its place on the path, so
/// `path[0] = 2`, or `removeLast()` and `append(2)` with no frame between,
/// keeps the screen that showed `1`, with its `@State`, its running `.task`
/// and no `onAppear`, and its body draws `2`.
/// A destination of another type at the depth is a different view, and starts
/// afresh as any erased view of a new type does.
private enum NavigationScreen {}
