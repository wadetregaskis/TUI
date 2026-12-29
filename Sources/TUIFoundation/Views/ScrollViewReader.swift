//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollViewReader.swift
//
//  SwiftUI-parity programmatic scrolling: ScrollViewReader hands its content
//  a ScrollViewProxy whose scrollTo(_:anchor:) scrolls the scroll views
//  inside to the row with the matching identity — a ForEach element's, or a
//  View.id(_:) tag — same-frame, and in O(window) via the seek machinery of
//  "Locating things without drawing them" (the request rides the
//  ScrollContentWindow handshake; the windowed stack that finds the key
//  renders its band AT the resolved offset).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - ScrollViewProxy

/// A proxy value for programmatically scrolling the scroll views within an
/// enclosing ``ScrollViewReader``'s content. Matches SwiftUI's type of the
/// same name.
@MainActor
public struct ScrollViewProxy {
    let registry: ScrollToRegistry

    /// Scrolls the reader's scroll views so the row identified by `id`
    /// is visible. Matches SwiftUI's signature exactly.
    ///
    /// `id` is an identity within the scroll view's content: a `ForEach`
    /// element's — `proxy.scrollTo(item.id)` for a data-driven list, or the
    /// element value itself for `ForEach(0..<n, id: \.self)` — or a tag
    /// ``View/id(_:)`` bound: to one of the content stack's own children, the
    /// spelling SwiftUI's own `ScrollViewReader` example is built out of, to a
    /// `ForEach` row's view, or to a view inside a row. And at any depth: a
    /// row of a lazy stack under a title, in a box or in the rows of an outer
    /// lazy stack is found too. A tag no row's own id matches is looked for
    /// by building the rows before it, rows never drawn included, once per
    /// call; an id a row has is found without building any. An unknown id is
    /// a no-op, as in SwiftUI.
    ///
    /// - Parameters:
    ///   - id: The identity of the row to scroll to.
    ///   - anchor: Where the row lands in the viewport — `.top`,
    ///     `.center`, `.bottom` — or `nil` (the default) for minimal
    ///     movement: scroll just enough to make the row visible, not at
    ///     all if it already is.
    ///
    /// On a purely horizontal scroll view the id names a column of the
    /// `HStack` or `LazyHStack` that is its content, and the anchor's `x`
    /// places it: `.leading`, `.center`, `.trailing`, or `nil` for minimal
    /// movement.
    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {
        // A tag inside a row of a `LazyVStack` or a `List` is found too, where
        // SwiftUI's finds only one on the row's own view (probed:
        // Tools/SwiftUIProbes/Scroll targets inside ForEach rows (LAZY-1206)).
        // LAZY-1206 E: approved by the owner 2026-12-08, SCROLLTO-TAG-IN-ROW (a)
        // (deviations doc, R18).
        // The SAME stringification ForEach derives its identity keys with,
        // so the key comparison in the seek paths is exact.
        // An anchor of the call's own wins; without one, a `withTransaction`
        // around the call may name it (`Transaction.scrollTargetAnchor`).
        registry.scrollTo(
            key: identityKey(id), anchor: anchor ?? Transaction.ambient?.scrollTargetAnchor, id: ScrollTargetID(AnyHashable(id)))
    }
}

// MARK: - ScrollViewReader

/// A view whose content builder receives a ``ScrollViewProxy`` capable of
/// scrolling the scroll views it contains. Matches SwiftUI's type of the
/// same name.
///
/// A reader in a scroll view's content scrolls that scroll view too, as
/// SwiftUI's does: `ScrollView { ScrollViewReader { proxy in … } }`. A
/// vertical scroll view in a vertical one's content, given no height, is its
/// content's height and scrolls nothing; a reader in it scrolls the outer one.
///
/// A reader in another reader's content takes nothing away from it: both
/// proxies reach the scroll views in the inner one.
///
/// ```swift
/// ScrollViewReader { proxy in
///     ScrollView {
///         LazyVStack {
///             ForEach(0..<1_000_000, id: \.self) { i in Text("row \(i)") }
///         }
///     }
///     Button("Jump to the middle") { proxy.scrollTo(500_000, anchor: .center) }
/// }
/// ```
public struct ScrollViewReader<Content: View> {
    /// The reader's content, given the proxy.
    public var content: (ScrollViewProxy) -> Content

    /// The proxy↔scroll-view rendezvous. `@State` so the SAME registry
    /// survives across frames: a proxy captured by a closure in frame 1
    /// must still reach a scroll view that registers in frame 50.
    @State private var registry = ScrollToRegistry()

    /// The registry of the scroll view this reader stands in, if any: the
    /// nearest around it that scrolls (``EnvironmentValues/enclosingScrollToRegistry``).
    @Environment(\.enclosingScrollToRegistry) private var enclosingRegistry

    /// The registry of the reader this one stands in, if any, whose proxy
    /// reaches the scroll views in this one too (``ScrollToRegistry/outer``).
    @Environment(\.scrollToRegistry) private var outerRegistry

    /// Creates a reader whose `content` receives the scrolling proxy.
    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {
        self.content = content
    }

    /// The views that make up this one.
    @MainActor @ViewBuilder public var body: some View {
        // A reader in a scroll view's content scrolls that scroll view, as in
        // SwiftUI (`ScrollView { ScrollViewReader { proxy in … } }`), as well
        // as any in its own content. `let _ =`: a builder takes declarations,
        // not a bare assignment.
        // swiftlint:disable:next redundant_discardable_let
        let _ = registry.enclosing = enclosingRegistry
        // swiftlint:disable:next redundant_discardable_let
        let _ = registry.outer = outerRegistry
        content(ScrollViewProxy(registry: registry))
            .environment(\.scrollToRegistry, registry)
    }
}
extension ScrollViewReader: View {}

// MARK: - Registry

/// A scrolling view a ``ScrollViewProxy`` reaches: a `ScrollView`'s handler,
/// or a `List`'s or a `Table`'s, each resolving the request its next render
/// finds parked against its own rows.
package protocol ScrollToTarget: AnyObject {
    /// The request the next render resolves, one-shot: cleared whether or not
    /// the key was found, as an unknown id is a no-op in SwiftUI.
    var pendingScrollTo: ScrollToRequest? { get set }
}

extension ScrollViewHandler: ScrollToTarget {}

/// The rendezvous between a proxy (used at event time or from async
/// contexts) and the scroll views in a reader's content (which register
/// during render): `scrollTo` parks the request on every live handler and
/// wakes the render loop; the next frame resolves and applies it.
///
/// Not `@MainActor` — like the handlers themselves, it is only ever touched
/// from the render loop and event dispatch (both main-actor); staying
/// nonisolated lets `@State` hold it and view inits create it.
package final class ScrollToRegistry {
    private struct Entry {
        weak var handler: (any ScrollToTarget)?
        let identity: ViewIdentity
        /// The link of the cache the scroll view rendered with: the queue a
        /// `@State` write reports to. Not the cache, and not weakly — see
        /// `RenderCache.Link`.
        let renderCacheLink: RenderCache.Link?
    }

    /// Live scroll views, keyed by identity path so a re-render refreshes
    /// its entry in place. Handlers are held weakly: a scroll view that
    /// leaves the tree dies with its state, and its entry is swept on the
    /// next `scrollTo`, or by ``register(handler:identity:renderCache:)``
    /// once the table has doubled.
    private var entries: [String: Entry] = [:]

    /// The size at which a registration that adds an entry sweeps out the
    /// dead ones first: twice what was live after the last sweep, and never
    /// less than ``minimumSweepThreshold``.
    private var sweepThreshold = ScrollToRegistry.minimumSweepThreshold

    /// The smallest ``sweepThreshold``: a reader with a handful of scroll
    /// views never sweeps at all.
    static let minimumSweepThreshold = 64

    /// How many scroll views are on record, live or dead. For tests.
    var entryCount: Int { entries.count }

    /// A reader's registry: the registry of the scroll view the reader stands
    /// in, which a request goes on to (``scrollTo(key:anchor:)``). Weak: it is
    /// that scroll view's state, and leaves with it.
    weak var enclosing: ScrollToRegistry?

    // Measured: `Tools/SwiftUIProbes/Small parity items (1228)/smallbits.out`, "nested readers".
    /// A reader's registry: the registry of the reader that one stands in,
    /// which is told of every scroll view this one is, so that the outer
    /// reader's proxy reaches them as SwiftUI's does. A request is not passed
    /// on through it, so none reaches a scroll view twice.
    weak var outer: ScrollToRegistry?

    /// Registers (or refreshes) a scrolling view for this frame.
    ///
    /// Only a NEW identity can grow the table, so only that sweeps, and only
    /// once the table has doubled since the last sweep: a constant amortised
    /// cost per scroll view ever added, and none on the frames that merely
    /// refresh. Without it the dead were dropped only by `scrollTo`, and a
    /// reader whose scroll views come and go — one per row of churning data,
    /// a proxy never called — kept every one it ever saw.
    ///
    /// The sweep goes by the weak handler, not by which frame registered:
    /// a scroll view served from a memo does not register, yet is live, and
    /// its entry must stay (see the `Equatable` conformance below).
    package func register(handler: any ScrollToTarget, identity: ViewIdentity, renderCache: RenderCache?) {
        outer?.register(handler: handler, identity: identity, renderCache: renderCache)
        let entry = Entry(handler: handler, identity: identity, renderCacheLink: renderCache?.link)
        guard entries.updateValue(entry, forKey: identity.path) == nil, entries.count >= sweepThreshold
        else { return }
        sweepDead()
    }

    /// Drops the entries whose scroll view has gone, and sets the next
    /// ``sweepThreshold``.
    private func sweepDead() {
        var dead: [String] = []
        for (path, entry) in entries where entry.handler == nil {
            dead.append(path)
        }
        for path in dead {
            entries[path] = nil
        }
        sweepThreshold = max(Self.minimumSweepThreshold, entries.count * 2)
    }

    /// Parks the request on every live registered scroll view — each
    /// resolves independently against its own content; ones without the
    /// key no-op — and invalidates each one's identity through the render
    /// cache it rendered with, so `scrollTo` works from `.task`/async
    /// contexts where no input event would otherwise trigger a frame.
    ///
    /// That is the sink a `@State` write uses: it asks the run loop for a
    /// frame, and that frame's start drops the cached buffers of the scroll
    /// view, of its content and of everything above it. With no live scroll
    /// view it asks for nothing.
    ///
    /// A reader's registry goes on to the scroll view the reader stands in
    /// (``enclosing``), which holds the request as one of its own would: a key
    /// in a scroll view inside the reader is that one's to seek, and the outer
    /// one's search stops there (`_ScrollViewCore.sizeThatFits`), so no row is
    /// scrolled to twice.
    func scrollTo(key: String, anchor: UnitPoint?, id: ScrollTargetID? = nil) {
        for (path, entry) in entries {
            guard let handler = entry.handler else {
                entries[path] = nil
                continue
            }
            handler.pendingScrollTo = ScrollToRequest(key: key, anchor: anchor, id: id)
            entry.renderCacheLink?.invalidateRender(for: entry.identity)
        }
        enclosing?.scrollTo(key: key, anchor: anchor, id: id)
    }
}

/// Equal by IDENTITY: a reader's registry is its `@State`, one object for the
/// reader's life, and the environment value it publishes changes only when the
/// reader is replaced.
///
/// Without this the value was not `Equatable` at all, and an environment value
/// that cannot be compared tells every memo below it that it cannot see what
/// the subtree depends on: `EnvironmentModifier` declines them all, and the
/// kept all-rows width of a two-axis stack is never filed. So everything inside
/// a `ScrollViewReader` was drawn from scratch on every frame, and an editor
/// that follows its caret with `proxy.scrollTo` walked every row of its
/// document on every keystroke — 61% of the frame (measured, `Stress --session
/// editor`).
///
/// Nothing the registry holds is read while drawing. A request reaches its
/// scroll view by invalidating that view's identity (`invalidateRender(for:)`),
/// which works whatever a memo would have served; and a registration outlives
/// the frame that made it, held weakly, so a scroll view served from a memo
/// keeps the entry it made when it was last drawn.
extension ScrollToRegistry: Equatable {
    package static func == (lhs: ScrollToRegistry, rhs: ScrollToRegistry) -> Bool { lhs === rhs }
}

// MARK: - The scroll view's side

extension _ScrollViewCore {
    /// Registers `handler` with an enclosing ``ScrollViewReader``'s registry,
    /// refreshed every render pass so the proxy always reaches the LIVE
    /// handler set; and with a reader in this view's content, through the
    /// registry this view keeps for it (``enclosingRegistry(_:)``).
    func registerWithReaders(handler: ScrollViewHandler, context: RenderContext) {
        guard !context.isMeasuring else { return }
        context.environment.scrollToRegistry?.register(
            handler: handler, identity: context.identity, renderCache: context.renderCache)
        enclosingRegistry(context)?.register(
            handler: handler, identity: context.identity, renderCache: context.renderCache)
    }

    /// The registry a ``ScrollViewReader`` in this view's content reaches this
    /// view through (``EnvironmentValues/enclosingScrollToRegistry``): one per
    /// scroll view, kept in its state, holding this view alone. `nil` with no
    /// state storage.
    func enclosingRegistry(_ context: RenderContext) -> ScrollToRegistry? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.enclosingRegistry),
            default: ScrollToRegistry()
        ).value
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct ScrollToRegistryKey: EnvironmentKey {
        static var defaultValue: ScrollToRegistry? { nil }
    }

    /// The enclosing ``ScrollViewReader``'s registry, which the scroll
    /// views in its content register with each render pass. `nil` outside
    /// any reader.
    package var scrollToRegistry: ScrollToRegistry? {
        get { self[ScrollToRegistryKey.self] }
        set { self[ScrollToRegistryKey.self] = newValue }
    }

    private struct EnclosingScrollToRegistryKey: EnvironmentKey {
        static var defaultValue: ScrollToRegistry? { nil }
    }

    // SCROLL-FIT P7: a nested vertical scroll view forwards its content.
    /// The registry of the nearest scroll view around this point that
    /// scrolls, which holds that scroll view alone: what a
    /// ``ScrollViewReader`` standing here reaches it through. A vertical
    /// scroll view nested in a vertical one's content, which forwards its
    /// content to the outer one and scrolls nothing, publishes
    /// none, so a reader in it reaches the outer one. `nil` in no scroll view.
    package var enclosingScrollToRegistry: ScrollToRegistry? {
        get { self[EnclosingScrollToRegistryKey.self] }
        set { self[EnclosingScrollToRegistryKey.self] = newValue }
    }
}
