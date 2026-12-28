//  🖥️ TUI — A Terminal UI framework for Swift
//  AppState.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - App State

/// An app's render state: whether a frame is owed, the transaction the change
/// behind it was made under, the clocks that ticked, and an exit asked for.
///
/// `AppState` is thread-safe: ``setNeedsRender()`` can be called from any thread
/// (e.g., from an animation timer on a background queue). Internal state is protected
/// by a lock.
///
/// Every app has its own — there is no process-wide instance. The app's
/// `TUIContext` owns it, its run loop polls it and draws the transaction
/// pending in it, and whatever changes what the app draws asks it for a frame:
/// a ``State`` write and an `@Observable` change through the render cache the
/// app draws with, the run loop's own seams through the context, and the few
/// changes made with no view in hand — an `AppStorage` write, a change of
/// language — through the app whose work is under way (`AmbientApp`). A
/// change of language also asks every app running, wherever it was made: the
/// localisation service is the process's. Two apps in one process, as
/// parallel tests have, so never draw each other's change under the other's
/// transaction.
///
/// - Important: This is framework infrastructure. Use ``State`` and `@Observable`
///   models for reactive state in your views: they reach their app's render state
///   themselves.
package final class AppState: Sendable {
    /// Internal state protected by a lock.
    private struct StateData: Sendable {
        var needsRender = false
        var pendingTransaction: Transaction?
        /// Every completion a change since the last frame was made under — not
        /// only the last transaction's: a frame renders under one transaction,
        /// but each completion must still fire exactly once.
        var pendingCompletions: [AnimationCompletion] = []
        var pendingAnimationClocks: Set<AnimationClock> = []
        var needsCacheClear = false
        /// Whether the next written frame rewrites every row
        /// (``setNeedsScreenRepaint()``).
        var needsScreenRepaint = false
        var shouldExit = false
        /// Whether a control ran its action since the run loop last asked
        /// (``noteControlActivated()``).
        var controlActivated = false
        /// The language the scene states at its root (``rootLanguage``).
        var rootLanguage: String?
        /// The locale it states there (``rootLocale``).
        var rootLocale: Locale?
        var observers: [@Sendable () -> Void] = []
        /// Whether an `@Observable` property a body read was written since
        /// the last walk with no transaction in force — so its observation
        /// has fired, and a later write in the same body's reads, under
        /// `withAnimation`, has none left to fire
        /// (``transactionScopeEnded(_:)``).
        var unstampedObservedChange = false
        /// Whether a `@State` or an `@Observable` property a body read was
        /// written since the last walk with no transaction in force.
        var plainChangePending = false
        /// Whether an `@Observable` property a body read was written since the
        /// last walk under a transaction: its observation has fired, so a
        /// plain write after the scope to what the same body read would report
        /// nothing (``transactionScopeEnded(_:)``).
        var scopedObservationSpent = false
        /// Walks the tree now under what is pending, drawing nothing, or says
        /// it cannot (``drawsUpdates(with:)``).
        var updateWalk: (@Sendable () -> Bool)?

        /// Stamps the change being recorded with whatever ``Transaction`` is in
        /// force where it was made — the seam that makes
        /// ``withAnimation(_:_:)`` reach the render that follows it.
        ///
        /// Only an *explicit* transaction is recorded. A plain
        /// `setNeedsRender()` leaves whatever an earlier animated change put
        /// here, because the two mean different things: without this,
        /// `withAnimation { a = 1 }` followed by an unrelated `b = 2` before
        /// the next frame would drop the animation on the floor.
        mutating func recordAmbientTransaction() {
            guard let ambient = Transaction.ambient else { return }
            record(ambient)
        }

        /// Makes `transaction` the one the next frame draws under, its
        /// completions the frame's to place.
        mutating func record(_ transaction: Transaction) {
            pendingTransaction = transaction
            for completion in transaction.completions
            where !pendingCompletions.contains(where: { $0 === completion }) {
                // Claimed: the render that shows this change decides when it
                // fires, rather than the `withTransaction` it was made in.
                completion.claim()
                pendingCompletions.append(completion)
            }
        }
    }

    /// Lock protecting all mutable state.
    private let lock = Lock(initialState: StateData())

    /// Per-app table spelling arbitrary `Hashable` row ids by `==` equality.
    package let identityKeyTable = IdentityKeyTable()

    /// Creates a new app state instance.
    package init() {}
}

// MARK: - Public API

extension AppState {
    /// Marks state as changed and notifies observers.
    ///
    /// This method is thread-safe and can be called from any thread.
    ///
    /// Callers that change visual output (theme, palette, appearance) do
    /// **not** need to manually clear the render cache. `RenderLoop`
    /// automatically detects environment changes via `EnvironmentSnapshot`
    /// comparison and clears the cache when needed.
    package func setNeedsRender() {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.needsRender = true
            state.recordAmbientTransaction()
            return state.observers
        }
        // Call observers outside the lock to avoid potential deadlocks
        for observer in observers {
            observer()
        }
    }

    /// Records that an animation clock ticked, WITHOUT asking for a render.
    ///
    /// The distinction is the whole point. A state change means the view tree
    /// now describes something different, so it has to be walked again. A clock
    /// tick means only that time passed: the tree describes exactly what it did
    /// a moment ago, and the sole difference on screen is the next frame of
    /// whatever cells declared themselves animated. Conflating the two is what
    /// made a blinking cursor cost a full measure-layout-render pass 20 times a
    /// second — see ``AnimatedCellRun``.
    ///
    /// The run loop tries to serve these by replaying the animated cells of the
    /// frame already on screen. If it cannot — because some view still animates
    /// the old way, by reading the phase during its own render — it falls back
    /// to a full render, which is exactly the behaviour this replaces.
    package func setNeedsAnimationTick(_ clock: AnimationClock) {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.pendingAnimationClocks.insert(clock)
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }

    /// Takes the transaction the pending change was made under, clearing it.
    ///
    /// Called once by the run loop at the start of each render pass. The pass
    /// publishes it as ``EnvironmentValues/transaction`` so every view affected
    /// by the change can see how it was meant to arrive.
    ///
    /// A pass runs under one transaction, so changes made under different ones
    /// get a pass each (``transactionScopeWillBegin(_:)``), as SwiftUI gives
    /// them an update each. Where no walk can be made between them they share
    /// this pass, under the *last* transaction.
    package func consumePendingTransaction() -> Transaction? {
        lock.withLock { state in
            defer {
                state.pendingTransaction = nil
                state.unstampedObservedChange = false
                state.plainChangePending = false
                state.scopedObservationSpent = false
            }
            return state.pendingTransaction
        }
    }

    /// Takes the completions every change since the last frame was made
    /// under, clearing them. Called by the run loop with
    /// ``consumePendingTransaction()``: the pass that renders the change
    /// places them (`AnimationCompletionTracker`).
    package func consumePendingCompletions() -> [AnimationCompletion] {
        lock.withLock { state in
            defer { state.pendingCompletions = [] }
            return state.pendingCompletions
        }
    }

    /// Takes the clocks that have ticked since the last call, clearing them.
    package func consumePendingAnimationClocks() -> Set<AnimationClock> {
        lock.withLock { state in
            defer { state.pendingAnimationClocks = [] }
            return state.pendingAnimationClocks
        }
    }

    /// Marks state as changed and requests a full cache clear on next render.
    ///
    /// For a change nothing can scope to the views it affects: a language
    /// change, which may alter every string, and an observed change drawn with
    /// no render cache to scope it to. An `@Observable` property and an
    /// `@AppStorage` or `@SceneStorage` key are observed where they are read,
    /// and invalidate only those views. Unlike ``setNeedsRender()``, this also
    /// sets a flag that tells this app's render loop to clear its entire render
    /// cache at its next frame.
    ///
    /// Thread-safe: can be called from any thread.
    package func setNeedsRenderWithCacheClear() {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.needsRender = true
            state.needsCacheClear = true
            state.recordAmbientTransaction()
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }
}

// MARK: - Internal API

extension AppState {
    /// Whether state has changed since last render.
    package var needsRender: Bool {
        lock.withLock { $0.needsRender }
    }

    /// Registers an observer to be notified of state changes.
    ///
    /// - Parameter callback: The callback to invoke on state change.
    package func observe(_ callback: @escaping @Sendable () -> Void) {
        lock.withLock { state in
            state.observers.append(callback)
        }
    }

    /// Clears all observers.
    package func clearObservers() {
        lock.withLock { state in
            state.observers.removeAll()
        }
    }

    /// Resets the needs render flag.
    package func didRender() {
        lock.withLock { state in
            state.needsRender = false
        }
    }

    /// Consumes and returns the cache-clear flag.
    ///
    /// Called by the render loop at the start of each frame. Returns `true`
    /// if any `@Observable` property changed since the last render, signalling
    /// that the render cache should be fully cleared.
    package func consumeNeedsCacheClear() -> Bool {
        lock.withLock { state in
            let value = state.needsCacheClear
            state.needsCacheClear = false
            return value
        }
    }

    /// Asks the next frame written to rewrite every row of the screen, as
    /// after a resize: the redraw (View ▸ Redraw, F5), for a screen something
    /// else wrote over. The render loop throws its picture of the screen away
    /// first (``consumeNeedsScreenRepaint()``).
    ///
    /// Thread-safe: can be called from any thread.
    package func setNeedsScreenRepaint() {
        lock.withLock { $0.needsScreenRepaint = true }
        setNeedsRender()
    }

    /// Consumes and returns the screen-repaint flag
    /// (``setNeedsScreenRepaint()``): asked by the render loop before a frame
    /// it writes.
    package func consumeNeedsScreenRepaint() -> Bool {
        lock.withLock { state in
            defer { state.needsScreenRepaint = false }
            return state.needsScreenRepaint
        }
    }

    /// Requests that the application's run loop exit gracefully on the next
    /// iteration.
    ///
    /// Backs the SwiftUI-parity `@Environment(\.dismiss)` action at the top
    /// level of the app. Setting this flag makes `AppRunner` fall out of its
    /// run loop, restore the terminal to its prior state, and return from
    /// `App.main()` — exactly the same shutdown path that the built-in quit
    /// key follows. Safe to call from any thread.
    package func requestExit() {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.shouldExit = true
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }

    /// Consumes and returns the exit-requested flag.
    ///
    /// Returns `true` once after ``requestExit()`` has been called. Called by
    /// `AppRunner` once per loop iteration.
    package func consumeShouldExit() -> Bool {
        lock.withLock { state in
            let value = state.shouldExit
            state.shouldExit = false
            return value
        }
    }
}

// MARK: - The App Whose Work Is Under Way

/// What code with no handle on its app reaches through `AmbientApp`: the
/// requests above, of the app whose event, frame or task is running.
extension AppState: AppRenderState {
    /// Notes that a control has just run its action, for the run loop, which
    /// reads this after each event it handles (``consumeControlActivated()``)
    /// and draws what the action did before it reads the next one. A press read
    /// right behind it then finds a `.disabled` the action wrote in force, as
    /// it does in SwiftUI (`ActivationHold`). What notes it is where a control
    /// runs its action, whichever way it was pressed, a key that opens a menu
    /// (`MenuPopupController.noteOpenedByKey()`), and a drag whose next
    /// input needs a frame first (`DragAndDropSession.awaitSelectionGathering()`,
    /// `holdsRelease(of:)`);
    /// typing, moving the focus and scrolling do not.
    package func noteControlActivated() {
        lock.withLock { $0.controlActivated = true }
    }

    /// Consumes and returns whether a control has run its action since the last
    /// call.
    package func consumeControlActivated() -> Bool {
        lock.withLock { state in
            let value = state.controlActivated
            state.controlActivated = false
            return value
        }
    }

    // The owner's A-APPSTATE-1 (2026-10-28): the app's language is the root
    // `\.locale` of its scene.
    /// The language the app's scene states at its root, as the run loop read
    /// it on the last frame (``noteRootLanguage(_:locale:)``), or `nil` for the
    /// process's own. What `LocalizationService` reads the app's words in,
    /// where no view is drawing: the app's language is the root `\.locale` of
    /// its scene.
    package var rootLanguage: String? {
        lock.withLock { $0.rootLanguage }
    }

    /// The locale the app's scene states at its root, noted with
    /// ``rootLanguage``: what the numbers in the app's words are written in,
    /// where no view is drawing.
    package var rootLocale: Locale? {
        lock.withLock { $0.rootLocale }
    }

    /// Notes the language the scene's root `\.locale` names this frame, and
    /// that locale: `nil` where it is the process's own. Written only on a change, which asks for
    /// a frame drawn with an empty render cache, as a change of the process's
    /// language does: what a memo kept was read in the language before.
    package func noteRootLanguage(_ language: String?, locale: Locale?) {
        let changed = lock.withLock { state in
            guard state.rootLanguage != language || state.rootLocale != locale else { return false }
            state.rootLanguage = language
            state.rootLocale = locale
            return true
        }
        if changed { setNeedsRenderWithCacheClear() }
    }

    /// Sets the language the scene's root `\.locale` names before the app's
    /// first frame, for a host that knows it then (a `TestApp`'s `locale`):
    /// what ``noteRootLanguage(_:locale:)`` would note on that frame, without the
    /// frame drawn again with an empty render cache it asks for a change.
    ///
    /// Nothing has been read in another language before the first frame, so
    /// there is nothing to clear, and a clear asked for anyway is not free:
    /// noted on the first frame, the second was drawn with an empty cache and
    /// every memo the first stored was built again; asked for before the first
    /// frame, that frame began with a clear, which a memo above kept results
    /// counts as one, and the page's root was served a frame later.
    package func seedRootLanguage(_ language: String?, locale: Locale?) {
        lock.withLock { state in
            state.rootLanguage = language
            state.rootLocale = locale
        }
    }

    /// Marks state as changed by a write to a `@State` — what its box reports,
    /// through the render cache's link — and notes when it was made with no
    /// transaction in force.
    ///
    /// Called on the main actor, where a `@State`'s write is reported: one
    /// made off it is stored at once, and its report posted there
    /// (`StateBacking.value`).
    /// Behind the app's lock all the same, as every report here is.
    package func setNeedsRenderForStateChange() {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.needsRender = true
            if Transaction.ambient == nil {
                state.plainChangePending = true
            } else {
                state.recordAmbientTransaction()
            }
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }

    /// Marks state as changed by a write to an `@Observable` property a body
    /// read — what its observation reports, through the render cache's link —
    /// and notes what the report spent: the body's observation has fired, and
    /// will not fire again until the body is evaluated again.
    ///
    /// Thread-safe: the observation fires on the writer's thread.
    package func setNeedsRenderForObservedChange() {
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.needsRender = true
            if Transaction.ambient == nil {
                state.plainChangePending = true
                state.unstampedObservedChange = true
            } else {
                state.recordAmbientTransaction()
                state.scopedObservationSpent = true
            }
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }
}

// MARK: - An Update For Each Transaction

// Probes: Tools/SwiftUIProbes/Transactions of observed changes/, txn.out and
// txn2.out. Deviation A7: with no walk, every change waits for the next pass.
/// SwiftUI draws the changes of one turn of the run loop in order, one update
/// for each transaction: `model.a += 1; withAnimation { model.b += 1 }` updates
/// a body reading both at a = 1, b = 0, unanimated, and again at a = 1, b = 1,
/// animated, so `a` jumps and `b` moves, and in the other order the same.
/// A single pass cannot do that: nothing in a body says which
/// change moved which value. So the changes get a pass each. The walk of the
/// first is made as the second is about to happen, while the state still says
/// what it said between them, and draws nothing: only the frame after the last
/// is written.
///
/// That walk has to come before the second change, and has three ways to:
///
/// - **As a scope begins**, when a change waits under another transaction. Not
///   at the scope's first write: a body's observation fires once, so the first
///   write's report has spent it and the second has nothing to report it.
/// - **As a scope ends**, when an `@Observable` change it made spent an
///   observation, for the same reason: a plain write after the scope to what
///   that body read reports nothing. A `@State` always reports, so a scope
///   that wrote only those waits, and costs nothing, until a write comes that
///   its transaction does not cover.
/// - **As a write is about to be made**, which a `@State` always announces
///   and an `@Observable` property announces while the observation of a body
///   that read it has not fired.
///
/// The walk is the driver's (``drawsUpdates(with:)``), and declines where it
/// cannot run: during a frame's own walk, which is where a view's effects and
/// a completion run; on any thread but the main actor's; before the first
/// frame; or after too many since the last frame. Then, and with no driver,
/// every change waits for the next pass, under the last transaction, as they
/// did before there were walks of this kind.
extension AppState {
    /// Makes `walk` what walks the tree under what is pending, drawing nothing,
    /// when changes under different transactions are about to be made. It
    /// returns whether it did.
    package func drawsUpdates(with walk: (@Sendable () -> Bool)?) {
        lock.withLock { $0.updateWalk = walk }
    }

    /// A ``withTransaction(_:_:isolation:)`` scope is about to run: a change waiting
    /// under a transaction that does not draw alike gets its update first.
    package func transactionScopeWillBegin(_ transaction: Transaction) {
        let owed = lock.withLock { state -> Bool in
            guard state.pendingTransaction != nil || state.plainChangePending else { return false }
            return !(state.pendingTransaction ?? Transaction()).updatesAlike(transaction)
        }
        if owed { walkPendingChanges() }
    }

    // Deviation A7.
    /// A ``withTransaction(_:_:isolation:)`` scope run in this app's work has ended:
    /// `transaction` was in force for whatever it changed.
    ///
    /// Where it spent an observation, the change gets its update now
    /// (``transactionScopeWillBegin(_:)`` says why). Where no walk could be
    /// made as it began, a plain observed change is still waiting, and the
    /// scope may have written what the same body read with no report of it:
    /// the frame then draws every change under this transaction, as it draws
    /// every change where no walk can be made, its completions claimed for that
    /// frame. A `withAnimation` that wrote nothing such a body read is then
    /// drawn animated too, and its completion waits.
    package func transactionScopeEnded(_ transaction: Transaction) {
        let owed = lock.withLock { state -> Bool in
            if state.scopedObservationSpent, let pending = state.pendingTransaction,
                pending.updatesAlike(transaction), !pending.updatesAlike(Transaction())
            {
                return true
            }
            if state.unstampedObservedChange, state.pendingTransaction == nil { state.record(transaction) }
            return false
        }
        if owed { walkPendingChanges() }
    }

    /// A write is about to be made: a change waiting under a transaction the
    /// write's does not draw alike gets its update first, while the state still
    /// says what it said before the write.
    ///
    /// Called on the writer's thread, on every `@State` write and on every
    /// report an `@Observable` write makes, so nearly always the answer is the
    /// first: nothing animated is waiting. Costs the lock, and the ambient
    /// transaction only where something is waiting.
    ///
    /// - Parameter observed: Whether the write is an `@Observable` property's,
    ///   whose registrar has already gathered the observers it tells, so a body
    ///   this walk evaluates reads the old value and never hears of the new
    ///   one. The next frame then keeps nothing the walk evaluated.
    package func changeWillBeMade(observed: Bool) {
        let owed = lock.withLock { state -> Bool in
            guard let pending = state.pendingTransaction else { return false }
            return !pending.updatesAlike(Transaction.ambient ?? Transaction())
        }
        if owed { walkPendingChanges(keepingNothing: observed) }
    }

    /// Walks the tree under what is pending, if the driver can, and asks for
    /// the frame that shows it: the walk has drawn nothing.
    ///
    /// With no transaction in force and for no view's dispatch, as a frame's
    /// walk is, whatever scope and whatever handler this was reached from.
    private func walkPendingChanges(keepingNothing: Bool = false) {
        guard let walk = lock.withLock({ $0.updateWalk }) else { return }
        let walked = StateRegistration.$dispatchingIdentity.withValue(nil) {
            Transaction.$ambient.withValue(nil) {
                AmbientApp.$renderState.withValue(self, operation: walk)
            }
        }
        guard walked else { return }
        let observers = lock.withLock { state -> [@Sendable () -> Void] in
            state.needsRender = true
            if keepingNothing { state.needsCacheClear = true }
            return state.observers
        }
        for observer in observers {
            observer()
        }
    }
}
