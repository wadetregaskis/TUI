//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderContext+Presence.swift
//
//  A view's presence on the frame, said in a way a memo can say again.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension RenderContext {
    /// The journal kind of ``recordPresence(token:onDisappear:)``'s entry, for
    /// the render-memo verifier's comparison.
    package static let presenceKind = EffectJournal.Kind("presence")

    /// Says that the view owning `token` is on this frame, and what to do once
    /// a frame no longer has it: the lifecycle's appearance record and its
    /// disappear handler, made so that a memo serving the view makes them again.
    ///
    /// Presence is per frame: the lifecycle fires the handler for every token
    /// no frame recorded. A memo that served a cached buffer skipped the body
    /// that recorded it, so a view that said it with the lifecycle directly
    /// had to declare a side effect, and nothing above it could be kept. Said
    /// through here it is a replayable effect: the memo stores the entry with
    /// the buffer and records the token again on every hit, so the view stays
    /// present for as long as its cells are drawn.
    ///
    /// Only the presence is replayed, never a first appearance: a token a hit
    /// records has appeared already, on the frame whose render was stored,
    /// unless it left in between, which drops the memo's entry with it.
    ///
    /// Nothing on a measure pass, which draws nothing that is on the frame.
    /// The handler is kept as it is given and runs when the lifecycle's own do.
    @MainActor
    package func recordPresence(token: String, onDisappear: @escaping () -> Void) {
        guard !isMeasuring, let lifecycle = environment.lifecycle else { return }
        Self.recordPresence(token: token, onDisappear: onDisappear, in: lifecycle)
        environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = recordingEffectJournal else { return }
        journal.append(
            EffectJournal.Entry(kind: Self.presenceKind, channelToken: environment.keyChannelToken) { replay in
                // The lifecycle of the frame serving it, looked up there, as a
                // journal entry looks up every service it registers into.
                guard let lifecycle = replay.environment.lifecycle else { return }
                Self.recordPresence(token: token, onDisappear: onDisappear, in: lifecycle)
            })
    }

    private static func recordPresence(
        token: String, onDisappear: @escaping () -> Void, in lifecycle: LifecycleManager
    ) {
        _ = lifecycle.recordAppear(token: token) {}
        lifecycle.registerDisappear(token: token, action: onDisappear)
    }
}
