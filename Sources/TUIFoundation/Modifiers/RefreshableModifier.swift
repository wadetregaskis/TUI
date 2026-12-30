//  🖥️ TUI — A Terminal UI framework for Swift
//  RefreshableModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore
import TUIStyling
import TUIView

// MARK: - RefreshAction

/// An action that initiates a refresh, read from the environment. Matches
/// SwiftUI's type of the same name.
///
/// ```swift
/// @Environment(\.refresh) private var refresh
///
/// var body: some View {
///     Button("Reload") {
///         Task { await refresh?() }
///     }
///     .disabled(refresh == nil)
/// }
/// ```
///
/// The value is `nil` unless an ancestor applied
/// ``View/refreshable(action:)``, which is what makes
/// `refresh == nil` a usable "there is nothing to refresh here" test.
///
/// Two values are equal when they come from the same `.refreshable`; either
/// one runs the action that modifier was given most recently.
public struct RefreshAction: Equatable, Sendable {
    /// Whether a run is in flight, and the identity of the `.refreshable` this
    /// handle belongs to.
    ///
    /// **Separate from the closure on purpose.** A view value is rebuilt every
    /// frame, so a flag stored beside the closure is a *new* flag every frame:
    /// the run Ctrl-R started set the flag on the frame that started it, and
    /// every frame after asked a freshly-zeroed one. The indicator therefore
    /// never drew — and, less visibly, a second Ctrl-R a frame later coalesced
    /// against nothing and started a second run. The state is persisted by
    /// ``RefreshableModifier`` in `StateStorage` and handed to each frame's
    /// action, so every frame shares one answer.
    final class RunState: Sendable {
        private struct State {
            var running = false

            /// Whose cached buffers show this state, so a run starting or ending
            /// can drop them: the render cache of the frame that last rendered the
            /// `.refreshable`, and its identity.
            ///
            /// A value memo above the modifier may serve a buffer instead of
            /// rendering it, and the key it compares does not change when a run
            /// starts. Without this the memo kept serving the idle picture, so the
            /// spinner never drew, and a buffer stored mid-run kept the spinner
            /// after the run ended. The cache's link, held strongly as a
            /// `StateBox`'s sink is: it holds nothing that holds this, and a weak
            /// reference to the cache would put every retain and release of it
            /// through the runtime's slow path (see `RenderCache.Link`).
            var invalidationSink: RenderCache.Link?
            var identity: ViewIdentity?

            /// The `.refreshable`'s action as of the last render that drew it.
            /// Kept here, in the box its modifier keeps across frames, rather than
            /// in each ``RefreshAction``: a handle made by an earlier render — one
            /// a memoised row captured in its handler, or that a re-checked row
            /// was drawn with — runs the CURRENT closure, with what it captures
            /// now, which is what makes two handles of one run state equal for real.
            var action: (@Sendable () async -> Void)?
        }

        private let state = Mutex(State())

        init() {}

        /// Records where a change of this state has to be seen. Called by each
        /// render of the `.refreshable` that owns it.
        func bind(to sink: RenderCache.Link?, identity: ViewIdentity) {
            state.withLock { state in
                state.invalidationSink = sink
                state.identity = identity
            }
        }

        /// Claims the right to run, or reports that someone else already has.
        func beginIfIdle() -> Bool {
            let claimed = state.withLock { state in
                if state.running { return false }
                state.running = true
                return true
            }
            guard claimed else { return false }
            invalidateBound()
            return true
        }

        /// Ends the run and drops its picture in one step, so nobody can see it
        /// over with the spinner still cached. The lock is safe to hold: the sink
        /// only queues the identity, and takes nothing that comes back here.
        func finish() {
            state.withLock { state in
                state.running = false
                // Never `nil`, which would clear the whole cache.
                if let sink = state.invalidationSink, let identity = state.identity {
                    sink.invalidateRender(for: identity)
                }
            }
        }

        /// Drops the bound identity's cached buffers, and its ancestors', and
        /// asks for a frame. Thread-safe: the sink only queues the identity.
        private func invalidateBound() {
            let (sink, identity) = state.withLock { ($0.invalidationSink, $0.identity) }
            // Never `nil`, which would clear the whole cache.
            guard let sink, let identity else { return }
            sink.invalidateRender(for: identity)
        }

        var isRunning: Bool {
            state.withLock { $0.running }
        }

        func setAction(_ action: @escaping @Sendable () async -> Void) {
            state.withLock { $0.action = action }
        }

        var currentAction: (@Sendable () async -> Void)? {
            state.withLock { $0.action }
        }
    }

    private let state: RunState

    init(_ action: @escaping @Sendable () async -> Void, state: RunState) {
        state.setAction(action)
        self.state = state
    }

    // Not public. Could be public if an app drawing its own refresh indicator needs to know a refresh is in
    // flight.
    /// Whether this refresh is currently running.
    ///
    /// What the in-flight indicator draws from, and what makes a second request
    /// a no-op rather than a second run.
    package var isRunning: Bool { state.isRunning }

    /// Runs the refresh action and waits for it to finish.
    ///
    /// A call made while one is already in flight returns immediately without
    /// running the action again — SwiftUI likewise will not start a refresh
    /// over a running one, and it must not matter whether the request came from
    /// the key binding or from a button reaching this through the environment.
    public func callAsFunction() async {
        // Starting and finishing each drop what the cache kept of the
        // `.refreshable` and ask its app for a frame, through the cache's link
        // the run state is bound to — the app that drew the indicator.
        guard state.beginIfIdle() else { return }
        await state.currentAction?()
        state.finish()
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Two handles to the same `.refreshable` are equal. The run state carries
    /// that identity — it is the part that persists across frames — and the
    /// action, refreshed by every render, so either handle runs the closure
    /// the latest render gave.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.state === rhs.state
    }
}

// MARK: - Environment key

extension EnvironmentValues {
    private struct RefreshKey: EnvironmentKey {
        /// No enclosing `.refreshable`, so there is nothing to refresh.
        static let defaultValue: RefreshAction? = nil
    }

    /// The refresh action from the nearest enclosing
    /// ``View/refreshable(action:)``, or `nil` if there is none.
    public var refresh: RefreshAction? {
        get { self[RefreshKey.self] }
        set { self[RefreshKey.self] = newValue }
    }
}

// MARK: - refreshable

extension View {
    /// Marks this view as refreshable. Matches SwiftUI's `refreshable(action:)`.
    ///
    /// ```swift
    /// List(articles) { Text($0.title) }
    ///     .refreshable { articles = await reload() }
    /// ```
    ///
    /// ## The gesture a terminal doesn't have
    ///
    /// SwiftUI triggers this by pulling the content down past its top edge.
    /// There is no such gesture here — a terminal reports discrete wheel
    /// clicks, not a continuous rubber-banded drag, so "how far past the top"
    /// is not a quantity that exists. The trigger is therefore
    /// <kbd>Ctrl</kbd>-<kbd>R</kbd>, the reload key every terminal can deliver
    /// (Control being the only modifier a terminal reports for a letter — see
    /// ``KeyboardShortcut``).
    ///
    /// While the action runs, a spinner is drawn over the top row of the
    /// content, which is as close to SwiftUI's pull-to-refresh spinner as a
    /// grid gets: it *overlays* rather than insets, so nothing reflows and no
    /// row changes height while a refresh is in flight. A second
    /// <kbd>Ctrl</kbd>-<kbd>R</kbd> during one is ignored rather than queued —
    /// SwiftUI likewise will not start a second refresh over a running one.
    ///
    /// The action is also published to the subtree as ``EnvironmentValues/refresh``,
    /// so a "Reload" button anywhere inside can run the same refresh, and a
    /// view can tell whether it is inside something refreshable at all.
    ///
    /// The action **inherits the isolation of the context it is written in**, as
    /// SwiftUI's does. Written inside a view body, which is `@MainActor`, it runs
    /// on the main actor, so writing `@State` in it needs no `await`.
    ///
    /// - Parameter action: The async action to run. It is awaited, and the
    ///   spinner shows until it returns.
    /// - Returns: A view that refreshes on <kbd>Ctrl</kbd>-<kbd>R</kbd>.
    nonisolated public func refreshable(@_inheritActorContext action: @escaping @Sendable () async -> Void) -> some View {
        RefreshableModifier(content: self, action: action)
    }
}

/// Where ``RefreshableModifier`` keeps its persistent state. A namespace of
/// its own because a generic type cannot hold static stored properties.
private enum RefreshableStateIndex {
    // Negative: infrastructure slots share the wrapped content's identity,
    // and 0... belongs to a composite content view's own @State. See
    // `StateStorage.StateKey`'s reserved-range table.
    static let runState = -20
}

/// Publishes a ``RefreshAction`` to its subtree, binds it to
/// <kbd>Ctrl</kbd>-<kbd>R</kbd>, and shows a spinner while it runs.
nonisolated package struct RefreshableModifier<Content: View>: View {
    let content: Content
    let action: @Sendable () async -> Void

    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor package var body: some View { content }

    /// This frame's handle to the refresh: the closure just built, bound to the
    /// run state that has been there all along.
    ///
    /// Measuring gets a throwaway state rather than touching storage — a
    /// measure pass must allocate none, and nothing it publishes can start a
    /// run. What a measured child can still see is that
    /// ``EnvironmentValues/refresh`` is non-nil, which is the only thing about
    /// it that affects layout.
    @MainActor func resolvedAction(_ context: RenderContext) -> RefreshAction {
        guard !context.isMeasuring, let storage = context.stateStorage else {
            return RefreshAction(action, state: RefreshAction.RunState())
        }
        // Marked active or the end-of-pass prune collects it, and the next
        // frame allocates a fresh state — which is the bug this method exists
        // to fix, wearing a different hat.
        storage.markActive(context.identity)
        let key = StateStorage.StateKey(
            identity: context.identity, propertyIndex: RefreshableStateIndex.runState)
        let box: StateBox<RefreshAction.RunState> = storage.storage(
            for: key, default: RefreshAction.RunState())
        box.value.bind(to: context.renderCache?.link, identity: context.identity)
        return RefreshAction(action, state: box.value)
    }
}

@MainActor extension RefreshableModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let action = resolvedAction(context)
        let childContext = context.withDerivedEnvironment(
            context.environment.setting(\.refresh, to: action))

        // A measure pass must not register anything: a render-to-measure
        // ancestor would bind a SECOND Ctrl-R handler within the frame, and
        // one keypress would start two refreshes.
        guard !context.isMeasuring else {
            return TUIView.renderToBuffer(content, context: childContext)
        }

        // Declared to any value-memoizing ancestor: the dispatcher clears its
        // handlers every frame, so a cached subtree would stop re-registering
        // and Ctrl-R would go dead while still on screen. Declared as
        // REPLAYABLE, as `onKeyEvent` is: the buffer memo stores the entry
        // recorded below and binds Ctrl-R again on every hit. The spinner is
        // the part a hit could get wrong, and the run state invalidates this
        // identity when a run starts or ends (`RunState.bind`).
        context.environment.volatileReadTracker?.recordReplayableEffect()
        let sectionID = context.environment.activeFocusSectionID
        RefreshRegistrar.register(action: action, sectionID: sectionID, context: context)
        if let journal = context.recordingEffectJournal {
            // Built only while a memo records. The action is captured with the
            // run state it shares with every other frame's.
            journal.append(
                EffectJournal.Entry(
                    kind: RefreshRegistrar.kind, channelToken: context.environment.keyChannelToken
                ) { [action] replay in
                    RefreshRegistrar.register(action: action, sectionID: sectionID, context: replay)
                })
        }

        let buffer = TUIView.renderToBuffer(content, context: childContext)
        // The spinner carries no label. `.overlay` is laid out IN its base's
        // frame and cut to it, so a labelled one would not widen the content —
        // it would be clipped BY it, and a caption sheared off mid-word is a
        // worse answer than no caption. (It would have widened the content
        // until 2026-09-20, when an overlay still sized to the larger of the
        // two; either way the label has no room it can call its own.)
        //
        // Three cells is the least that can carry the badge below — one glyph
        // between two blanks — and anything narrower would draw a blank cell
        // where the indicator should be. A multi-cell style over content
        // barely wider than that is clipped like any other overlay content,
        // and still visibly animates.
        guard action.isRunning, buffer.width >= 3 else { return buffer }
        let indicator = context.environment.refreshIndicator
        // Composed, not hand-composited: `.overlay` already lays a view over
        // another without disturbing what is underneath it — placement,
        // alignment guides and opacity resolution included.
        //
        // The base is the buffer already rendered above, NOT `content` again.
        // An overlay renders its base, so overlaying `content` walked the whole
        // subtree a SECOND time at the same identities within one pass, and
        // every render-pass side effect below a running refresh ran twice:
        // `.onChange` claims its slot by position (`nextOnChangeIndex`, reset
        // per pass, not per render) so the second walk claimed a fresh slot and
        // fired for a value that never changed, and an `.onKeyEvent` handler
        // that returns `false` was dispatched twice per keystroke.
        //
        // A blank cell either side, so the indicator reads as a badge sitting
        // ON the content rather than as a glyph that has crashed into the word
        // beside it — its blanks cover (`blanksCover`), and a lone spinner
        // butted up against text is hard to tell from part of the text.
        return TUIView.renderToBuffer(
            OverlayModifier(
                base: BufferView(buffer: buffer),
                overlay: Spinner(style: indicator.style, color: indicator.color).padding(.horizontal, 1),
                alignment: .top, blanksCover: true),
            context: childContext)
    }
}

// MARK: - Registration

/// The one registration `.refreshable` makes, shared by the live render and by
/// a value memo replaying it — see `EffectJournal`.
enum RefreshRegistrar {
    /// The journal kind of a `.refreshable`'s Ctrl-R binding.
    static let kind = EffectJournal.Kind("refreshable")

    /// Binds Ctrl-R to `action` in `context`'s key dispatcher, in `sectionID`.
    ///
    /// It looks the dispatcher up in `context` rather than taking one, so a
    /// replay binds into the channels of the frame that serves it.
    ///
    /// The focused control has the chord first: a reorderable list or table
    /// picks its row up on ⌃R and a `.draggable` view starts a carry, keys of
    /// the control the person is on, where the refresh belongs to the page
    /// around it. This handler is asked before the focus system, so it offers
    /// the key to the focused control itself and refreshes only when that lets
    /// it go.
    ///
    /// An app's own keyboard shortcut on the chord comes before both: under
    /// the default `.commandKey(.control)` ⌃R is the app's ⌘R. The handler
    /// lets the key go then, and the shortcut fires.
    @MainActor
    static func register(action: RefreshAction, sectionID: String?, context: RenderContext) {
        let focusManager = context.environment.focusManager
        let shortcuts = context.environment.keyboardShortcutRegistry
        context.environment.keyEventDispatcher?.addHandler(sectionID: sectionID, hearsCommandChords: true) { event in
            guard event.ctrl, case .character(let character) = event.key,
                character.lowercased() == "r"
            else { return false }
            // Q1215-TABKEY (owner, 2026-12-15): app shortcuts win.
            if let shortcuts, let focusManager, shortcuts.hasAppShortcut(for: event, whereFocusIs: focusManager) {
                return false
            }
            if focusManager?.offerToFocusedControl(event) == true { return true }
            // The key is consumed either way. Whether it STARTS anything is
            // the action's business — it coalesces a request made while one is
            // in flight, so this route and a button reaching the same refresh
            // through the environment behave identically.
            Task { @MainActor in await action() }
            return true
        }
    }
}

@MainActor extension RefreshableModifier: Layoutable {
    /// The spinner overlays the content rather than displacing it, so the size
    /// is the content's whether a refresh is running or not — which is also
    /// what keeps the layout from twitching when one starts.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(
            content, proposal: proposal,
            context: context.withDerivedEnvironment(
                context.environment.setting(\.refresh, to: resolvedAction(context))))
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension RefreshableModifier: ContentRewrapping {
    package var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View {
        RefreshableModifier<V>(content: view, action: action)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension RefreshableModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension RefreshableModifier: GridRowProviding where Content: GridRowProviding {}
