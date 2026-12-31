//  🖥️ TUI — A Terminal UI framework for Swift
//  LifecycleModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Lifecycle Tokens

/// Where a lifecycle modifier keeps what it keeps, and the token it keys it by.
private enum LifecyclePlace {
    /// The place ONE lifecycle modifier instance occupies, one step below the
    /// identity it renders its content at.
    ///
    /// NOT `context.identity`, which is shared: these modifiers are `Renderable`
    /// and render content under the unchanged context, so two of a kind chained on
    /// one view sit at a single identity. Sharing a token there meant only the
    /// first `.onAppear` fired, the second `.onDisappear` registration simply
    /// replaced the first in the callback table, and two `.task(id:)`s traded one
    /// generation box and restarted each other every frame.
    ///
    /// The step is the modifier's own generic type, which distinguishes them
    /// because chaining strictly nests it: `OnAppearModifier<OnAppearModifier<Text>>`
    /// wraps `OnAppearModifier<Text>`. Deliberately not a positionally claimed
    /// counter, the way the `onChange` family disambiguates: a counter is stable
    /// only while every pass claims in the same order, and a token that churns
    /// re-fires an action or restarts a task rather than merely mis-slotting a
    /// value. A key built from what the code says is the same under any walk.
    static func identity<Owner>(
        _ owner: Owner.Type, _ context: RenderContext
    ) -> ViewIdentity {
        context.identity.child(type: owner)
    }

    /// The place a lifecycle modifier keys its token: its own
    /// (``LifecyclePlace/identity(_:_:)``), or the anchor a copy standing around one
    /// member of content the modifier was written on whole carries — the place
    /// the modifier written once keys it (``OnceAcrossMembers``). An anchor
    /// already set is kept, so a copy taken apart again is still the one modifier.
    static func anchor<Owner>(
        _ anchor: ViewIdentity?, _ owner: Owner.Type, _ context: RenderContext
    ) -> ViewIdentity {
        anchor ?? identity(owner, context)
    }

    /// Derives the stable lifecycle token for one `.onAppear` / `.onDisappear` /
    /// `.task` from its **structural identity**, not a per-construction `UUID`.
    ///
    /// This matters because a modifier value is rebuilt every time its parent's
    /// `body` is evaluated — i.e. on every frame. A `UUID()` baked in at
    /// construction would therefore change every frame, so `LifecycleManager` would
    /// see a brand-new token each time: `.task` would restart every frame (and, when
    /// the task mutates `@State`, spin the render loop forever), `.onAppear` would
    /// re-fire every frame, and `.onDisappear` would fire spuriously for views that
    /// never left (their old token "disappears" the instant a new one appears). The
    /// identity path is stable across frames for a fixed structural position, so the
    /// token is too — the view appears, fires, and disappears exactly once.
    ///
    /// This mirrors how `Spinner`, `ProgressView`, and `_ImageCore` already key
    /// their lifecycle/animation tasks (`"spinner-\(context.identity.path)"` etc.).
    ///
    /// - Parameters:
    ///   - prefix: The kind of lifecycle event, so different kinds on one view
    ///     never collide.
    ///   - identity: This instance's own place — see ``LifecyclePlace/identity(_:_:)``.
    static func token(_ prefix: String, _ identity: ViewIdentity) -> String {
        "\(prefix)-\(identity.path)"
    }
}

// MARK: - OnAppear Modifier

/// A modifier that executes an action when a view first appears.
nonisolated struct OnAppearModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The action to execute on first appearance.
    let action: () -> Void

    /// Where the token is keyed when this is one of the copies standing
    /// around the members of content the modifier was written on whole
    /// (``OnceAcrossMembers``); `nil` for the modifier as written.
    var anchor: ViewIdentity?

    @MainActor var body: Never {
        fatalError("OnAppearModifier renders via Renderable")
    }
}

@MainActor extension OnAppearModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Lifecycle bookkeeping is a render-pass side effect: a measure pass must
        // not record appearance, or it would mark the view "appeared" before the
        // real render and suppress the action. See the measure-side-effect rule.
        if !context.isMeasuring {
            // The appearance record is per-frame presence: a cached buffer
            // skipping it would make the token vanish from the frame's visible
            // set, so endRenderPass would fire the disappear machinery for a
            // row still on screen. Said as presence, a memo serving the row
            // says it again (`recordPresence`), so the row can be kept.
            let token = LifecyclePlace.token("appear", LifecyclePlace.anchor(anchor, Self.self, context))
            context.recordPresence(token: token, onAppear: action)
        }
        return TUIView.renderToBuffer(content, context: context)
    }
}

// MARK: - OnDisappear Modifier

/// A modifier that executes an action when a view disappears.
nonisolated struct OnDisappearModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The action to execute when the view disappears.
    let action: () -> Void

    /// Where the token is keyed for a copy around one member
    /// (``OnceAcrossMembers``); `nil` for the modifier as written.
    var anchor: ViewIdentity?

    @MainActor var body: Never {
        fatalError("OnDisappearModifier renders via Renderable")
    }
}

@MainActor extension OnDisappearModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if !context.isMeasuring {
            // See OnAppearModifier: presence must be recorded every frame, a
            // memo's included, or the row "disappears" (firing the action)
            // while still visible. The view is marked visible this render, so
            // it only "disappears" once it is actually removed from the tree.
            let token = LifecyclePlace.token("disappear", LifecyclePlace.anchor(anchor, Self.self, context))
            context.recordPresence(token: token, onDisappear: action)
        }
        return TUIView.renderToBuffer(content, context: context)
    }
}

// MARK: - Task Modifier

/// A modifier that starts an async task when a view appears.
///
/// The task is cancelled when the view disappears.
nonisolated struct TaskModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The async task to execute.
    ///
    /// `@isolated(any)`: the value carries the isolation the closure was
    /// written with, which `View/task(priority:_:)` arranges to be the view
    /// body's (`@MainActor`) unless the app asked for something else. Starting
    /// it therefore needs no isolation of its own — see `TUIContext.startTask`.
    let task: @isolated(any) @Sendable () async -> Void

    /// Task priority.
    let priority: TaskPriority

    /// A `.task(id:)` identifier, or `nil` for a plain `.task`.
    ///
    /// Type-erased through ``AnyEquatableBox`` so the comparison is the `==`
    /// SwiftUI documents — "the modifier tests whether a new value for the
    /// `id` parameter equals the previous value". It used to be the id's
    /// `String(describing:)` folded into the lifecycle token, which is a
    /// different relation in both directions: two UNEQUAL instances of an
    /// `Equatable` class describe identically, so swapping them never
    /// restarted the task (Apple's own worked example is exactly that), and
    /// two EQUAL structs whose description includes a field `==` ignores
    /// describe differently, so an in-flight task was cancelled and restarted
    /// for a change SwiftUI treats as a non-event.
    ///
    /// A changed id means the old token is no longer recorded this frame, so
    /// it "disappears" (cancelling the previous task) while the new token
    /// appears fresh and starts the new one — the same appear/disappear
    /// machinery that drives `.onAppear` / `.onDisappear`.
    let id: AnyEquatableBox?

    /// The task's name, or `nil` for none.
    var name: String?

    /// Where the token and the id's generation are keyed for a copy around
    /// one member (``OnceAcrossMembers``); `nil` for the modifier as written.
    var anchor: ViewIdentity?

    @MainActor var body: Never {
        fatalError("TaskModifier renders via Renderable")
    }
}

@MainActor extension TaskModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var keptAnchor: ViewIdentity?
        if !context.isMeasuring {
            // See OnAppearModifier: a cached row skipping this bookkeeping
            // "disappears" its token, CANCELLING the task while the row is
            // still on screen (and restarting it on the next cache miss).
            context.environment.volatileReadTracker?.recordCoverableSideEffect()
            let lifecycle = context.environment.lifecycle!
            let identity = LifecyclePlace.anchor(anchor, Self.self, context)
            var token = LifecyclePlace.token("task", identity)
            if let id {
                token += "-gen\(generation(for: id, identity: identity, context: context))"
                // A copy round a member has its anchor above the member, out
                // of reach of what the member drops.
                if anchor == nil { keptAnchor = identity }
            }

            // Start the task only on the first appearance for this identity.
            let isFirstAppear = !lifecycle.hasAppeared(token: token)
            _ = lifecycle.recordAppear(token: token) {}
            if isFirstAppear {
                lifecycle.startTask(
                    token: token, priority: priority, name: name, identity: context.identity, operation: task)
            }

            // Cancel the task when the view leaves the tree.
            lifecycle.registerDisappear(token: token) { [weak lifecycle] in
                lifecycle?.cancelTask(token: token)
            }
            context.journalTaskPresence(token: token)
        }
        guard let keptAnchor, let storage = context.stateStorage else {
            return TUIView.renderToBuffer(content, context: context)
        }
        // The id's generation is kept a step below the identity the content
        // is drawn at, and an `if` that is that content, emptying, drops
        // everything there as the view's it held: the task then started
        // again on the frame after, its id unchanged.
        return storage.keepingEffectAnchor(keptAnchor) { TUIView.renderToBuffer(content, context: context) }
    }

    /// A counter that advances every time `id` stops being `==` to the value
    /// this instance last saw.
    ///
    /// The lifecycle machinery keys on a token and a token is a string, so the
    /// id's identity *as a value* has to become one somehow. A counter does it
    /// without ever rendering the value: the id itself is persisted beside it
    /// and compared with `==`, which is the whole point.
    ///
    /// A reserved NEGATIVE slot, because the box sits at an identity a
    /// composite view could also occupy — index 0 belongs to such a view's
    /// first `@State`. See ``StateStorage/StateKey``.
    private func generation(
        for id: AnyEquatableBox, identity: ViewIdentity, context: RenderContext
    ) -> Int {
        guard let stateStorage = context.stateStorage else { return 0 }
        let box: StateBox<TaskIDGeneration> = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: identity, propertyIndex: TaskStateIndex.idGeneration),
            default: TaskIDGeneration(id: id, generation: 0))
        if box.value.id != id {
            box.value = TaskIDGeneration(id: id, generation: box.value.generation + 1)
        }
        // The box must survive the per-frame StateStorage GC, or the generation
        // resets to 0 every render and a task restarts forever.
        stateStorage.markActive(identity)
        return box.value.generation
    }
}

// MARK: - Layoutable

// These modifiers impose no geometry of their own — they render `content` under
// the unchanged context, and their lifecycle bookkeeping is already gated on
// `!context.isMeasuring` (the measure-side-effect rule). So forwarding the
// measurement to `content` is exactly render-consistent, and it keeps the
// wrapped subtree out of `measureChild`'s render-to-measure fallback, which
// would otherwise render the content to measure it (on top of the real render).

@MainActor extension OnAppearModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension OnDisappearModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension TaskModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// The `.task(id:)` value an identity last saw, and how many times it has
/// changed since.
private struct TaskIDGeneration {
    let id: AnyEquatableBox
    let generation: Int
}

/// StateStorage property indices for ``TaskModifier``. A free enum because the
/// modifier is generic (which can't hold static stored properties).
private enum TaskStateIndex {
    /// Range -60, claimed in ``StateStorage/StateKey``'s table.
    static let idGeneration = -60
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it, and hands the
/// members of multi-view content on to their container, each in a copy whose
/// token is the one the modifier written once keys (``OnceAcrossMembers``).
@MainActor extension OnAppearModifier: SingleContentWrapper {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it, and hands the
/// members of multi-view content on to their container, each in a copy whose
/// token is the one the modifier written once keys (``OnceAcrossMembers``).
@MainActor extension OnDisappearModifier: SingleContentWrapper {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it, and hands the
/// members of multi-view content on to their container, each in a copy whose
/// token is the one the modifier written once keys (``OnceAcrossMembers``).
@MainActor extension TaskModifier: SingleContentWrapper {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Multi-Member Content

// `HStack { Group { a; b }.onAppear { … } }` lays `a` beside `b` and runs the
// action once, as SwiftUI does (measured): the members reach the stack one by
// one, each in a copy keyed to one token. See ``OnceAcrossMembers``.

@MainActor extension OnAppearModifier: OnceAcrossMembers {
    func rewrapping<V: View>(_ view: V) -> any View {
        OnAppearModifier<V>(content: view, action: action, anchor: anchor)
    }

    func anchoringEffect(at context: RenderContext) -> Self {
        var anchored = self
        anchored.anchor = LifecyclePlace.anchor(anchor, Self.self, context)
        return anchored
    }

    var effectAnchor: ViewIdentity? { anchor }
}

@MainActor extension OnDisappearModifier: OnceAcrossMembers {
    func rewrapping<V: View>(_ view: V) -> any View {
        OnDisappearModifier<V>(content: view, action: action, anchor: anchor)
    }

    func anchoringEffect(at context: RenderContext) -> Self {
        var anchored = self
        anchored.anchor = LifecyclePlace.anchor(anchor, Self.self, context)
        return anchored
    }

    var effectAnchor: ViewIdentity? { anchor }
}

@MainActor extension TaskModifier: OnceAcrossMembers {
    func rewrapping<V: View>(_ view: V) -> any View {
        TaskModifier<V>(content: view, task: task, priority: priority, id: id, name: name, anchor: anchor)
    }

    func anchoringEffect(at context: RenderContext) -> Self {
        var anchored = self
        anchored.anchor = LifecyclePlace.anchor(anchor, Self.self, context)
        return anchored
    }

    var effectAnchor: ViewIdentity? { anchor }
}

/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnAppearModifier: ChildViewProvider where Content: ChildViewProvider {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnDisappearModifier: ChildViewProvider where Content: ChildViewProvider {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension TaskModifier: ChildViewProvider where Content: ChildViewProvider {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnAppearModifier: GridRowProviding where Content: GridRowProviding {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnDisappearModifier: GridRowProviding where Content: GridRowProviding {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension TaskModifier: GridRowProviding where Content: GridRowProviding {}

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// An appearance, a disappearance or a task written on a form row is the row's
/// the form lays out, which keeps its place, as SwiftUI's form keeps it
/// (measured).
@MainActor extension OnAppearModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        OnAppearModifier<V>(content: row, action: action, anchor: anchor)
    }
}

@MainActor extension OnDisappearModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        OnDisappearModifier<V>(content: row, action: action, anchor: anchor)
    }
}

@MainActor extension TaskModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        TaskModifier<V>(content: row, task: task, priority: priority, id: id, name: name, anchor: anchor)
    }
}

// MARK: - Removal Transitions

/// Each draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension OnAppearModifier: DrawsContentUnchanged {}
@MainActor extension OnDisappearModifier: DrawsContentUnchanged {}
@MainActor extension TaskModifier: DrawsContentUnchanged {}
