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
    /// The journal kind of ``recordPresence(token:onAppear:onDisappear:)``'s
    /// entry, for the render-memo verifier's comparison.
    package static let presenceKind = EffectJournal.Kind("presence")

    /// Says that the view owning `token` is on this frame, what to do the
    /// first time it is, and what to do once a frame no longer has it: the
    /// lifecycle's appearance record, its appear action and its disappear
    /// handler, made so that a memo serving the view makes them again.
    ///
    /// Presence is per frame: the lifecycle fires the handler for every token
    /// no frame recorded. A memo that served a cached buffer skipped the body
    /// that recorded it, so a view that said it with the lifecycle directly
    /// had to declare a side effect, and nothing above it could be kept. Said
    /// through here it is a replayable effect: the memo stores the entry with
    /// the buffer and records the token again on every hit, so the view stays
    /// present for as long as its cells are drawn.
    ///
    /// The appear action runs only on a token's first appearance, replayed or
    /// not, so a hit doesn't run it again: a token a hit records has appeared
    /// already, on the frame whose render was stored. Unless it left in
    /// between, while a container kept the memo's entry for when it is drawn
    /// again (a windowed flow's items off screen, a lazy stack's walk window):
    /// its disappear handler has run then, and may have deleted the picture
    /// the stored cells name, so the memo draws it again rather than serve
    /// them (``EffectJournal/Entry/canReplay``), and the appear action it runs
    /// is the one its body has now.
    ///
    /// Nothing on a measure pass, which draws nothing that is on the frame.
    /// The actions are kept as they are given and run when the lifecycle's
    /// own do. Name them: a trailing closure is the appear action.
    @MainActor
    package func recordPresence(
        token: String, onAppear: @escaping () -> Void = {}, onDisappear: (() -> Void)? = nil
    ) {
        guard !isMeasuring, let lifecycle = environment.lifecycle else { return }
        Self.recordPresence(token: token, onAppear: onAppear, onDisappear: onDisappear, in: lifecycle)
        environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = recordingEffectJournal else { return }
        journal.append(
            EffectJournal.Entry(
                kind: Self.presenceKind, channel: .lifecycle, channelToken: environment.lifecycleChannelToken,
                canReplay: { $0.lifecycle?.isStillPresent(token: token) ?? true },
                apply: { replay in
                    // The lifecycle of the frame serving it, looked up there, as
                    // a journal entry looks up every service it registers into.
                    guard let lifecycle = replay.environment.lifecycle else { return }
                    Self.recordPresence(token: token, onAppear: onAppear, onDisappear: onDisappear, in: lifecycle)
                }))
    }

    /// Records in the effect journal, for a covered navigation screen's keep,
    /// that the task `token` names is still wanted, on a frame the screen that
    /// started it is not drawn (`RenderContext.keepingCoveredScreen`). Only
    /// that keep ever makes it again: a `.task` stops every other memo storing.
    @MainActor
    func journalTaskPresence(token: String) {
        guard let journal = recordingEffectJournal else { return }
        journal.append(
            EffectJournal.Entry(
                kind: Self.presenceKind, channel: .lifecycle, channelToken: environment.lifecycleChannelToken,
                canReplay: { $0.lifecycle?.isStillPresent(token: token) ?? true },
                apply: { replay in
                    guard let lifecycle = replay.environment.lifecycle else { return }
                    Self.recordPresence(
                        token: token, onAppear: {}, onDisappear: { [lifecycle] in lifecycle.cancelTask(token: token) },
                        in: lifecycle)
                }))
    }

    private static func recordPresence(
        token: String, onAppear: @escaping () -> Void, onDisappear: (() -> Void)?, in lifecycle: LifecycleManager
    ) {
        _ = lifecycle.recordAppear(token: token, action: onAppear)
        if let onDisappear { lifecycle.registerDisappear(token: token, action: onDisappear) }
    }
}
