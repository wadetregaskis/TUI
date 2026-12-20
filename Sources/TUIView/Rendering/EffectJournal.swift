//  🖥️ TUI — A Terminal UI framework for Swift
//  EffectJournal.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Effect Journal

// `@usableFromInline` since module split step A3.
/// The per-frame registrations a memoized subtree made while it rendered, kept
/// so that serving its cached buffer can make them again.
///
/// Several services a view registers into are emptied before every walk and
/// refilled by the tree as it renders: the key dispatcher, the shortcut
/// registry, the status bar, the focus ring. A value memo that serves a cached
/// buffer skips the body that registers, so until now a subtree that registered
/// anything declined the cache (`VolatileReadTracker.sideEffects`). A
/// registration that can go through here instead is *replayable*: while a memo
/// renders on a miss it records one ``Entry`` per registration, stores them
/// with the buffer, and runs them again at the same place in the walk on every
/// hit. The registries and their per-walk clears stay exactly as they are.
///
/// Owned by `RenderCache`, one per cache, and main-actor only in practice:
/// every append and every replay happens during a render walk.
///
/// ## Recording
///
/// A registrar makes its live call exactly as it would without a memo. Only
/// while ``isRecording`` does it also append an entry, whose closure calls the
/// same registration with the values it captured. The closure is built inside
/// that check, never on the live path, so a registration outside any memo
/// allocates nothing extra. It must not capture a service: it looks the
/// dispatcher, registry or bar up from the context it is run against, because
/// a hit's context is a later frame's.
///
/// Memos nest, so recording has a depth. Each memo notes where its slice of
/// ``entries`` starts, and the journal empties when the outermost one finishes.
///
/// ## Channel tokens
///
/// A subtree can swap its key channels partway down: `.dimmed()` and the page
/// beneath a modal render their content with throwaway ones, and so does the
/// windowed stack's focus-reach probe. What such content registers goes to the
/// throwaways and is discarded with them. Replayed from the memo's own position
/// it would land in the LIVE services instead. So every entry carries the
/// ``Entry/channelToken`` of the channels it registered into, and a memo keeps
/// only the entries whose token matches its own context's.
///
/// The token is an `ObjectIdentifier`, which is only unique among live objects.
/// That is enough here: a memo compares entries appended during its own render
/// against its own context's channels, which that context keeps alive for the
/// whole render, so no entry appended then can carry a reused address equal to
/// it.
///
/// `@usableFromInline`: the type of the `@usableFromInline`
/// `RenderContext.recordingEffectJournal`.
@usableFromInline
package final class EffectJournal {

    /// What kind of registration an entry makes.
    ///
    /// Only compared, never dispatched on: an entry's closure is opaque, so the
    /// render-memo verifier compares the kinds and the count a fresh render
    /// records against the ones a hit would replay.
    package struct Kind: Equatable, Sendable, CustomStringConvertible {
        /// A short name for reports, such as `onKeyEvent`.
        package let name: String

        /// Creates a kind named `name`.
        package init(_ name: String) {
            self.name = name
        }

        package var description: String { name }
    }

    /// Which service channel an entry registered into, so a memo filters and
    /// retags it against the matching token in the environment.
    package enum Channel: Equatable, Sendable {
        /// Key, shortcut, status-bar, and related per-frame channels tracked by
        /// ``EnvironmentValues/keyChannelToken``.
        case key
        /// View appearance and disappearance presence tracked by
        /// ``EnvironmentValues/lifecycleChannelToken``.
        case lifecycle
    }

    /// One recorded registration.
    package struct Entry {
        /// What the registration is.
        package let kind: Kind

        /// Which channel family ``channelToken`` identifies.
        package let channel: Channel

        /// The channel instance the registration went into, as read from
        /// ``EnvironmentValues/keyChannelToken`` or
        /// ``EnvironmentValues/lifecycleChannelToken`` where it registered.
        package let channelToken: ObjectIdentifier?

        /// Makes the registration again, into the services of the context it
        /// is given.
        package let apply: @MainActor (RenderContext) -> Void

        /// What the registration declares, for a memo recording around it to
        /// read rather than declare again itself: the animation records a
        /// memo's entry holds (`AnimationStore.DeclaredRecords`), and `nil` for
        /// every other kind.
        package let payload: AnyObject?

        /// Whether a memo serving the subtree under an environment may make
        /// the registration again there, or must draw the subtree instead;
        /// `nil` for a registration that can always be made again.
        ///
        /// A view's presence is one that can't (`recordPresence`): once
        /// the view has left the frame its disappear action has run, deleting
        /// its picture from the terminal, say, so the stored cells name what is
        /// gone, and only drawing it puts it back. A memo whose entry is kept
        /// while its view is not drawn (a windowed flow's items off screen, a
        /// lazy stack's walk window) would otherwise serve them on its return.
        ///
        /// A focus registration a focus intent waits for is the other
        /// (`FocusRegistration.declareRegistration`): made again, it takes the
        /// focus while the stored cells draw the control without it.
        package let canReplay: ((EnvironmentValues) -> Bool)?

        /// Creates an entry.
        package init(
            kind: Kind, channel: Channel = .key, channelToken: ObjectIdentifier?, payload: AnyObject? = nil,
            canReplay: ((EnvironmentValues) -> Bool)? = nil,
            apply: @escaping @MainActor (RenderContext) -> Void
        ) {
            self.kind = kind
            self.channel = channel
            self.channelToken = channelToken
            self.payload = payload
            self.canReplay = canReplay
            self.apply = apply
        }

        /// Whether this entry registered into `environment`'s own channel.
        package func matches(_ environment: EnvironmentValues) -> Bool {
            switch channel {
            case .key: channelToken == environment.keyChannelToken
            case .lifecycle: channelToken == environment.lifecycleChannelToken
            }
        }

        /// The same registration, tagged as made into `environment`'s matching
        /// channel.
        package func retagged(for environment: EnvironmentValues) -> Self {
            let token: ObjectIdentifier? =
                switch channel {
                case .key: environment.keyChannelToken
                case .lifecycle: environment.lifecycleChannelToken
                }
            return Self(
                kind: kind, channel: channel, channelToken: token, payload: payload, canReplay: canReplay, apply: apply)
        }

        /// The same registration, tagged as made into `token`'s channels.
        package func retagged(_ token: ObjectIdentifier?) -> Self {
            Self(kind: kind, channel: channel, channelToken: token, payload: payload, canReplay: canReplay, apply: apply)
        }
    }

    /// Everything recorded since the outermost recording memo began.
    package private(set) var entries: [Entry] = []

    /// How many memos are recording, outermost to innermost.
    package private(set) var recordingDepth = 0

    /// Whether a registrar should append what it registers.
    package var isRecording: Bool { recordingDepth > 0 }

    /// How many entries are recorded, so a memo can tell whether its render
    /// appended anything without slicing.
    package var count: Int { entries.count }

    /// Creates an empty journal that is not recording.
    package init() {}

    /// Begins a memo's recording and returns where its slice starts.
    package func beginRecording() -> Int {
        recordingDepth += 1
        return entries.count
    }

    /// Ends the innermost recording, emptying the journal when it was the
    /// outermost.
    package func endRecording() {
        recordingDepth -= 1
        if recordingDepth == 0 { entries.removeAll(keepingCapacity: true) }
    }

    /// Appends a registration. A caller checks ``isRecording`` first, so the
    /// closure is never built when nothing records.
    package func append(_ entry: Entry) {
        entries.append(entry)
    }

    /// The entries appended since `start`, a value ``beginRecording()``
    /// returned.
    package func entries(since start: Int) -> ArraySlice<Entry> {
        entries[start...]
    }

    /// Drops the entries appended since ``count`` was `count`, for a walk put
    /// back to where it stood then (`RenderWalkCheckpoint`): what the subtree
    /// registered in a drawing the frame throws away is registered again by
    /// the drawing that replaces it, and kept, a memo would make both on every
    /// hit.
    package func truncate(to count: Int) {
        guard entries.count > count else { return }
        entries.removeSubrange(count...)
    }
}

extension RenderContext {
    // `@usableFromInline` since module split step A3.
    /// The render cache's effect journal while a value memo is recording, and
    /// `nil` otherwise — so a registrar builds its replay closure only when
    /// something will keep it.
    ///
    /// `@usableFromInline`: `@inlinable` registrations in TUI read it.
    @usableFromInline
    package var recordingEffectJournal: EffectJournal? {
        guard let journal = renderCache?.effectJournal, journal.isRecording else { return nil }
        return journal
    }

    /// How many value memos are recording at this point in the walk, and zero
    /// outside every memo.
    ///
    /// A claimable carrier planted in the environment stamps itself with this,
    /// so the registrar that claims it can tell whether the carrier sits inside
    /// the memo now recording (the same depth) or above it (a smaller one) —
    /// see `KeyboardShortcutModifier`. A registration under a carrier the memo's
    /// key cannot see is not one a hit may make again.
    package var effectRecordingDepth: Int {
        renderCache?.effectJournal.recordingDepth ?? 0
    }
}
