//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationService.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUIFoundation

// MARK: - Notification Service

/// Central service for posting and managing notifications.
///
/// `NotificationService` lives in the environment and accepts fire-and-forget
/// notification posts from anywhere in the view hierarchy. Every scene
/// draws the active entries over its content, as a stack of toasts: there is
/// no host for the app to add.
///
/// ## Usage
///
/// Post notifications from anywhere using the shared instance:
///
/// ```swift
/// NotificationService.current.post("Saved!")
/// NotificationService.current.post("Connection lost", style: .error, duration: 5.0)
/// let saving = NotificationService.current.post("Saving…", duration: nil)
/// NotificationService.current.dismiss(saving)
/// ```
///
/// Each ``NotificationPlacement`` is a channel stacking its own toasts, so an
/// app can show several at once: a post names one, or goes to
/// ``defaultPlacement``.
///
/// A ``NotificationStyle`` says what a notification is about — news, a
/// success, a warning, an error — in the palette's colour for it and with a
/// glyph, so the meaning never rests on colour alone.
///
/// ## Lifecycle
///
/// Each notification goes through three phases:
/// 1. **Fade-in** (0.2s) — opacity ramps from 0 to 1
/// 2. **Visible** — stays at full opacity for `duration` seconds, or until
///    it is dismissed (``dismiss(_:)``) where `duration` is `nil`
/// 3. **Fade-out** (0.3s) — opacity ramps from 1 to 0, then entry is removed
///
/// The service automatically removes expired entries and triggers re-renders
/// for animation frames.
public final class NotificationService: Sendable {
    /// The shared instance used by the running application.
    ///
    /// Prefer the environment where you can: the render loop installs this
    /// instance at ``EnvironmentValues/notificationService`` every frame, so a
    /// view body reaches it with `@Environment(\.notificationService)` and a
    /// test can substitute its own without touching global state.
    ///
    /// The static remains because a closure is not a body. Button actions,
    /// `onSelect` handlers and the rest run at EVENT time, when there is no
    /// render context to read an environment from — an `@Environment` property
    /// is nil there. A view that has a body can capture the service into its
    /// closure at render time; one that does not, and any code reached from
    /// outside the view tree at all, has only this.
    ///
    /// For tests, construct a fresh instance rather than reaching for
    /// `current`, which every test in the process shares. A `TestApp` draws a
    /// queue of its own, not this one (see ``EnvironmentValues/notificationService``):
    /// a test sees the toasts its app posts through the environment, and a
    /// post through `current` goes to the process's queue, which no
    /// `TestApp` draws.
    ///
    /// ```swift
    /// NotificationService.current.post("Done!")
    /// ```
    public static var current: NotificationService {
        get { currentStore.withLock { $0 } }
        set { currentStore.withLock { $0 = newValue } }
    }

    /// ``current``'s storage, read once a frame by the render loop.
    private static let currentStore = Mutex(NotificationService())

    private struct State {
        /// The active notification entries, ordered by posting time.
        var entries: [NotificationEntry] = []

        /// Where a post that names no placement goes (``defaultPlacement``).
        var defaultPlacement = NotificationPlacement.topTrailing

        /// The placements with toasts, in the order their stacks came
        /// (``stackOrder()``).
        var stackOrder: [NotificationPlacement] = []

        /// How wide a toast is (``width``).
        var width = 40

        /// The messages posted to the desktop too, and how, that no frame has
        /// sent yet (``takeDesktopRequests()``): at most
        /// ``desktopQueueLimit``, the oldest dropped, for a service nothing
        /// draws.
        var desktopRequests: [(message: String, delivery: NotificationDesktopDelivery)] = []

        /// The links of the render caches of the apps that draw this service's
        /// notifications, which a post asks for a frame: one per app, noted as
        /// its scene draws them (``noteDisplayed(by:)``).
        ///
        /// A post can come from anywhere — an event handler, a task, a callback on
        /// a queue of its own — so it cannot ask "the app" for a frame: the host
        /// that draws the service is how the service knows which apps that is. A
        /// link, not the app's render state: it holds nothing that holds the cache
        /// or the app, and once its cache has gone it asks no one, and the next
        /// host to note itself drops it.
        var displays: [RenderCache.Link] = []
    }

    /// The state, in an object every service made from this one shares: the
    /// window- and presentation-owned services a view's environment hands out
    /// (``owned(byWindow:)``) are this service's, posting to its toasts.
    private final class Storage: Sendable {
        let state = Mutex(State())
    }

    /// Where this service's notifications are kept: its own, or the service's
    /// it was made from.
    private let storage: Storage

    /// Whose a post through this service is: the window, and the presentation
    /// in it, that the environment handing it out belongs to — or `nil` for
    /// ``current`` itself, whose posts belong to no window.
    package let owner: NotificationOwner?

    /// The clock a notification's age is measured on.
    ///
    /// ``MonotonicClock``, the clock the run loop stamps every frame with, so a toast's
    /// fade is on the same timeline as every other animation. It was the wall clock,
    /// `Date()`, which can be set backwards (or forwards) while a toast is up, and which
    /// no test could step.
    let nowNanos: @Sendable () -> UInt64

    /// Where a post that names no placement draws its toast:
    /// ``NotificationPlacement/topTrailing`` unless the app sets another.
    ///
    /// ```swift
    /// NotificationService.current.defaultPlacement = .bottomTrailing
    /// ```
    ///
    /// Read at the post, so a change moves the toasts posted after it, and
    /// leaves those already up where they are.
    public var defaultPlacement: NotificationPlacement {
        get { storage.state.withLock { $0.defaultPlacement } }
        set { storage.state.withLock { $0.defaultPlacement = newValue } }
    }

    /// How wide a toast is, in cells, border included: 40 unless the app sets
    /// another, and never less than 8. A terminal too narrow for it narrows
    /// the toasts to fit, a cell in from either side.
    public var width: Int {
        get { storage.state.withLock { $0.width } }
        set { storage.state.withLock { $0.width = max(8, newValue) } }
    }

    /// Creates an empty notification service.
    public convenience init() {
        self.init(nowNanos: { MonotonicClock.nowNanoseconds })
    }

    /// Creates an empty notification service that reads `nowNanos` for the time — a
    /// test's own clock, or a `TestApp`'s: the clock its frames are stamped with.
    ///
    /// A post is stamped with this clock, and the scene fades the toast by the
    /// frame's stamp, so the two must be one clock. In a running app they are:
    /// both read ``MonotonicClock``. A `TestApp`'s frames read its test clock,
    /// so its queue is made on that clock (`HeadlessApp.useOwnNotificationQueue()`).
    /// Stamping a post with the last frame's instant instead would be wrong
    /// in a running app: after a second with nothing drawn, a post would be
    /// a second old at its first frame, its fade-in skipped.
    package init(nowNanos: @escaping @Sendable () -> UInt64) {
        self.nowNanos = nowNanos
        self.storage = Storage()
        self.owner = nil
    }

    /// This service, posting for `owner`: the same notifications, its posts
    /// stamped with whose they are.
    private init(sharing service: NotificationService, owner: NotificationOwner) {
        self.nowNanos = service.nowNanos
        self.storage = service.storage
        self.owner = owner
    }

    /// This service as the window numbered `window` hands it to its views
    /// (`ScenePresenter`): a post through it belongs to that window, so it goes
    /// under what is presented over the window by default
    /// (``NotificationLayer/belowPresentations``), and is drawn only while the
    /// window is in front — or, once it has closed, by whichever window is
    /// (`handOnToasts(ofClosedWindows:)`).
    package func owned(byWindow window: Int) -> NotificationService {
        owned(by: NotificationOwner(window: window, presentation: nil))
    }

    // CHROME-4: a toast posted as its window closed was never shown and kept
    // the animation task waking.
    /// Hands the toasts of the windows `serials`, which have closed, to no
    /// window: the window in front draws them, under anything presented over
    /// it, and their clocks run (`ScenePresenter.close(_:)`).
    ///
    /// A toast waits, its clock stopped, while its window is behind another,
    /// and is drawn when that window comes back to the front. A closed window
    /// never does — serials are never reused — so "Saved" posted as a window
    /// closed was never shown, never expired, was kept for the life of the
    /// process, and kept the toasts' animation task waking four times a second
    /// with nothing to draw. Handing it on, rather than dropping it,
    /// keeps the message.
    package func handOnToasts(ofClosedWindows serials: [Int]) {
        reown(where: { $0.owner?.window.map(serials.contains) == true }, to: { _ in nil })
    }

    /// Hands the notifications `matches` picks to the owner `owner` gives for
    /// each one's, and asks the apps that draw them for a frame.
    func reown(
        where matches: (NotificationEntry) -> Bool, to owner: (NotificationOwner?) -> NotificationOwner?
    ) {
        let displays = storage.state.withLock { state -> [RenderCache.Link]? in
            var changed = false
            for index in state.entries.indices where matches(state.entries[index]) {
                state.entries[index] = state.entries[index].reowned(to: owner(state.entries[index].owner))
                changed = true
            }
            return changed ? state.displays : nil
        }
        for link in displays ?? [] { link.requestFrame() }
    }

    /// This service as the sheet, alert or dialog whose focus section is
    /// `section` hands it to its content: a post through it belongs to that
    /// presentation — on top while it is, under anything presented over it.
    package func owned(byPresentation section: String) -> NotificationService {
        owned(by: NotificationOwner(window: owner?.window, presentation: section))
    }

    /// This service as `owner` hands it out, or itself for no owner: what the
    /// environment's ``EnvironmentValues/notificationService`` returns, from
    /// the service and the environment's ``EnvironmentValues/notificationOwner``.
    package func owned(by owner: NotificationOwner?) -> NotificationService {
        guard let owner, owner != self.owner else { return self }
        return NotificationService(sharing: self, owner: owner)
    }
}

// MARK: - Public API

extension NotificationService {
    /// Posts a new notification with localised text.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``. The notification appears immediately and
    /// auto-dismisses after `duration` seconds, or stays until it is
    /// dismissed where `duration` is `nil`.
    ///
    /// - Parameters:
    ///   - messageKey: The key for the notification message text.
    ///   - style: What it is about, which its colour and glyph say (default: ``NotificationStyle/plain``).
    ///   - duration: How long the notification stays visible in seconds (default: 3.0), or `nil` to keep it
    ///     until it is dismissed.
    ///   - placement: Where it is drawn, the channel it stacks in (default: `nil`, the service's
    ///     ``defaultPlacement``).
    ///   - layer: Whether it is drawn above or below sheets, alerts and dialogs (default: `nil`, by whose it
    ///     is — see ``NotificationLayer``).
    ///   - actions: The buttons on it (default: none); choosing one runs its action and dismisses the toast.
    ///   - desktop: Whether it is also posted on the desktop (default: ``NotificationDesktopDelivery/never``).
    /// - Returns: The notification's identifier, for ``dismiss(_:)``.
    @discardableResult
    public func post(
        _ messageKey: LocalizedStringKey, style: NotificationStyle = .plain, duration: TimeInterval? = 3.0,
        placement: NotificationPlacement? = nil, layer: NotificationLayer? = nil, actions: [NotificationAction] = [],
        desktop: NotificationDesktopDelivery = .never
    ) -> NotificationID {
        post(
            messageKey.localized, style: style, duration: duration, placement: placement, layer: layer,
            actions: actions, desktop: desktop)
    }

    /// Posts a new notification, displayed as written.
    ///
    /// The notification appears immediately and auto-dismisses after `duration`
    /// seconds, or stays until it is dismissed where `duration` is `nil`.
    ///
    /// Generic over `StringProtocol` rather than taking a concrete `String`,
    /// which is what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey``. `duration`'s default survives the change: it is
    /// the generic parameter itself that cannot carry one (there would be
    /// nothing left to infer `S` from), and `duration` is not generic.
    ///
    /// - Parameters:
    ///   - message: The notification message text.
    ///   - style: What it is about, which its colour and glyph say (default: ``NotificationStyle/plain``).
    ///   - duration: How long the notification stays visible in seconds (default: 3.0), or `nil` to keep it
    ///     until it is dismissed.
    ///   - placement: Where it is drawn, the channel it stacks in (default: `nil`, the service's
    ///     ``defaultPlacement``).
    ///   - layer: Whether it is drawn above or below sheets, alerts and dialogs (default: `nil`, by whose it
    ///     is — see ``NotificationLayer``).
    ///   - actions: The buttons on it (default: none); choosing one runs its action and dismisses the toast.
    ///   - desktop: Whether it is also posted on the desktop (default: ``NotificationDesktopDelivery/never``).
    /// - Returns: The notification's identifier, for ``dismiss(_:)``.
    @_disfavoredOverload
    @discardableResult
    public func post<S: StringProtocol>(
        _ message: S, style: NotificationStyle = .plain, duration: TimeInterval? = 3.0,
        placement: NotificationPlacement? = nil, layer: NotificationLayer? = nil, actions: [NotificationAction] = [],
        desktop: NotificationDesktopDelivery = .never
    ) -> NotificationID {
        let now = nowNanos()
        let entry = NotificationEntry(
            message: String(message), style: style, placement: placement ?? defaultPlacement,
            owner: owner, layer: layer ?? defaultLayer, actions: actions, duration: duration ?? .infinity,
            postedAtNanos: now)
        if desktop != .never {
            storage.state.withLock { state in
                state.desktopRequests.append((entry.message, desktop))
                state.desktopRequests.removeFirst(max(0, state.desktopRequests.count - Self.desktopQueueLimit))
            }
        }
        add(entry, now: now)
        return entry.id
    }

    /// Where a post that names no layer goes: above presentations for one
    /// that belongs to no window (``current``'s), below them for one a window
    /// or a presentation posted (``NotificationLayer``).
    private var defaultLayer: NotificationLayer {
        owner == nil ? .abovePresentations : .belowPresentations
    }

    /// Notes which notifications are covered at `now` — drawn under something
    /// presented over what posted them, posted for a window not in front, or
    /// waiting for room in their stack —
    /// so their clocks stop (once faded in for those in `allowingFadeIn`,
    /// immediately for off-screen ones), and which are not, so theirs run
    /// again: the window in front's toasts, each frame they are drawn. A
    /// dismissed one is never covered.
    func setCovered(
        _ covered: Set<NotificationID>, allowingFadeIn: Set<NotificationID> = [], atNanos now: UInt64
    ) {
        storage.state.withLock { state in
            for index in state.entries.indices {
                let entry = state.entries[index]
                state.entries[index] =
                    covered.contains(entry.id)
                    ? entry.holding(.covered, atNanos: now, allowsFadeIn: allowingFadeIn.contains(entry.id))
                    : entry.releasing(.covered, atNanos: now)
            }
        }
    }

    /// The placements with toasts now, in the order their stacks came: where
    /// two cross, the first keeps its edge (``NotificationStacking``).
    ///
    /// Kept, not worked out from the toasts each time. A stack keeps its place
    /// until it empties: told by the age of its oldest toast, one whose oldest
    /// had just gone would change places with another in full view.
    func stackOrder() -> [NotificationPlacement] {
        let placements = activeEntries().map(\.placement)
        return storage.state.withLock { state in
            state.stackOrder.removeAll { !placements.contains($0) }
            for placement in placements where !state.stackOrder.contains(placement) {
                state.stackOrder.append(placement)
            }
            return state.stackOrder
        }
    }

    /// The most desktop requests kept for a frame to send: a service nothing
    /// draws keeps no more than this.
    static let desktopQueueLimit = 16

    /// The messages posted to the desktop too since the last frame that sent
    /// them, and how, and forgets them: for the scene to send, through its
    /// terminal, those whose delivery applies now.
    func takeDesktopRequests() -> [(message: String, delivery: NotificationDesktopDelivery)] {
        storage.state.withLock { state in
            defer { state.desktopRequests.removeAll() }
            return state.desktopRequests
        }
    }

    /// Posts a new notification that draws `content`: any views, in place of
    /// a message, inside the toast's border and after its style's glyph.
    ///
    /// ```swift
    /// NotificationService.current.post(style: .success) {
    ///     HStack {
    ///         Text("Exported")
    ///         Text(fileName).bold()
    ///     }
    /// }
    /// ```
    ///
    /// `content` is called each frame the toast is drawn, on the main actor
    /// as a view's body is, so what it shows is live: a toast reading a
    /// download's progress shows it as it moves. It is `@Sendable` because a
    /// post may come from any thread: it captures values, or objects that are
    /// `Sendable`, rather than a view's state. The toast is ``width`` cells
    /// wide; content wider than its inside is laid out in that width, as any
    /// view in a narrower frame.
    ///
    /// - Parameters:
    ///   - style: What it is about, which its colour and glyph say (default: ``NotificationStyle/plain``).
    ///   - duration: How long the notification stays visible in seconds (default: 3.0), or `nil` to keep it
    ///     until it is dismissed.
    ///   - placement: Where it is drawn, the channel it stacks in (default: `nil`, the service's
    ///     ``defaultPlacement``).
    ///   - layer: Whether it is drawn above or below sheets, alerts and dialogs (default: `nil`, by whose it
    ///     is — see ``NotificationLayer``).
    ///   - actions: The buttons on it (default: none); choosing one runs its action and dismisses the toast.
    ///   - content: The views the toast draws.
    /// - Returns: The notification's identifier, for ``dismiss(_:)``.
    @discardableResult
    public func post<Content: View>(
        style: NotificationStyle = .plain, duration: TimeInterval? = 3.0, placement: NotificationPlacement? = nil,
        layer: NotificationLayer? = nil, actions: [NotificationAction] = [],
        @ViewBuilder content: @escaping @MainActor @Sendable () -> Content
    ) -> NotificationID {
        let now = nowNanos()
        let entry = NotificationEntry(
            message: "", content: { AnyView(content()) }, style: style, placement: placement ?? defaultPlacement,
            owner: owner, layer: layer ?? defaultLayer, actions: actions, duration: duration ?? .infinity,
            postedAtNanos: now)
        add(entry, now: now)
        return entry.id
    }

    /// Fades out the notification `id` names, at once, whatever its duration
    /// — one posted to stay until dismissed included. Nothing happens where it
    /// has gone, or is already fading out.
    ///
    /// ```swift
    /// let saving = NotificationService.current.post("Saving…", duration: nil)
    /// try await document.save()
    /// NotificationService.current.dismiss(saving)
    /// ```
    public func dismiss(_ id: NotificationID) {
        dismiss { $0.id == id }
    }

    /// Fades out every notification, at once.
    public func dismissAll() {
        dismiss { _ in true }
    }

    /// Fades out every notification drawn at `placement`, at once: one
    /// channel's, leaving the others'.
    public func dismissAll(at placement: NotificationPlacement) {
        dismiss { $0.placement == placement }
    }

    /// Notes which notification the focus is on at `now` — on its toast, or
    /// on one of its buttons — or that it is on none: that one is held, its
    /// clock stopped, and every other one the focus held is let go, its clock
    /// running again (``NotificationEntry/holding(_:atNanos:allowsFadeIn:)``).
    /// Each frame the toasts are drawn.
    func setFocused(_ id: NotificationID?, atNanos now: UInt64) {
        hold(.focused, on: id, atNanos: now)
    }

    /// Notes which notification the screen selection is on at `now`, or that
    /// it is on none, as ``setFocused(_:atNanos:)`` notes the focus.
    func setSelected(_ id: NotificationID?, atNanos now: UInt64) {
        hold(.selected, on: id, atNanos: now)
    }

    /// Puts `hold` on the notification `id`, and takes it off every other.
    private func hold(_ hold: NotificationHold, on id: NotificationID?, atNanos now: UInt64) {
        storage.state.withLock { state in
            for index in state.entries.indices {
                let entry = state.entries[index]
                state.entries[index] =
                    entry.id == id ? entry.holding(hold, atNanos: now) : entry.releasing(hold, atNanos: now)
            }
        }
    }

    /// Notes that the pointer has come to rest over the toast of `id`, or left
    /// it: it holds the toast as the focus does, and its displays draw a frame
    /// where that changes what they show.
    func setHovered(_ id: NotificationID, _ isHovered: Bool) {
        let now = nowNanos()
        let displays = storage.state.withLock { state -> [RenderCache.Link]? in
            guard let index = state.entries.firstIndex(where: { $0.id == id }) else { return nil }
            let before = state.entries[index]
            let after = isHovered ? before.holding(.hovered, atNanos: now) : before.releasing(.hovered, atNanos: now)
            state.entries[index] = after
            return before.holds != after.holds ? state.displays : nil
        }
        for link in displays ?? [] { link.requestFrame() }
    }

    /// Whether the notification `id` names is up and not yet dismissed: one
    /// whose button may still be chosen.
    package func isUndismissed(_ id: NotificationID) -> Bool {
        storage.state.withLock { state in state.entries.contains { $0.id == id && !$0.isDismissed } }
    }

    /// Fades out the notifications `matches` picks, and asks the apps that
    /// draw them for a frame.
    func dismiss(where matches: (NotificationEntry) -> Bool) {
        let now = nowNanos()
        let displays = storage.state.withLock { state in
            for index in state.entries.indices where matches(state.entries[index]) {
                state.entries[index] = state.entries[index].dismissed(atNanos: now)
            }
            return state.displays
        }
        for link in displays { link.requestFrame() }
    }

    /// Adds `entry`, posted at `now`, and asks the apps that draw this
    /// service for a frame.
    private func add(_ entry: NotificationEntry, now: UInt64) {
        let displays = storage.state.withLock { state in
            // The expired go here too, not only in `activeEntries()`: that is the
            // drawing's to call, and a service nothing draws (a program that posts
            // with no scene up) kept every post it was ever given. The same rule as
            // `activeEntries()`, so what is drawn next is unchanged.
            state.entries.removeAll { now > $0.expiresAtNanos }
            state.entries.append(entry)
            return state.displays
        }
        // Outside the lock: a frame request calls the app's observers.
        for link in displays { link.requestFrame() }
    }

    /// Notes that the app whose render cache `link` is draws this service's
    /// notifications, so a post asks it for a frame. Called on every frame
    /// that draws them; `nil` — a render with no cache — notes nothing.
    package func noteDisplayed(by link: RenderCache.Link?) {
        guard let link else { return }
        storage.state.withLock { state in
            // The usual case: noted already, one comparison.
            guard !state.displays.contains(where: { $0 === link }) else { return }
            state.displays.removeAll { !$0.isAttached }
            state.displays.append(link)
        }
    }

    /// Returns a snapshot of all currently active notifications.
    ///
    /// Entries whose total animation time (fade-in + visible + fade-out) has
    /// elapsed are pruned before the snapshot is returned.
    func activeEntries() -> [NotificationEntry] {
        let now = nowNanos()

        return storage.state.withLock { state in
            state.entries.removeAll { now > $0.expiresAtNanos }
            return state.entries
        }
    }

    /// How many notifications are kept, expired or not, without pruning. For
    /// tests: a number that only grows is a leak.
    var entryCount: Int {
        storage.state.withLock { $0.entries.count }
    }

    /// Removes all active notifications.
    func clear() {
        storage.state.withLock { $0.entries.removeAll() }
    }
}

// MARK: - Environment

extension EnvironmentValues {
    // `current` is A-APPSTATE-2's one queue for the process.
    /// The notification service for posting and managing notifications.
    ///
    /// Read by the scene, which draws the active entries over its content.
    /// A window's views get the app's service stamped as the window's, and a
    /// sheet's or an alert's content as that presentation's, so a post through
    /// it goes under what is presented over its owner unless it names a
    /// ``NotificationLayer`` (``NotificationService/current``'s posts belong to
    /// no window, and go above).
    /// Post notifications via the static accessor:
    ///
    /// ```swift
    /// NotificationService.current.post("Saved!")
    /// ```
    ///
    /// `nil` outside a running application. These are the app's own objects,
    /// created by `AppRunner` and published by `RenderLoop.buildEnvironment()`
    /// — so a bare `EnvironmentValues()` (a headless render, a test) has none,
    /// which is the truth. It used to hand out a SHARED instance instead, and
    /// every such render mutated the same object: two tests rendering sheets in
    /// parallel both registered their ESC item into it and read each other's
    /// back. The convention here is the one `focusManager` and
    /// `keyEventDispatcher` already follow — a runtime service is Optional, and
    /// absent means absent.
    ///
    /// A running app's is ``NotificationService/current``. A `TestApp`'s is a
    /// queue of its own, on its test clock, as it has its own `@AppStorage`
    /// store and undo manager: every `TestApp` drawing `current` (the one
    /// queue for the process) drew the toasts of the tests running beside
    /// it, and stamped them by the machine's clock while its frames ran on the
    /// test's. So a test sees what its app posts here; a post through `current`
    /// goes to the process's queue, which no `TestApp` draws.
    public var notificationService: NotificationService? {
        // Kept in the substrate's `.notificationService` slot
        // (`FeatureObjectSlot`), which detaching an environment clears: the
        // service belongs to the window chrome, above the substrate, so the
        // substrate clears the slot without naming this type.
        // The slot holds the app's one service, the same object every frame;
        // whose a post is travels beside it as a value (`notificationOwner`),
        // joined here, so the environment a memoised body compares is
        // unchanged from frame to frame.
        get { (self[featureObject: .notificationService] as? NotificationService)?.owned(by: notificationOwner) }
        set { self[featureObject: .notificationService] = newValue }
    }
}
