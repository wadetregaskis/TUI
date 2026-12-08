//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusPathModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Stage

/// When a handler on the focus path is asked, relative to the focused control.
///
/// SwiftUI asks two kinds of handler along the path from the focused view to
/// the root, at two different moments — measured on macOS 15.
package enum FocusPathStage: Sendable {
    /// `onKeyPress`: before the focused control has the key, outermost first.
    case keyPress

    /// `onMoveCommand`, `onExitCommand` and `onDeleteCommand`: once the
    /// focused control has let the key go, innermost first, and before the
    /// app's keyboard shortcuts — an exit command takes Escape from the cancel
    /// button.
    case command
}

// MARK: - Focus Path Modifier

/// The modifier behind SwiftUI's handlers that hear a key only while the focus
/// is on their view or inside it — `onKeyPress` and its siblings.
///
/// It registers a handler scoped to its own identity; the dispatcher asks it
/// only while the focused control renders at that identity or below it. The
/// focus-blind TUI handler is ``KeyEventModifier``; the two share the
/// dispatcher and its per-frame lifecycle (see `InputHandler`).
nonisolated package struct FocusPathModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// When the handler is asked.
    let stage: FocusPathStage

    /// Which keys the handler is declared for — an `onKeyPress` on keys —
    /// answered without running the app's action; `nil` for a handler only
    /// running it would answer for, and for one on a set of characters. See
    /// `KeyEventDispatcher.declaresFocusPathBinding(forAnyOf:focusedIdentity:)`.
    var declares: ((KeyEvent) -> Bool)?

    // A-KEYHELP-1: a labelled `onKeyPress`.
    /// The keys and label F1's list of the keys in force shows for the
    /// handler: a labelled `onKeyPress`'s, or `nil` for a
    /// handler the list does not show.
    var listed: KeyPressListing?

    /// Makes the handler for a render, from that render's context — for the
    /// handlers whose keys depend on the environment, such as a command chord
    /// resolved through ``EnvironmentValues/commandKey``. The handler does its
    /// own matching of keys, characters and phases, and answers whether it
    /// took the key.
    let bind: (RenderContext) -> (KeyEvent) -> Bool

    /// The memberwise initializer, spelled out because the synthesized one is
    /// internal and TUITabs makes these, for a tab view's menu openers.
    package init(
        content: Content,
        stage: FocusPathStage,
        declares: ((KeyEvent) -> Bool)? = nil,
        listed: KeyPressListing? = nil,
        bind: @escaping (RenderContext) -> (KeyEvent) -> Bool
    ) {
        self.content = content
        self.stage = stage
        self.declares = declares
        self.listed = listed
        self.bind = bind
    }

    @MainActor package var body: Never {
        fatalError("FocusPathModifier renders via Renderable")
    }
}

// MARK: - Renderable

@MainActor extension FocusPathModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A render-pass side effect, under the same two rules as
        // `KeyEventModifier`'s: never while measuring (a render-to-measure
        // ancestor would register twice), and always declared to a
        // value-memoizing ancestor as replayable.
        //
        // A disabled view takes no key presses: SwiftUI never focuses one, and
        // TUI's controls do not register for focus inside `.disabled(true)`,
        // so the focus can never be inside it. Not registering at all says the
        // same thing without leaving it to the focus ring.
        guard !context.isMeasuring, context.environment.isEnabled else {
            return TUIView.renderToBuffer(content, context: context)
        }
        context.environment.volatileReadTracker?.recordReplayableEffect()

        let sectionID = context.environment.activeFocusSectionID
        // The modifier's own identity: the content renders at it, and every
        // control inside renders at it or below it.
        let scope = context.identity
        let handler = bind(context)
        // What F1's list shows for a labelled handler, read in this context's
        // language now: the list is taken between frames, with no context.
        let named = listed?.named(in: context)
        FocusPathRegistrar.register(
            scope: scope, stage: stage, declares: declares, handler: handler, sectionID: sectionID,
            named: named, context: context)
        if let journal = context.recordingEffectJournal {
            // The scope and section are captured, not looked up: the replay
            // context is the memo root's, whose identity is not this view's.
            journal.append(
                EffectJournal.Entry(
                    kind: FocusPathRegistrar.kind, channelToken: context.environment.keyChannelToken
                ) { [stage, declares, handler] replay in
                    FocusPathRegistrar.register(
                        scope: scope, stage: stage, declares: declares, handler: handler, sectionID: sectionID,
                        named: named, context: replay)
                })
        }

        return TUIView.renderToBuffer(content, context: context)
    }
}

// MARK: - Registration

/// The one registration a focus-path handler makes, shared by the live render
/// and by a value memo replaying it — see `EffectJournal`.
enum FocusPathRegistrar {
    /// The journal kind of a focus-path registration.
    static let kind = EffectJournal.Kind("focusPathKey")

    /// Adds `handler` for the subtree at `scope` to `context`'s key dispatcher,
    /// and `named`, a labelled handler's keys, to its shortcut registry for
    /// F1's list.
    ///
    /// Both registries are looked up in `context`, so a replay registers into
    /// the frame that serves it, as ``KeyboardShortcutModifier`` registers.
    @MainActor
    static func register(
        scope: ViewIdentity, stage: FocusPathStage, declares: ((KeyEvent) -> Bool)?,
        handler: @escaping (KeyEvent) -> Bool, sectionID: String?, named: KeyPressListing.Named? = nil,
        context: RenderContext
    ) {
        context.environment.keyEventDispatcher?.addFocusPathHandler(
            scope: scope, stage: stage, sectionID: sectionID, declares: declares, handler)
        if let named, let registry = context.environment.keyboardShortcutRegistry {
            registry.noteKeyPress(named.keys, title: named.title, section: named.section)
        }
    }
}

// MARK: - Layoutable

@MainActor extension FocusPathModifier: Layoutable {
    /// Behaviour-only decorator — it renders `content` unchanged, so it
    /// measures as its content does.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member: each
/// member's copy hears a key while the focus is on that member.
@MainActor extension FocusPathModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension FocusPathModifier: DrawsContentUnchanged {}

// MARK: - In a Form

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A key press handler or a command written on a form row — `Picker(…)
/// .onKeyPress(.space) { … }` — goes around the row the form lays out, which
/// keeps its place, as SwiftUI's form keeps it (measured). Every control in
/// the row renders below it, so it is on their focus path still.
@MainActor extension FocusPathModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        FocusPathModifier<V>(content: row, stage: stage, declares: declares, listed: listed, bind: bind)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension FocusPathModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension FocusPathModifier: GridRowProviding where Content: GridRowProviding {}
