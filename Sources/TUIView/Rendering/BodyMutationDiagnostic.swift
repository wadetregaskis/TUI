//  🖥️ TUI — A Terminal UI framework for Swift
//  BodyMutationDiagnostic.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - Body-mutation diagnostic

// The one-`Image` bug: commit 75a732fa. Upstream's Linux main-thread fix:
// phranck 8d63dadf.
/// Reports `@State` written *while the view tree is being walked*.
///
/// Writing state during a walk is not illegal and is not swallowed — the write
/// happens, the invalidation is honoured, and the frame stays consistent. It is
/// simply almost always a mistake, and an expensive one: the write asks for
/// another frame, so a view that does it unconditionally asks for another frame
/// **every** frame, and the demand-driven run loop obliges. That is a screen
/// that never idles, and — because the next frame is usually identical — one
/// that burns CPU while writing nothing at all.
///
/// That exact bug cost 2% CPU on a screen showing one `Image`, and
/// finding it took a purpose-built probe plus a guess about where to look. This
/// turns the same question into a report that names the subtree.
///
/// ## Enabling it
///
/// Off by default, and free when off — the only cost is one optional check per
/// invalidation. Set `TUI_DIAGNOSE_BODY_MUTATION=1`:
///
/// ```
/// TUI_DIAGNOSE_BODY_MUTATION=1 swift run Example 2>mutations.log
/// ```
///
/// Reports go to **stderr**, matching `TUI_DEBUG_RENDER` — stdout is the
/// terminal UI, so anything written there corrupts the frame. Redirect to
/// capture; a TUI run without a redirect will scribble on its own screen, which
/// is the honest trade for having no other channel. `TUI_DIAGNOSTICS_FILE`
/// names a file to append them to instead, which is the channel every
/// framework diagnostic shares.
///
/// ``reports`` collects the same records in memory, which is how tests read
/// them and how an app could surface them itself.
///
/// It also says which frames' *effects* wrote state, which are not body
/// mutations — effects run after the walk — but cost the frame a walk more
/// (`FrameSettling`): one line a frame, with a running count
/// (``noteSettled(rewalks:stillWriting:)``).
///
/// ## Why the traversing *thread*, not "the main thread"
///
/// A write only counts if it happens on the thread doing the walking, while it
/// is walking. Two rejected alternatives, both wrong in ways worth recording:
///
/// - `Thread.isMainThread` is not reliable under the Swift concurrency runtime
///   on Linux (upstream hit this and had to fix it).
/// - A `@TaskLocal` window looks tidier and is subtly wrong: a `.task` closure
///   started *during* the walk inherits the scope, so a perfectly legitimate
///   state write from that task — running much later — would be reported as a
///   body mutation.
///
/// Comparing thread identity has neither problem. A write from any other thread
/// does not match, and once the window closes nothing matches at all.
package final class BodyMutationDiagnostic: Sendable {
    /// One reported mutation.
    package struct Report: Sendable, Equatable {
        /// The subtree whose state was written, or `nil` for a whole-tree
        /// invalidation (an `@Observable` change).
        package let identity: String
        /// How many frames into the run this was seen — enough to tell "once at
        /// startup" from "every single frame", which is the distinction that
        /// matters.
        package let frame: Int
    }

    /// Whether the environment asked for this. Read once: the answer cannot
    /// change within a run, and this is consulted on the invalidation path.
    package static let isEnabled: Bool =
        ProcessInfo.processInfo.environment["TUI_DIAGNOSE_BODY_MUTATION"] == "1"

    private struct State {
        /// The thread currently walking the tree, or `nil` outside a walk.
        var traversingThread: ObjectIdentifier?
        /// Identities already reported *this frame*, so a view that mutates does not
        /// produce one line per invalidation.
        var reportedThisFrame: Set<String> = []
        var frameNumber = 0
        var collected: [Report] = []
        /// Frames settled, and of those, the ones whose effects wrote state —
        /// see ``noteSettled(rewalks:stillWriting:)``.
        var settledFrames = 0
        var framesEffectsWrote = 0
    }

    private let state = Mutex(State())

    /// Every mutation reported so far, oldest first.
    package var reports: [Report] {
        state.withLock { $0.collected }
    }

    /// A token for the calling thread — the whole of what this diagnostic needs
    /// to know about threads, which is only ever whether two moments are the
    /// same one.
    ///
    /// Foundation's `Thread` is absent where the platform has no threads to
    /// tell apart: WebAssembly's wasip1 is single-threaded, so the walk and the
    /// write that interrupts it are necessarily on the same thread and a
    /// constant answers every comparison correctly. Reading `Thread.current`
    /// there would not be conservative, it would not compile.
    private static var callingThread: ObjectIdentifier {
        #if canImport(WASILibc)
            ObjectIdentifier(BodyMutationDiagnostic.self)
        #else
            ObjectIdentifier(Thread.current)
        #endif
    }

    package init() {}

    /// Opens the window: writes from this thread now count as body mutations.
    ///
    /// Re-entrant walks are the normal case — a frame may walk the tree more
    /// than once — so this is idempotent rather than balanced. ``endTraversal()``
    /// closes it whoever opened it.
    package func beginTraversal() {
        let thread = Self.callingThread
        state.withLock { $0.traversingThread = thread }
    }

    /// Closes the window. Nothing is reported until the next ``beginTraversal()``.
    package func endTraversal() {
        state.withLock { $0.traversingThread = nil }
    }

    /// Starts a new frame, so a per-frame mutation is reported once per frame
    /// rather than once ever — the repetition is the signal.
    package func beginFrame() {
        state.withLock { state in
            state.frameNumber += 1
            state.reportedThisFrame.removeAll(keepingCapacity: true)
        }
    }

    /// Records how a frame settled (`FrameSettling`): after `rewalks` walks
    /// more for what its effects wrote, its last walk's effects still writing
    /// where `stillWriting`. A frame whose effects wrote state is reported,
    /// with how many of the frames so far did: how often a frame pays a walk
    /// more. A write by an effect is not a body mutation — effects run after
    /// the walk, outside it — so this is the count of the writes that are.
    package func noteSettled(rewalks: Int, stillWriting: Bool) {
        let counts: (frame: Int, wrote: Int, of: Int)? = state.withLock { state in
            state.settledFrames += 1
            guard rewalks > 0 else { return nil }
            state.framesEffectsWrote += 1
            return (state.frameNumber, state.framesEffectsWrote, state.settledFrames)
        }
        guard let counts else { return }
        let times = rewalks == 1 ? "once" : "\(rewalks) times"
        let writing = stillWriting ? ", still writing" : ""
        DiagnosticChannel.emit(
            "[TUI] effects wrote state, frame \(counts.frame): walked again \(times)\(writing) "
                + "(\(counts.wrote) of \(counts.of) frames so far)\n")
    }

    /// Records an invalidation if it came from the traversing thread mid-walk.
    ///
    /// - Parameter identity: The subtree being invalidated, or `nil` for a
    ///   whole-tree clear.
    func note(_ identity: ViewIdentity?) {
        // A root identity renders as the empty string, and a report nobody can
        // locate is not a report.
        let key = identity.map { $0.path.isEmpty ? "<root>" : $0.path } ?? "<whole tree>"
        let thread = Self.callingThread
        let report: Report? = state.withLock { state in
            guard state.traversingThread == thread else { return nil }
            guard state.reportedThisFrame.insert(key).inserted else { return nil }
            let report = Report(identity: key, frame: state.frameNumber)
            state.collected.append(report)
            return report
        }
        guard let report else { return }
        DiagnosticChannel.emit(
            (
                """
                [TUI] state written during a tree walk, frame \(report.frame): \
                \(report.identity)
                  A write during the walk asks for another frame. If this repeats \
                every frame the run loop can never idle.

                """))
    }
}
