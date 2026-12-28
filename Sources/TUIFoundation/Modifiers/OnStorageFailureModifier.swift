//  🖥️ TUI — A Terminal UI framework for Swift
//  OnStorageFailureModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIStrings
import TUIView

extension View {
    // The environment route beside `StorageDiagnostics.onFailure`, which is one
    // slot for the whole process (the owner's ruling API-STATICS c, 2026-12-27).
    /// Runs an action when saving or reading a stored value fails while this
    /// view is on screen.
    ///
    /// `@AppStorage` has no way to say that a value didn't reach the disk: the
    /// folder is read-only, say, or the disk is full. Say so yourself, once,
    /// near your app's root:
    ///
    /// ```swift
    /// ContentView()
    ///     .onStorageFailure { failure in
    ///         message = "Your settings weren't saved: \(failure)"
    ///     }
    /// ```
    ///
    /// The action hears of every store's failures, not only those of the values
    /// this view uses. Any number of views can listen, and each is told. One
    /// that failed before the view appeared isn't repeated; read
    /// ``StorageDiagnostics/lastFailure`` for that.
    ///
    /// Expect the same failure more than once. A slider bound to a stored value
    /// saves at every step, so each step can fail. If the action itself stores
    /// a value, it can fail and call the action again.
    ///
    /// A TUI addition: SwiftUI's `@AppStorage` has no failure to report.
    ///
    /// - Parameter action: Called on the main actor, shortly after the failure.
    nonisolated public func onStorageFailure(
        perform action: @escaping @MainActor (_ failure: StorageFailure) -> Void
    ) -> some View {
        OnStorageFailureModifier(content: self, action: action)
    }
}

/// The view behind ``View/onStorageFailure(perform:)``: listens from its
/// content's appearing to its disappearing, and calls the action of its latest
/// render.
nonisolated private struct OnStorageFailureModifier<Content: View>: View {
    let content: Content
    let action: @MainActor (StorageFailure) -> Void

    /// Where the listener is kept when this is one of the copies standing
    /// around the members of content the modifier was written on whole
    /// (``OnceAcrossMembers``); `nil` for the modifier as written.
    var anchor: ViewIdentity?

    @MainActor var body: Never {
        fatalError("OnStorageFailureModifier renders via Renderable")
    }
}

@MainActor extension OnStorageFailureModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A measure listens for nothing: the view may not be drawn.
        guard !context.isMeasuring else { return TUIView.renderToBuffer(content, context: context) }
        // A kept drawing would go on with an old action, so none is kept (as `.onChange`'s).
        context.environment.volatileReadTracker?.recordCoverableSideEffect()

        let storage = context.requiredStateStorage
        let identity = anchoringEffect(at: context).anchor!
        let key = StateStorage.StateKey(identity: identity, propertyIndex: OnStorageFailureStateIndex.listener)
        let box: StateBox<StorageFailureListener> = storage.storage(for: key, default: StorageFailureListener())
        storage.markActive(identity)
        let listener = box.value
        listener.action = action
        context.recordPresence(
            token: "storage-failure-\(identity.path)",
            onAppear: { listener.start() },
            onDisappear: { listener.stop() })

        // A copy round a member has its anchor above the member, out of reach of what the member drops (`.task(id:)`).
        guard anchor == nil else { return TUIView.renderToBuffer(content, context: context) }
        return storage.keepingEffectAnchor(identity) { TUIView.renderToBuffer(content, context: context) }
    }
}

/// StateStorage property indices for ``OnStorageFailureModifier``. A free enum
/// because the modifier is generic (which can't hold static stored properties).
private enum OnStorageFailureStateIndex {
    /// The listener, at a place of the modifier's own, one type step below its
    /// content's, which no composite view's `@State` shares: slot 0 is free.
    static let listener = 0
}

@MainActor extension OnStorageFailureModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension OnStorageFailureModifier: SingleContentWrapper {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// `HStack { Group { a; b }.onStorageFailure { … } }` lays `a` beside `b`, and
/// runs the action once a failure, as `.onAppear` does on a group.
@MainActor extension OnStorageFailureModifier: OnceAcrossMembers {
    func rewrapping<V: View>(_ view: V) -> any View {
        OnStorageFailureModifier<V>(content: view, action: action, anchor: anchor)
    }

    func anchoringEffect(at context: RenderContext) -> Self {
        var anchored = self
        anchored.anchor = anchor ?? context.identity.child(type: Self.self)
        return anchored
    }

    var effectAnchor: ViewIdentity? { anchor }
}

/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnStorageFailureModifier: ChildViewProvider where Content: ChildViewProvider {}
/// Body deliberately empty: ``OnceAcrossMembers`` has the whole implementation.
@MainActor extension OnStorageFailureModifier: GridRowProviding where Content: GridRowProviding {}

/// One view's place among those told of storage failures.
@MainActor
private final class StorageFailureListener {
    var action: (@MainActor (StorageFailure) -> Void)?
    private var token: Int?

    /// A listener that has yet to start.
    nonisolated init() {}

    func start() {
        guard token == nil else { return }
        token = StorageDiagnostics.listen { [weak self] failure in
            // Raised on any thread, a save's on the save queue's.
            Task { @MainActor in self?.tell(failure) }
        }
    }

    func stop() {
        guard let token else { return }
        StorageDiagnostics.stopListening(token)
        self.token = nil
    }

    /// Calls the action, unless the view left after the failure was raised.
    private func tell(_ failure: StorageFailure) {
        guard token != nil else { return }
        action?(failure)
    }
}
