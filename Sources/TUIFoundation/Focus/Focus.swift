//  🖥️ TUI — A Terminal UI framework for Swift
//  Focus.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Focus Manager

/// Manages focus state across the application.
///
/// The focus manager organizes interactive elements into **focus sections**.
/// Each section is a named, focusable area (e.g. a sidebar, a content panel,
/// a modal) that contains its own list of focusable elements.
///
/// - **Tab / Shift+Tab** cycles between sections.
/// - **Up/Down arrows** navigate within the active section's focusable elements.
/// - **Enter/Space** activates the focused element.
///
/// Elements registered without an explicit section go into a default section.
/// When only one section exists, Tab cycles elements within it (legacy behavior).
///
/// `FocusManager` is injected via the Environment system.
/// Each app instance gets its own `FocusManager`, ensuring test isolation.
///
/// # Usage
///
/// ```swift
/// // Access via Environment in views
/// let focusManager = context.environment.focusManager
///
/// // Register a section (done by .focusSection() modifier)
/// focusManager.registerSection(id: "playlist")
///
/// // Register a focusable element in a section
/// focusManager.register(button, inSection: "playlist")
///
/// // Move focus
/// focusManager.focusNextInSection()     // within active section
/// focusManager.focusPreviousInSection() // within active section
/// focusManager.activateNextSection()    // switch to next section
///
/// // Check focus
/// if focusManager.isFocused(button) {
///     // render focused style
/// }
/// ```
public final class FocusManager {
    /// The default section ID for elements registered without an explicit section.
    package static let defaultSectionID = "__default__"

    /// Registered focus sections in render order. Internal, with
    /// ``sectionCount`` for the other modules (CONTRIBUTING.md, "Crossing a
    /// module boundary").
    private(set) var sections: [FocusSection] = []

    /// Index of ``sections`` by section id for O(1) lookup.
    var sectionsByID: [String: FocusSection] = [:]

    /// Cached result of ``currentFocused``, invalidated on section/focus mutations.
    var cachedFocused: Focusable?
    var cachedFocusedValid = false

    /// Sections that sit side by side as one row of columns, keyed by each member's
    /// id, in left-to-right order — so Left and Right can move between them. Posted
    /// every frame by the container that lays them out, through
    /// `registerSectionGroup(_:)`, and cleared with the sections themselves.
    var sectionGroups: [String: SectionGroup] = [:]

    /// How the arrow keys a focused control leaves unused move the focus, and
    /// what the geometric ones go by. See `FocusManagerGeometricArrows.swift`.
    var arrows = ArrowFocusState()

    /// Last frame's sections — see ``beginRenderPass()``. Read when the focused
    /// element is not registered in the CURRENT frame's ring: by
    /// ``notifyFocusLost()``, to reach it anyway, and by `recoveryTarget(after:)`,
    /// to find where it stood.
    private(set) var previousSections: [FocusSection] = []

    /// Size and pairwise-distinct focus IDs each larger section held when the
    /// last walk ended, so steady-state walks reserve capacity and match
    /// slot-for-slot without hashing.
    private var lastWalkSeeds: [String: FocusSection.WalkSeed] = [:]

    /// Set when focus was assigned directly from section memory (a modal
    /// dismissal restoring the page's control) at a moment the target could
    /// not possibly be registered yet. The element must still be told it holds
    /// focus again — its editing session, its reveal — so ``endRenderPass()``
    /// fires `onFocusReceived` once registration has completed and the element
    /// is real.
    ///
    /// While this is set, `focusedID` names an element that has not been told it
    /// holds focus — the one interval in which that is true. ``notifyFocusLost()``
    /// reads it for exactly that reason: a loss must not be announced for an
    /// arrival that never was.
    private var pendingRestoreNotificationID: String?

    /// The ID of the currently active section.
    private var activeSectionID: String? {
        didSet {
            if oldValue != activeSectionID { invalidateFocusedCache() }
        }
    }

    /// The currently focused element's ID within the active section.
    ///
    /// Written through `didSet` because a focus move leaves a cached buffer at
    /// either end of it stale, and nothing a memo keys on can see that: a
    /// control's buffer draws the focus ring it had while it rendered, while
    /// its identity, its view value and its size are all unchanged by the move.
    /// So every assignment drops the cached renders of the id it left and the
    /// id it took (``invalidateCachedRender(of:)``), which covers the paths
    /// that assign focus straight from section memory — a modal dismissal, a
    /// Tab across a section boundary — by construction rather than by each of
    /// them remembering to.
    ///
    /// The same `didSet` ends the automatic first-control focus's standing as
    /// nobody's (``FocusScopeRegistry/autoFocusedID``) whenever the focus moves
    /// off it — by any path, those that assign this property directly
    /// included — so a later preference can never take a focus the user, the
    /// app or a `.defaultFocus` placed — and the hold an edit has against a
    /// wandering pointer (``FocusScopeRegistry/inputHeldID``).
    private var focusedID: String? {
        didSet {
            guard oldValue != focusedID else { return }
            invalidateFocusedCache()
            invalidateCachedRender(of: oldValue)
            invalidateCachedRender(of: focusedID)
            dropDrawingsAwaitingFocus()
            focusScopes.focusMoved(to: focusedID)
            if focusedID != nil, activeSectionID == resignedSectionID { resignedSectionID = nil }
            // The focus moved off the button a click put it on.
            if let origin = clickFocusOrigin, origin.clickedID != focusedID { clickFocusOrigin = nil }
            if !resizeFocus.isSettling { resizeFocus.choiceGeneration &+= 1 }
        }
    }

    // See Documentation/Layout and scrolling/Scroll anchoring.md §6.
    /// The focus across a resize: what a pass's end drops and hands back, and
    /// how the person's moves of it are told from the manager's
    /// (`FocusManager+ResizedAway.swift`).
    var resizeFocus = ResizeFocusState()

    // Owner's ruling NR-CLICKFOCUS (a), 2026-11-30.
    /// Where the focus was before a click on a `Button` moved it to the
    /// button (``focusForClick(id:)``), while it is still there and no key has
    /// reached it: what a screen the click pushes, or a surface it presents,
    /// hands the focus back to when it goes (``activateSection(id:focusBoundary:revertsClickFocus:)``),
    /// rather than the button.
    private var clickFocusOrigin: ClickFocusOrigin?

    /// See ``clickFocusOrigin``.
    private struct ClickFocusOrigin {
        /// The button the click focused.
        let clickedID: String
        /// The active section before the click.
        let sectionID: String?
        /// The focused control before the click, if any.
        let focusedID: String?
    }

    // Owner's ruling O-12 (a), 2026-11-21, narrowing I5 in Documentation/SwiftUI parity/
    // Deliberate deviations from SwiftUI.md.
    /// The section whose focus the app resigned — an `@FocusState` set to
    /// `nil` or `false` while one of its controls held the focus — and which
    /// the manager therefore leaves without one: ``register(_:inSection:)``
    /// and ``endRenderPass()`` make no automatic first-control choice there.
    /// Cleared the moment the focus lands anywhere, by Tab, an arrow, a click
    /// or the app, as in SwiftUI, where nothing is focused until then. A
    /// sheet presented meanwhile is another
    /// section, and focuses its first control as ever.
    var resignedSectionID: String?

    /// Whether the focused control is being told that it lost the focus to a
    /// surface presented over the page — a menu, a sheet — which gives it back
    /// as it closes. For a control whose losing the focus means more than that
    /// the keys go elsewhere for now: an empty search field's ends its search.
    package internal(set) var isYieldingToPresentation = false

    /// What to do once nothing presented over the page holds the keyboard and
    /// the focus has settled (``whenPresentationsClose(_:)``).
    var afterPresentations: [() -> Void] = []

    /// Where the control answering to each focus id last rendered, with the
    /// render generation it registered in. Filled by
    /// `FocusRegistration.register` — the one registrar every interactive
    /// control goes through — and pruned like ``focusBindings``, so a windowed
    /// list of thousands of rows keeps only the ones on screen.
    ///
    /// A focus id is what this manager moves focus between; a `ViewIdentity` is
    /// what the render cache keys buffers on. Registration is the only moment
    /// the two are known together.
    ///
    /// `drawnBelow` is whether the control's focus can change what is drawn
    /// BELOW its identity — see ``FocusDrawnOnlyAtItself``.
    var focusIdentities: [String: (identity: ViewIdentity, generation: UInt64, drawnBelow: Bool)] = [:]

    /// The cache holding the buffers that draw those controls, so a focus move
    /// can drop the ones at either end of it — through its link, since the
    /// cache is not owned here, and a weak reference would put every retain and
    /// release of the cache through the runtime's slow path (see
    /// `RenderCache.Link`).
    ///
    /// Recorded by each registration rather than wired at construction, because
    /// a manager meets a cache only through the contexts that render into it —
    /// which is also what keeps the throwaway managers right: a dimmed
    /// backdrop's manager and the focus-reach probe's scratch one each end up
    /// pointed at the cache their own render used.
    private(set) var renderCacheHandle: RenderCache.Handle?

    /// The pass's state storage, recorded alongside live focus declarations so
    /// ``pruneFocusRegistry()`` and ``FocusScopeRegistry`` can tell whether a
    /// view whose declaration went quiet behind a modal backdrop is still live
    /// in the tree.
    weak var stateStorage: StateStorage?

    /// The views that drew from what they last knew of the focus, because it
    /// had not landed, and what they took it to be (whether it was inside
    /// them): dropped from the cache when it moves, where that was wrong
    /// (`FocusManager+UnlandedFocus.swift`).
    var drawnAwaitingFocus: [ViewIdentity: Bool] = [:]

    /// The last focused element ID per section, so returning to a section
    /// (e.g. dismissing a modal whose overlay activated its own section)
    /// restores its focus instead of resetting to the section's first element.
    /// Without this, opening then closing a modal moved focus to the top of the
    /// page — and a `ScrollView` would snap-scroll there, resetting the scroll.
    ///
    /// Readable outside this file because ``focusedValuesIdentity`` reads the
    /// focus a menu was opened over from it, and writable because the sweep
    /// that keeps it bounded is in a file of its own
    /// (`FocusManagerSectionSweep.swift`).
    var sectionFocusMemory: [String: String] = [:]

    /// Sections that belong to a presented modal / alert — surfaces that *grab*
    /// input. Re-marked each render by the presentation modifiers (cleared in
    /// `beginRenderPass`). When the active section is one of these, the app's
    /// global default key bindings (appearance / theme cycling) must not fire
    /// behind the modal; see `InputHandler` and ``activeSectionIsModal``.
    private(set) var modalSectionIDs: Set<String> = []

    /// ``modalSectionIDs`` as the previous frame left them, snapshotted by
    /// ``beginRenderPass()`` before it clears them.
    ///
    /// For a presenter asking whether the active section belongs to a surface
    /// presented on top of its own (`activatePresentedSection(id:)`): that
    /// surface renders later in the pass than its presenter, so this frame's
    /// marks do not exist yet when the question is asked.
    var previousModalSectionIDs: Set<String> = []

    /// The modal sections whose content is being drawn, innermost last
    /// (``beginPresentedContent(sectionID:)``).
    var presentedContentStack: [String] = []

    /// The modal section each section registered inside a presented surface's
    /// content was drawn in: a `.focusSection`, a navigation stack's pushed
    /// screen or a split view's column in a sheet, an alert presented from a
    /// sheet. Rebuilt every walk. See ``presentationRoot(of:)``.
    var sectionPresenters: [String: String] = [:]

    /// The section each section was drawn inside, where it was: what its
    /// status bar items are added to. A presentation's own section is inside
    /// none. Rebuilt every walk.
    package private(set) var enclosingSections: [String: String] = [:]

    /// ``sectionPresenters`` as the previous frame left them, for a presenter
    /// asking before this frame's content has registered.
    var previousSectionPresenters: [String: String] = [:]

    /// Sections a menu is open in (``markSectionMenu(id:)``): each holds the
    /// keyboard and leaves the focus, for the focused values, where it was.
    /// Re-marked each render by the menu's presenter and cleared with
    /// ``modalSectionIDs``.
    private(set) var menuSectionIDs: Set<String> = []

    /// ``menuSectionIDs`` as the previous frame left them, snapshotted by
    /// ``beginRenderPass()``: what a reader drawn before this frame's menu
    /// asks, as ``previousModalSectionIDs`` is for a presenter.
    private(set) var previousMenuSectionIDs: Set<String> = []

    /// How to close each surface presented this frame, by its section: posted
    /// every frame the surface is drawn (``notePresentation(id:dismiss:)``,
    /// ``noteClosingWithHost(id:action:)``).
    var presentationDismissals: [String: PresentationClosing] = [:]

    /// ``presentationDismissals`` as the previous frame left them, snapshotted
    /// by ``beginRenderPass()``: what closes a surface that was presented last
    /// frame and was not drawn in this one, or one inside a surface dismissed
    /// before it was drawn again.
    var previousPresentationDismissals: [String: PresentationClosing] = [:]

    /// What the screen's panes post each frame: the rows each sheet docked
    /// live at the bottom of the content area takes from the page
    /// (``notePresentationDock(id:resolver:)``), this walk's and the last
    /// frame's (``presentationDock(in:storage:)``).
    var panes = PaneLedger()

    /// Which device drove the most recent input event.
    ///
    /// A control that behaves differently depending on how it was activated —
    /// a menu opening with or without a selection — needs this because by the
    /// time its action runs, a `Button` has erased the difference: a click and
    /// a Return both just call the action. Kept here because `FocusManager` is
    /// the object that already decides where focus lands, and every event
    /// closure that would want this already holds one.
    package var lastInputSource: InputSource { _lastInputSource }

    /// ``lastInputSource``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _lastInputSource: InputSource = .keyboard

    /// How many keys have arrived, one more for each
    /// (``noteInputSource(_:)``): what a windowed stack whose rows carry no
    /// data signature keeps the row its walk in from an edge, or past the
    /// focused row, found by, so the walk is made again on the frame after a
    /// key, which may have changed the rows, and on no other
    /// (`_VStackCore.edgeFocusStop`, `_VStackCore.farFocusContinuation`).
    package private(set) var keyGeneration: UInt64 = 0

    /// How many rows the focus ring's walks have drawn to look at, ever: the
    /// walk in from a windowed stack's edge, the way on from its focused row
    /// and a pulled column's entry walk (`_VStackCore.nearestFocusableRow`).
    /// What tests and the stress tool read to see what a frame walked; a
    /// row the render cache serves counts, as it is still asked.
    package private(set) var focusWalkRows = 0

    /// Counts one row a focus-ring walk drew (``focusWalkRows``).
    package func noteFocusWalkRow() {
        focusWalkRows &+= 1
    }

    /// Where an input event came from — see ``lastInputSource``.
    package enum InputSource {
        case keyboard
        case pointer
    }

    /// Sections that may rest with NOTHING focused.
    ///
    /// A menu opened by the POINTER opens with no row highlighted — macOS
    /// behaviour, and the honest one: the pointer has not chosen anything yet,
    /// so pre-selecting an item invites a mis-click. The first arrow then
    /// chooses (Down → first item, Up → last), which the ring already does from
    /// an empty state. A menu opened from the KEYBOARD does not set this: there
    /// is no pointer, so it must start somewhere.
    ///
    /// Re-marked each render by whatever presents the section and cleared in
    /// ``beginRenderPass()``, exactly like ``modalSectionIDs`` — a dismissed
    /// menu simply stops marking and the flag evaporates.
    private var optionalFocusSectionIDs: Set<String> = []

    /// Sections that never take the keyboard by themselves: the window's
    /// toolbars. See `FocusManagerPassiveSection.swift`, where they are
    /// registered and handed back from.
    var passiveSectionIDs: Set<String> = []

    /// Whether this manager may give focus to a control merely because it
    /// registered. Set on the throwaway manager the page-beneath-a-modal
    /// renders into (`RenderContext.isolatedForBackground()`): that render
    /// exists only to draw a dimmed backdrop, so nothing in it should become
    /// focused — and crucially nothing should ACT on becoming focused. An
    /// auto-focused background control fires `onFocusReceived`, whose
    /// scroll-to-reveal then rewrites the page's scroll position, which is
    /// why the backdrop used to need a throwaway `StateStorage` too (and why
    /// the page's state was being pruned as a side effect). Suppressing the
    /// cause lets the backdrop share the real storage, so it draws the page
    /// as it actually is.
    ///
    /// Explicit focus (`focus(id:)`, section restore) is unaffected — only
    /// the "first registrant wins an empty focus" rule is.
    var suppressesAutoFocus = false

    /// How many elements have registered with this manager, ever: what a
    /// probe's walk reads before and after a row (`_VStackCore
    /// .nearestFocusableRow`), so a row that registered nothing is passed by
    /// without asking ``hasFocusableElement`` of everything the walk's rows
    /// registered before it. Never reset: only its change is read.
    private(set) var registrationCount = 0

    /// How many elements have registered with this manager able to take the
    /// focus as they did, ever: what a paging tab view reads before and after
    /// drawing its page, to learn whether anything on the page can hold the
    /// focus (`_TabViewCore.renderPage`). A disabled control registers too,
    /// and is not counted. Never reset: only its change is read.
    package private(set) var focusableRegistrationCount = 0

    /// Whether this manager is the throwaway one a dimmed backdrop renders
    /// under (see `RenderContext.isolatedForBackground()`), rather than the
    /// app's real focus system.
    ///
    /// A backdrop render must not be mistaken for the page being live: it is a
    /// picture of the page, drawn so the modal has something to dim. Anything
    /// that would otherwise treat "I am rendering" as "I am the current focus
    /// system" — the `.focused` modifiers wiring their store, above all — has
    /// to ask this first.
    package var isBackdrop: Bool { get { _isBackdrop } set { _isBackdrop = newValue } }

    /// ``isBackdrop``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _isBackdrop = false

    /// Whether this pass's end chooses a dropped focus as for a window's first
    /// content rather than walking to its neighbour (``chooseFocusAfresh()``).
    var choosesFocusAfresh = false

    /// For each section that was activated *over* another, the section to revert
    /// to when it is deactivated (e.g. a modal section reverts to the page's).
    ///
    /// Readable outside this file because `activatePresentedSection(id:)` walks
    /// it to tell a surface stacked on a presentation from anything else, and
    /// writable because the sweep that keeps it bounded is in a file of its
    /// own (`FocusManagerSectionSweep.swift`).
    var sectionRevertTarget: [String: String] = [:]

    /// For each section another was activated over, its ring's focus ids as
    /// last frame drew it before that: where a control that left the tree
    /// while the other held the keyboard stood (`departedPosition(of:in:)`).
    ///
    /// A menu's item can remove the very view its menu hangs from, and a
    /// `.contextMenu`'s content stops registering while its menu is open, so
    /// last frame's ring may not hold it. Kept beside ``sectionFocusMemory``,
    /// and swept with it (`FocusManagerSectionSweep.swift`).
    var ringBeforeActivation: [String: [String]] = [:]

    /// The size ``sectionFocusMemory`` and ``sectionRevertTarget`` together
    /// may reach before a write sweeps out the sections that have gone
    /// (``sweepSectionTablesIfGrown()``).
    var sectionSweepThreshold = FocusManager.minimumSectionSweepThreshold

    // Durable focus intent: "Locating things without drawing them" §5d.
    /// A focus request whose target was not registered when it was made —
    /// durable focus intent (focus identity is durable; the registration set
    /// is per-frame, exactly the controls drawn last frame). Held until a registration with this ID
    /// appears: windowing containers consult it (`renderViewportWindow`) and
    /// render the routed-to row precisely so it registers, resolving the
    /// intent in the same pass. Expires after `pendingFocusPassBudget`
    /// render passes so an ID that matches nothing doesn't scan forever; any
    /// other explicit focus change clears it.
    public private(set) var pendingFocusID: String?

    /// Render passes the pending intent survives unresolved: one for the
    /// routing render it triggers, one of slack for an intervening frame.
    private static let pendingFocusPassBudget = 2

    /// Passes remaining before ``pendingFocusID`` expires.
    private var pendingFocusPassesRemaining = 0

    /// A monotonic counter that increments every time the
    /// currently focused element handles (consumes) a key event.
    /// Used by ``ScrollView`` to tell apart "the focused control
    /// was just interacted with" from "the wheel just fired";
    /// when the counter changes between renders, the ScrollView
    /// snaps its viewport back to the focused control even
    /// though `currentFocusedID` itself hasn't changed.
    ///
    /// Settable within the module rather than within this file alone: a subtree
    /// jump bumps it from `FocusManagerSubtreeJump.swift` for the same reason
    /// `dispatchKeyEvent` bumps it here — the cursor moved on purpose, so the
    /// viewport has to follow. Publicly it is still read-only.
    public internal(set) var focusedInteractionGeneration: UInt64 = 0

    /// A `Home`/`End` still travelling: the rows it is headed for may not exist
    /// yet.
    ///
    /// A menu taller than the terminal lays out only the rows it can show, so
    /// only those are registered — "the last row" is the last one CURRENTLY
    /// laid out. Jumping there scrolls, the next pass lays out the rows that
    /// scroll revealed, and the jump resumes against them. It settles in a
    /// frame or two, and stops the moment a pass cannot move it further.
    ///
    /// Not private: the jump that arms it is made in
    /// `FocusManagerSubtreeJump.swift`, beside the type that says where it can
    /// land, while ``endRenderPass()`` here is what resumes it.
    var pendingSubtreeJump: (path: String, jump: SubtreeFocusJump)?

    /// The last Tab or Shift-Tab, and a lazy stack's row it is to be taken on
    /// to: see `FocusManager+TabEntry.swift`.
    var tabEntry = TabEntryState()

    /// Callback triggered when focus changes (element or section).
    public var onFocusChange: (() -> Void)?

    // MARK: @FocusState binding registry

    /// Per-`@FocusState` value→binding maps, keyed by the store's stable id.
    /// Rebuilt as `.focused(_:equals:)` modifiers render, but kept HERE — on the
    /// manager that outlives any single frame's view structs — so a
    /// `@FocusState` read at the top of a body (before its `.focused` modifiers
    /// have re-registered this frame) still resolves against the last frame's
    /// mapping. This is what makes `if focus == .name { … }` read the live
    /// focus, not a momentarily-empty map. Entries carry a render generation so
    /// ``pruneFocusRegistry()`` can drop those whose control left the tree,
    /// keeping the maps bounded to the working set (a windowed list of thousands
    /// of `.focused` rows never accumulates thousands of stale entries).
    var focusBindings: [String: [AnyHashable: FocusBinding]] = [:]

    /// A `@FocusState` value set before any control bound to it had
    /// registered, per store, with the pass it was set in: applied when such a
    /// control registers (``registerFocusBinding(store:value:focusID:)``), and
    /// forgotten after the next pass if none does. The common case is a field
    /// that appears and is focused at once — `.onAppear { focused = true }` on
    /// a bar that has just appeared — since `onAppear` runs before its content
    /// draws, and so before the field's `.focused` has registered.
    var pendingFocusValues: [String: (value: AnyHashable, generation: UInt64)] = [:]

    /// The pending values kept waiting through this pass's end by a search
    /// still looking for the row that binds them, per store, by the pass
    /// each was set in (``keepPendingFocusValue(ofStore:write:)``). Asked
    /// again on every pass the search goes on; emptied by each pass's end.
    var keptPendingFocusValues: [String: UInt64] = [:]

    /// How much of each pass an app's lazy stack spends looking for the row
    /// a waiting value or a default binds (`StackBoundFocusSeek.swift`): a
    /// few milliseconds in an app, so the frames go on drawing however many
    /// rows the search has to look at. `HeadlessApp`, and so `TestApp`, looks
    /// at a fixed count of rows instead, so the frame a test reads the find
    /// on is the same on every machine, as its render cache learns nothing
    /// from the clock (`RenderCache.learnsFromTiming`).
    package var lazySearchSlice = LazySearchSlice.time(.milliseconds(4))

    /// The declared default-focus value per store (from `.defaultFocus`), used
    /// to pick the initial focus once its bound control's id is known.
    var focusDefaultValues: [String: DefaultFocusDeclaration] = [:]

    /// Each control's handoff (from `.focusHandoff(_:_:)`), keyed by the control's
    /// focus id: where its focus goes when it can no longer hold it. Stamped and
    /// pruned like ``focusBindings``, and kept past its frame for the same kind of
    /// reason: a control that has just left the tree is recovered by the handoff
    /// it declared on its last frame. See `FocusManagerRecovery.swift`.
    var focusHandoffs: [String: FocusHandoff] = [:]

    /// Hands out ``DefaultFocusDeclaration/sequence``.
    var defaultFocusSequence: UInt64 = 0

    /// Store ids whose default focus has been applied, mapped to the declaring
    /// view's identity — `.defaultFocus` sets the INITIAL focus once, at either
    /// priority, then leaves the user in control. Dropped only when the
    /// declaring view leaves the tree (not while it renders behind a modal
    /// backdrop), so a dismissed and re-presented scope re-applies its default
    /// while a sheet over it does not.
    var appliedDefaultFocus: [String: ViewIdentity] = [:]

    /// Stores whose default an app's lazy stack asked to keep unspent for one
    /// more pass (``holdDefaultFocus(ofStore:)``): `held`, this pass's asks,
    /// and `given`, every store held while its declaration lives, so a
    /// default is held at most once.
    var defaultFocusHolds: (held: Set<String>, given: [String: ViewIdentity]) = ([], [:])

    /// Monotonic per-render-pass counter, bumped in ``beginRenderPass()``, used
    /// to age out `@FocusState` registry entries whose control stopped rendering.
    private(set) var focusRenderGeneration: UInt64 = 0

    /// What `.focusedValue(_:_:)` and `.focusedSceneValue(_:_:)` publish, and
    /// `@FocusedValue` reads back for the focus — see `FocusedValueRegistry`.
    ///
    /// Settable so a dimmed backdrop's throwaway manager can read the live one's
    /// (`RenderContext.isolatedForBackground()`): a reader on the page beneath
    /// a sheet still sees the values the live tree publishes, for the live
    /// focus (`FocusedValueRegistry.owner`), while the backdrop's own
    /// publishers are refused (`FocusedValueRegistrar`).
    package var focusedValues: FocusedValueRegistry { get { _focusedValues } set { _focusedValues = newValue } }

    /// ``focusedValues``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _focusedValues = FocusedValueRegistry()

    // Made `@usableFromInline` in module split step A3.
    /// The focus scopes and default-focus preferences on screen — see
    /// `FocusScope.swift`.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline let focusScopes = FocusScopeRegistry()

    /// Creates a new focus manager instance.
    public init() {
        _focusedValues.owner = self
    }

    /// The currently active focus section.
    var activeSection: FocusSection? {
        guard let activeID = activeSectionID else { return nil }
        return section(id: activeID)
    }

    /// The ID of the currently active section, if any.
    package var activeSectionIdentifier: String? { activeSectionID }

    /// Whether the active section belongs to a presented modal / alert — i.e. a
    /// surface that grabs input. The `InputHandler` consults this to suppress the
    /// app's global default key bindings (appearance / theme) so they don't fire
    /// behind a modal. See ``markSectionModal(id:)``.
    /// Whether the active section belongs to a presented, input-grabbing
    /// surface — a modal, an alert, a popover, an open menu.
    ///
    /// A modal section is a focus TRAP as well as an input grab: Tab cycles
    /// within it and never past it, exactly as it does when a screen has only
    /// one section. Letting the ring carry on into the page underneath focused
    /// a control that is not reachable, could not be operated, and was pulled
    /// back at the end of the pass — visible as a flicker on the page's first
    /// control every time Tab was pressed inside a popover whose content had
    /// nothing to focus.
    ///
    /// A section drawn inside a modal's content (``presentationRoot(of:)``) is
    /// part of it: a `.focusSection` or a navigation stack's screen in a sheet
    /// holds the keyboard as the sheet's own section does.
    package var activeSectionIsModal: Bool {
        activeModalSectionID != nil
    }

    /// The active section where it is modal (``activeSectionIsModal``), else
    /// `nil`: the section whose own keyboard shortcuts are the only ones that
    /// fire (`KeyboardShortcutRegistry.Scope`).
    ///
    /// The modal's own section where the focus is in a section drawn inside it.
    package var activeModalSectionID: String? {
        presentationRoot(of: activeSectionID)
    }

    /// Whether the active section is one a menu is open in
    /// (``markSectionMenu(id:)``): modal, as ``activeSectionIsModal`` says,
    /// for the keyboard, but closed by the choice made in it.
    package var activeSectionIsMenu: Bool {
        guard let activeID = activeSectionID else { return false }
        return menuSectionIDs.contains(activeID)
    }

    /// Whether anything registered so far can actually take the focus.
    ///
    /// The question a PROBE render asks of a throwaway manager — "did this
    /// subtree contribute a focus stop?" — answered without the manager having
    /// to focus something in order to answer it. `_VStackCore
    /// .nearestFocusableRow` used to read `currentFocusedID != nil`, which
    /// works only because `register` auto-focuses the first focusable element
    /// on an empty manager; the probe's rows carry the app's REAL handlers, so
    /// that auto-focus fired `onFocusReceived()` on a row nobody had focused.
    ///
    /// "Registered anything" is not the same question and would be the wrong
    /// one: a disabled control still registers, with `canBeFocused` false, so
    /// the ring can filter it at move time.
    var hasFocusableElement: Bool {
        sections.contains { $0.focusables.contains(where: { $0.canBeFocused }) }
    }

    /// Whether any sections are registered (besides potentially the default).
    var hasSections: Bool {
        !sections.isEmpty
    }

    /// The ID of the currently focused element, if any.
    public var currentFocusedID: String? { focusedID }

    /// Where the focused control last rendered, if anything holds the focus:
    /// what SwiftUI's `onKeyPress` asks to decide whether the focus is inside
    /// its view.
    package var focusedIdentity: ViewIdentity? {
        focusedID.flatMap { focusIdentities[$0]?.identity }
    }

    /// Where the control answering to `focusID` last rendered.
    func renderedIdentity(ofFocusID focusID: String) -> ViewIdentity? {
        focusIdentities[focusID]?.identity
    }

    /// Whether the currently focused element is a text-input handler.
    ///
    /// When `true`, the input handler should give the focused element
    /// priority for key events before dispatching to other layers.
    package var hasTextInputFocus: Bool {
        currentFocused is any TextInputFocusHandler
    }
}

// MARK: - Public API

extension FocusManager {
    /// Registers a focusable element in a specific section.
    ///
    /// If the section doesn't exist, it is created automatically.
    /// If no element is focused yet in the active section, the element
    /// is auto-focused.
    ///
    /// - Parameters:
    ///   - element: The element to register.
    ///   - sectionID: The section to register in. Defaults to the active section
    ///     or the default section if no section is active.
    public func register(_ element: Focusable, inSection sectionID: String? = nil) {
        // Membership comes from WHERE the control renders — the environment's
        // activeFocusSectionID, threaded here by FocusRegistration and set by
        // .focusSection, modal/alert presentation, and NavigationSplitView's
        // columns. A nil means "no enclosing section": file it in the stable
        // default section. Falling back to the momentarily-ACTIVE section
        // (the old behaviour) made membership and section ORDER drift with
        // focus — focus a split-view divider and the next frame filed the
        // page's controls into the divider's section, created FIRST that
        // pass, collapsing Tab into a two-stop oscillation.
        let targetID = sectionID ?? Self.defaultSectionID

        // Ensure section exists
        if sectionsByID[targetID] == nil {
            registerSection(id: targetID)
        }

        guard let section = sectionsByID[targetID] else { return }
        section.register(element)
        if element.focusID == focusedID { invalidateFocusedCache() }
        registrationCount &+= 1
        if element.canBeFocused { focusableRegistrationCount &+= 1 }

        // Auto-activate section and auto-focus first element if needed — and
        // take the keyboard from a passive section holding none.
        if activeSectionID == nil || (activeSectionIsIdlePassive && !passiveSectionIDs.contains(targetID)) {
            activeSectionID = targetID
        }
        // Hold off auto-focusing the section's first element while a
        // `.defaultFocus` still wants the initial focus — otherwise the first
        // control would transiently receive (and then lose) focus this frame,
        // firing a spurious editing-began/ended on the wrong control. The
        // default lands directly in `endRenderPass`.
        // A `.prefersDefaultFocus` that has not had its say yet holds it off
        // likewise (`FocusScopeRegistry.holdsAutoFocus`) — from every control
        // but the preferred one, which takes it here, so it is drawn focused
        // in the frame it first appears in.
        if targetID == activeSectionID && focusedID == nil && element.canBeFocused
            && !section.holdsReservation
            && !hasUnresolvedDefaultFocus
            && (!focusScopes.holdsAutoFocus || focusScopes.isDuePreference(element.focusID))
            && !optionalFocusSectionIDs.contains(targetID)
            && !suppressesAutoFocus
            && targetID != resignedSectionID
            && element.takesAutomaticFocus
        {
            // Chosen by the manager, not asked for: a preference may replace it.
            focusPreservingPendingIntent(element, automatically: true)
        }

        // A pending focus intent resolves the moment its target registers —
        // the windowing container rendered the routed-to row for exactly this.
        if let pending = pendingFocusID, element.focusID == pending, element.canBeFocused {
            pendingFocusID = nil
            if activeSectionID != targetID {
                activeSectionID = targetID
            }
            focusPreservingPendingIntent(element)
        }
    }

    /// Registers a focusable element (legacy API, uses active or default section).
    ///
    /// This overload exists for backward compatibility. New code should use
    /// ``register(_:inSection:)`` to explicitly assign sections.
    ///
    /// - Parameter element: The element to register.
    public func register(_ element: Focusable) {
        register(element, inSection: nil)
    }

    /// Records where the control answering to `focusID` rendered, and the cache
    /// holding what it drew.
    ///
    /// Called by `FocusRegistration.register` for every interactive control,
    /// *before* it registers the element: ``register(_:inSection:)`` can focus
    /// the element on the spot — an empty section auto-focuses its first
    /// registrant, and a pending intent resolves the moment its target appears
    /// — and that write drops this control's cached renders, which it can only
    /// do once this is known.
    ///
    /// - Parameters:
    ///   - identity: Where the control rendered this pass.
    ///   - focusID: The id it declared this pass.
    ///   - cache: The render cache of the render that made it, or `nil` when
    ///     there is none (an isolated render, a test).
    ///   - drawnBelow: Whether the control's focus can change what is drawn
    ///     below its identity: `false` for a ``FocusDrawnOnlyAtItself``.
    package func noteFocusIdentity(
        _ identity: ViewIdentity, for focusID: String, cachedIn cache: RenderCache?, drawnBelow: Bool = true
    ) {
        renderCacheHandle = cache?.handle
        focusIdentities[focusID] = (identity: identity, generation: focusRenderGeneration, drawnBelow: drawnBelow)
    }

    /// Drops the cached buffers that draw the control answering to `focusID`,
    /// whose focus state has just changed while its buffer has not.
    ///
    /// The scope is a `@State` write's — the identity, its ancestors and its
    /// descendants — but this is applied at once rather than queued, and asks
    /// for no frame. Both differences are deliberate:
    ///
    /// - **At once**, because focus moves mid-walk as well as between frames:
    ///   ``register(_:inSection:)`` auto-focuses the first registrant of an
    ///   empty section, and a memo still rendering above it must see the
    ///   invalidation and decline to store the buffer it drew before the focus
    ///   landed. That is what `RenderCache.isStorable`'s
    ///   `invalidatedDuringRender` asks, and only a synchronous clear moves the
    ///   counter it reads.
    /// - **No frame request**, because a move already announces itself through
    ///   ``onFocusChange``, which is what schedules the repaint. Asking here as
    ///   well would also ask for managers whose owner wired no callback — a
    ///   backdrop's, a probe's, a test's — so a first registrant auto-focusing
    ///   into a manager built fresh each frame would ask for another frame
    ///   forever, which is a settled page that never idles.
    ///
    /// A focus id with nothing recorded — a control that has not rendered since
    /// the map was last pruned — drops nothing, which is right: the cache drops
    /// a subtree's entries in the pass that stops rendering it.
    ///
    /// The descendants go too unless the control is a ``FocusDrawnOnlyAtItself``,
    /// whose focus shows only in what it draws itself.
    private func invalidateCachedRender(of focusID: String?) {
        guard let focusID, let known = focusIdentities[focusID] else { return }
        renderCacheHandle?.cache?.clearAffected(by: known.identity, includingDescendants: known.drawnBelow)
    }

    /// Unregisters a focusable element from all sections.
    ///
    /// A focused element is told it lost the focus on its way out — the same
    /// promise `relinquishFocus()` and the end-of-pass drops make, and the
    /// one ``Focusable/onFocusLost()`` is documented on: whatever the focus
    /// began (an edit to commit, a dropdown to close, a caret to stop) has to
    /// end with it.
    ///
    /// - Parameter element: The element to unregister.
    public func unregister(_ element: Focusable) {
        // Told BEFORE it leaves the ring, not after: `notifyFocusLost()` finds
        // the element by searching the sections, so removing it first would
        // leave only the `previousSections` fallback — empty outside a render
        // pass, which is exactly when an app calls this.
        let wasFocused = focusedID == element.focusID
        if wasFocused { notifyFocusLost() }
        // Chosen while the element is still in the ring, because the ring is what
        // says where it WAS. Choosing afterwards, with the focus already cleared,
        // could only ever start from the top: the comment below always promised
        // "the next available", and the walk it called fell back to the first.
        let successor = wasFocused ? recoveryTarget(after: element.focusID) : nil

        for section in sections {
            section.unregister(element)
        }
        invalidateFocusedCache()

        if wasFocused {
            focusedID = nil
            if let successor {
                // A handoff may name a control in another section.
                activeSectionID = successor.sectionID
                focusRecovered(successor)
            } else {
                // Nothing left to focus. A focus that just went nil is as
                // invisible as one that moved — the frame on screen still draws
                // the departed element's indicator — so this case owes the
                // repaint itself.
                onFocusChange?()
            }
        }
    }

    /// Clears all sections and focusable elements, including selection state.
    ///
    /// This is a hard reset. For per-frame clearing that preserves the active
    /// section and focused element, use `beginRenderPass()` instead.
    ///
    /// The focused element is told it lost the focus on its way out — the same
    /// promise ``unregister(_:)``, `relinquishFocus()` and the end-of-pass
    /// drops make, and the one ``Focusable/onFocusLost()`` is documented on.
    /// `App.cleanup` clears the manager at quit, so this is where a focused
    /// text field's uncommitted edit gets committed.
    public func clear() {
        // Before the ring goes and before `focusedID` does — `notifyFocusLost()`
        // needs both to find its element. Same two-part ordering as
        // `unregister` above, for the reason spelled out there. `App.cleanup`
        // clears the manager one step ahead of the `StorageDefaults.backend`
        // `.synchronize()` that flushes late writes, and a focused field's
        // commit is one of those.
        notifyFocusLost()
        clearWithoutNotifying()
    }

    /// ``clear()`` without its first step: the focused element is NOT told it
    /// lost the focus, so no view's code runs.
    ///
    /// For a manager let go of together with the views it holds, where telling
    /// one of them its focus ended would run that view's callbacks after the
    /// fact for nothing — not for an app at quit, whose focused field still
    /// owes its commit (that is ``clear()``).
    package func clearWithoutNotifying() {
        sections.removeAll()
        sectionsByID.removeAll(keepingCapacity: true)
        invalidateFocusedCache()
        activeSectionID = nil
        focusedID = nil
        resignedSectionID = nil
        sectionFocusMemory.removeAll()
        sectionRevertTarget.removeAll()
        modalSectionIDs.removeAll()
        sectionPresenters.removeAll()
        enclosingSections.removeAll()
        previousSectionPresenters.removeAll()
        presentedContentStack.removeAll()
        menuSectionIDs.removeAll()
        previousMenuSectionIDs.removeAll()
        optionalFocusSectionIDs.removeAll()
        passiveSectionIDs.removeAll()
        focusBindings.removeAll()
        focusDefaultValues.removeAll()
        appliedDefaultFocus.removeAll()
        defaultFocusHolds = ([], [:])
        focusHandoffs.removeAll()
        // After `focusedID` went, not before: clearing the focus drops the
        // cached renders of the control that held it, and it needs this map to
        // find them.
        focusIdentities.removeAll()
    }

    /// Focuses a specific element.
    ///
    /// An explicit focus supersedes any pending focus intent — without this,
    /// a click would be yanked to the pending target a frame later when the
    /// routed-to row registers.
    ///
    /// - Parameter element: The element to focus.
    public func focus(_ element: Focusable) {
        pendingFocusID = nil
        // Asked for, so held — even where it lands on the control the manager
        // had chosen by itself (a click on it), which the early return in
        // `focusPreservingPendingIntent` leaves `focusedID`'s `didSet` no
        // chance to see.
        focusScopes.autoFocusedID = nil
        focusPreservingPendingIntent(element)
    }

    /// ``focus(_:)`` for the framework's *automatic* focus moves (auto-focus
    /// of a section's first element, the pending-intent resolver itself) —
    /// moves that must not supersede a live pending intent.
    ///
    /// `automatically`: the manager chose the element by itself, so its focus
    /// does not count as held until something happens to it — see
    /// ``FocusScopeRegistry/autoFocusedID``.
    func focusPreservingPendingIntent(_ element: Focusable, automatically: Bool = false) {
        guard element.canBeFocused else { return }

        // Focusing the already-focused element is a no-op: a click inside a
        // focused control must not fire a spurious lost/received lifecycle —
        // that would tear down the control's transient state (an open
        // suggestions menu, editing-session callbacks) mid-interaction.
        guard focusedID != element.focusID else { return }

        notifyFocusLost()

        focusedID = element.focusID
        if automatically { focusScopes.autoFocusedID = focusedID }
        element.onFocusReceived()
        // The deferred arrival, if this IS it: announced here, so it must not be
        // announced again by ``endRenderPass()`` — and, more to the point, the
        // element now has a live session, so the suppression in
        // ``notifyFocusLost()`` must stop applying to it. Keying that suppression
        // on the id alone is only sound while nothing announces the id behind the
        // flag's back; this is the line that keeps it sound rather than arguing it.
        if pendingRestoreNotificationID == element.focusID {
            pendingRestoreNotificationID = nil
        }
        onFocusChange?()
    }

    // Owner's ruling NR-CLICKFOCUS (a), 2026-11-30.
    /// Focuses the `Button` a click pressed, by ID, as ``focus(id:)`` does,
    /// remembering where the focus was before it (``clickFocusOrigin``).
    ///
    /// A screen the click pushes, or a surface it presents (a sheet, a
    /// full-screen cover, a popover, an alert), gives the focus back there when
    /// it goes, not to the button: the user did not move the focus, the
    /// pointer pressed a button on the way to the screen. A key reaching the
    /// button first, or the
    /// focus leaving it, forgets the origin, so a push the keyboard activates
    /// still comes back to the control that activated it.
    ///
    /// - Parameter id: The focus ID of the button clicked.
    package func focusForClick(id: String) {
        let sectionBefore = activeSectionID
        let focusedBefore = focusedID
        focus(id: id)
        guard focusedID == id, focusedBefore != id else { return }
        clickFocusOrigin = ClickFocusOrigin(clickedID: id, sectionID: sectionBefore, focusedID: focusedBefore)
    }

    /// Focuses an element by ID (searches all sections).
    ///
    /// A target that is not registered — off the window of a lazy container,
    /// most likely — becomes a durable pending intent (``pendingFocusID``)
    /// rather than a silent no-op: the next render routes to it (default,
    /// path-derived IDs), renders it so it registers, and focuses it. An ID
    /// that matches nothing expires after a couple of passes — unless the
    /// caller keeps re-stating it.
    ///
    /// - Parameter id: The focus ID of the element to focus.
    public func focus(id: String) {
        let previousPending = pendingFocusID
        pendingFocusID = nil
        for section in sections {
            if let element = section.focusables.first(where: { $0.focusID == id && $0.canBeFocused }) {
                // Also activate the section containing this element
                if activeSectionID != section.id {
                    activeSectionID = section.id
                }
                focus(element)
                return
            }
        }
        pendingFocusID = id
        pendingFocusPassesRemaining = Self.pendingFocusPassBudget
        // Announced only when the intent is NEW — not on every miss. The
        // repaint a miss asks for is the routing render that will register the
        // target, and re-stating an intent the manager already holds asks for
        // nothing the last one did not. That matters for a caller that
        // re-states its intent every pass (a `.userInitiated` default did,
        // until O-13): bound to a control that can never take the focus
        // (`.disabled(true)`, or `.hidden()`, which registers the `@FocusState`
        // binding but no focusable behind it), an unconditional notify here is
        // a repaint request per frame forever — the same runaway
        // `endRenderPass`'s own guarded notify exists to avoid, and it also
        // re-zeroes the focus pulse's clock so the ring never breathes.
        if previousPending != id { onFocusChange?() }
    }

    /// Clears focus entirely, firing the current element's `onFocusLost`.
    /// Used by `@FocusState`'s setter when a binding is set to its empty value,
    /// and by search dismissal when a restored result list renders next frame.
    package func relinquishFocus() {
        guard focusedID != nil else { return }
        notifyFocusLost()
        focusedID = nil
        onFocusChange?()
    }

    // MARK: - @FocusState bindings

    /// Records that a `.focused(_:equals:)` control (identified by its store's
    /// stable id and the bound `value`) renders with `focusID`. Rebuilt each
    /// frame as the modifiers render, but retained on the manager so a
    /// `@FocusState` read BEFORE those modifiers re-register this frame still
    /// resolves against last frame's mapping. Stamped with the current render
    /// generation for ``pruneFocusRegistry()``.
    func registerFocusBinding(store: String, value: AnyHashable, focusID: String) {
        focusBindings[store, default: [:]][value, default: FocusBinding()]
            .register(focusID: focusID, generation: focusRenderGeneration)
        if let pending = pendingFocusValues[store], pending.value == value {
            pendingFocusValues[store] = nil
            focus(id: focusID)
        }
    }

    /// Moves focus to the next element within the active section.
    ///
    /// Arrow-key navigation: does **not** wrap at the boundary.
    public func focusNextInSection() {
        moveFocusInSection(direction: .forward, wrap: false)
    }

    /// Moves focus to the previous element within the active section.
    ///
    /// Arrow-key navigation: does **not** wrap at the boundary.
    public func focusPreviousInSection() {
        moveFocusInSection(direction: .backward, wrap: false)
    }

    /// Returns whether the given element is currently focused.
    ///
    /// - Parameter element: The element to check.
    /// - Returns: True if the element is focused.
    public func isFocused(_ element: Focusable) -> Bool {
        focusedID == element.focusID
    }

    /// Returns whether an element with the given ID is currently focused.
    ///
    /// - Parameter id: The focus ID to check.
    /// - Returns: True if the element is focused.
    public func isFocused(id: String) -> Bool {
        focusedID == id
    }

    /// Returns whether the given section is currently active.
    ///
    /// - Parameter sectionID: The section identifier to check.
    /// - Returns: True if the section is active.
    public func isActiveSection(_ sectionID: String) -> Bool {
        activeSectionID == sectionID
    }

    /// Dispatches a key event through the focus system.
    ///
    /// Navigation model:
    /// - **Tab / Shift+Tab**: Steps through the active section, then on to the
    ///   next or previous one (or round a single section).
    /// - **Up / Down arrows**: Cycles between focusable elements within the active section.
    /// - **Enter / Space**: Dispatched to the focused element for activation.
    /// - **Other keys**: Dispatched to the focused element.
    ///
    /// This is one layer of the key chain, the focus system's, not the chain
    /// itself: the app's input handler calls it partway down, after the
    /// layers above have declined the key. So a key dispatched here reaches
    /// the focused control and moves the focus as a typed key would, and
    /// nothing else a typed key reaches: no `onKeyPress` handler, status-bar
    /// item, `.keyboardShortcut` or default binding sees it, and none of them
    /// gets a turn before the focused control. Calling the whole chain from
    /// here would also call it again from inside itself. To send a key down
    /// the whole chain, post it with ``EnvironmentValues/postKeyEvent``; in a
    /// test, `TestApp.press(_:)` delivers a key as the terminal would.
    ///
    /// - Parameter event: The key event to dispatch.
    /// - Returns: True if the event was handled.
    @discardableResult
    @MainActor
    public func dispatchKeyEvent(_ event: KeyEvent) -> Bool {
        dispatchKeyEvent(event, commands: nil)
    }

    /// Offers `event` to the focused control alone, ahead of its turn, and
    /// answers whether it took it.
    ///
    /// For a view key handler that binds a chord a control may also bind —
    /// `.refreshable`'s ⌃R against a list's row pick-up — and must let the
    /// control have it first, as the view nearest the focus answers first.
    /// Never while a text input holds the focus: that was offered every key
    /// before any view handler was asked.
    @MainActor
    package func offerToFocusedControl(_ event: KeyEvent) -> Bool {
        guard !hasTextInputFocus, let focused = currentFocused else { return false }
        return offer(event, to: focused)
    }

    /// Offers `event` to `focused`, with the bookkeeping a key reaching the
    /// focused control carries whether or not it takes it.
    @MainActor
    private func offer(_ event: KeyEvent, to focused: any Focusable) -> Bool {
        // Offered, whether or not it takes it: input reached the focused
        // control, so its focus counts as held from here (B35).
        noteInputToFocusedControl()
        // And it is the keyboard's now: what the key opens comes back to it.
        clickFocusOrigin = nil
        // A chord the control does not bind never reaches it, to be taken for
        // the plain key (MODKEY-1).
        guard focused.isOffered(event), focused.handleKeyEvent(event) else { return false }
        // Bump the interaction generation so any surrounding ScrollView
        // re-renders this frame and snaps the viewport back to the focused
        // control (Phase 2 of "follow the focused control").
        focusedInteractionGeneration &+= 1
        return true
    }

    // Owner's ruling O-11 (a), 2026-11-21: any modifier, Shift included.
    /// Dispatches a key event through the focus system, offering it to
    /// `commands` between the focused element and the focus system's own use
    /// of the key.
    ///
    /// SwiftUI's move, exit and delete commands go there: after the focused
    /// control lets the key go, but before this manager spends an arrow on
    /// moving the focus — a TUI affordance macOS does not have, which would
    /// otherwise leave `onMoveCommand` nothing to hear.
    ///
    /// An arrow the focused control and `commands` left goes to the app's
    /// keyboard shortcut on it, when `appShortcutClaims` says there is one,
    /// rather than to moving the focus: this then answers `false`, and the
    /// caller's shortcut layer fires it. Bare or with any modifier, Shift
    /// included. SwiftUI has no
    /// arrow focus fallback for a shortcut to lose the key to, so a
    /// `.keyboardShortcut(.rightArrow)` must not lose it here either. Tab,
    /// ⇧⇥, ⌃⇥, F7 and ⇧F7 the same: they move the focus unless the app binds
    /// them itself, and then the app's shortcut runs. And Page Up, Page Down,
    /// Home and End, which scroll the page around the focus unless the app
    /// binds them.
    ///
    /// A key held with a command modifier (`KeyEvent.holdsCommandModifier`)
    /// reaches the focused control only where the control takes that chord
    /// (``CommandChordScreening``), and `commands`, and nothing else but ⌃⇥
    /// and ⌃⇧⇥, which move the focus as Tab and ⇧⇥ do. No other chord moves
    /// the focus or scrolls a page. And not even the control where
    /// `appShortcutClaims` says the app has a shortcut on the chord: one of
    /// TUI's controls gives it up (a list's ⌃S sort to the app's ⌘S), and
    /// the caller's shortcut layer fires it.
    ///
    /// - Parameters:
    ///   - event: The key event to dispatch.
    ///   - commands: Offered the key when the focused element declines it;
    ///     answers whether it took it.
    ///   - appShortcutClaims: Whether an app's keyboard shortcut is
    ///     registered on a key the focus system would otherwise use: a chord
    ///     the focused control takes, an arrow, Tab or F7 the focus would
    ///     move with, or a paging key the page would scroll with.
    /// - Returns: True if the event was handled.
    @discardableResult
    @MainActor
    package func dispatchKeyEvent(
        _ event: KeyEvent, commands: ((KeyEvent) -> Bool)?, appShortcutClaims: ((KeyEvent) -> Bool)? = nil
    ) -> Bool {
        // Dispatch to focused element first — let it handle keys like Up/Down/Left/Right.
        // If element consumes the event, stop here.
        if let focused = currentFocused {
            debugFocusLog("""
                dispatchKeyEvent \(event.key)
                  focusedID: \(focusedID ?? "nil")
                  activeSection: \(activeSectionID ?? "nil")
                  sections: \(debugSectionsSummary())
                  currentFocused.focusID: \(focused.focusID)
                """)
            if !focused.givesWay(event, to: appShortcutClaims),
                scrollsPageFirst(event, focused, appShortcutClaims) || offer(event, to: focused)
            {
                return true
            }
        } else {
            debugFocusLog("""
                dispatchKeyEvent \(event.key)
                  focusedID: \(focusedID ?? "nil")
                  activeSection: \(activeSectionID ?? "nil")
                  sections: \(debugSectionsSummary())
                  currentFocused: nil
                """)
        }

        if let commands, commands(event) { return true }

        // Tab navigation: cycle sections (or elements within single section).
        // ⌃⇥ and ⌃⇧⇥ too, the one chord the focus system claims: on macOS they
        // move the focus as Tab does, and out of a view that keeps Tab, a text
        // editor among them (coordinator's MODKEY-1 follow-up, 2026-12-12).
        // F7 and ⇧F7 too, wherever the focused view keeps Tab for itself: an
        // editor that indents, a view with an `onKeyPress` for Tab (owner's
        // ruling Q1215-A, 2026-12-15). The status bar names F7 while one does
        // (`StatusBarState.tabIsClaimed`).
        if event.key == .tab || (event.key == .f7 && !event.ctrl), !event.alt, !event.command {
            // An app that binds Tab, ⇧⇥, ⌃⇥, F7 or ⇧F7 itself keeps it, as one
            // that binds an arrow does below: the app's own use of a key comes
            // before TUI's (owner, 2026-12-15, Q1215-TABKEY: "app shortcuts
            // win over built-in ones, in general"). Declined here, the caller
            // fires the shortcut; where Tab is the app's, F7 still moves on.
            if let appShortcutClaims, appShortcutClaims(event) { return false }
            if event.shift {
                focusPrevious()
            } else {
                focusNext()
            }
            return true
        }

        // What follows is the focus system's own use of the plain keys, which
        // a key held with a command modifier never has (MODKEY-1): ⌥↓ does not
        // move the focus, nor ⌃Page Down scroll.
        guard !event.holdsCommandModifier else { return false }

        // A Page Up/Down or Home/End the focused element didn't consume scrolls
        // the enclosing scroll container — so the page scrolls even while a
        // non-scrollable control (e.g. a Button) inside a ScrollView holds focus,
        // and even when nothing is focused at all. (Plain Up/Down remain focus
        // navigation, handled below.) Not a key the app bound a shortcut to,
        // as an arrow below is not (Q1215-TABKEY): declined here, the caller
        // fires it.
        switch event.key {
        case .pageUp, .pageDown, .home, .end:
            if let appShortcutClaims, appShortcutClaims(event) { return false }
            if scrollActiveSection(for: event.key) {
                // Deliberately NOT bumping `focusedInteractionGeneration` here.
                //
                // That counter means "the focused control just consumed a key,
                // so scroll it back into view". This branch is the opposite
                // case: the focused control did NOT consume the key, and we
                // scrolled the container on its behalf — the whole point is to
                // move AWAY from it. Bumping made the reveal snap the viewport
                // straight back to the focused control on the same frame, so
                // Page Up/Down/Home/End read as completely dead whenever a
                // non-scrollable control (a Button, a text field) held focus
                // inside a scrollable. The scroll was happening and being undone
                // before it was ever drawn.
                return true
            }
        default:
            break
        }

        // An arrow the app bound a shortcut to is the shortcut's, ahead of the
        // focus moves below (O-11 (a)): declined here, the caller fires it.
        switch event.key {
        case .up, .down, .left, .right:
            if let appShortcutClaims, appShortcutClaims(event) { return false }
        default:
            break
        }

        // ⇧← and ⇧→ scroll the scroll view around the focus, as the paging keys
        // do. Left and Right move between COLUMNS where the active section is one —
        // see `moveBetweenColumns(for:)`. Content that uses them had the key first.
        if let handled = scrollActiveSectionSideways(for: event) ? true : moveBetweenColumns(for: event) { return handled }

        // Arrow keys: navigate within the active section (fallback if element
        // didn't handle) — see `moveFocus(byArrow:)`.
        return moveFocus(byArrow: event.key)
    }
}

// MARK: - Internal API

extension FocusManager {
    /// Registers a focus section.
    ///
    /// If a section with the same ID already exists, it is reused (not duplicated).
    /// The first registered section becomes the active section automatically.
    ///
    /// - Parameters:
    ///   - id: The unique section identifier.
    ///   - enclosing: The section it is drawn inside, for one that is part of
    ///     the page round it.
    package func registerSection(id: String, inside enclosing: String? = nil) {
        if let enclosing, enclosing != id { enclosingSections[id] = enclosing }
        guard sectionsByID[id] == nil else { return }
        if let presenter = presentedContentStack.last, presenter != id { sectionPresenters[id] = presenter }
        let section = FocusSection(id: id, seed: lastWalkSeeds[id])
        sections.append(section)
        sectionsByID[id] = section
        panes.noteSection(id)

        // Auto-activate first section — never a passive one.
        if activeSectionID == nil, !passiveSectionIDs.contains(id) {
            activeSectionID = id
        }
    }

    /// Marks a section as belonging to a presented modal / alert (an
    /// input-grabbing surface). Called by the presentation modifiers each render
    /// — the set is cleared in `beginRenderPass`, so an unmarked (dismissed)
    /// modal's section naturally stops grabbing input. See ``activeSectionIsModal``.
    package func markSectionModal(id: String) {
        modalSectionIDs.insert(id)
    }

    /// Marks `id` as a section a menu is open in: it holds the keyboard and
    /// leaves the focus, for the focused values, on the control focused where
    /// the menu was opened (``focusedValuesIdentity``). Called by the menu's
    /// presenter each render, like ``markSectionModal(id:)``.
    package func markSectionMenu(id: String) {
        menuSectionIDs.insert(id)
    }

    /// Notes that the focused control has changed in a way an enclosing
    /// `ScrollView` should follow, with no key having been pressed.
    ///
    /// Key handling bumps this itself, so the keyboard half of every control
    /// already gets the follow. A control the POINTER is changing — a view
    /// being dragged bigger by its corner — has no key to be bumped by, and
    /// without this it can grow straight off the bottom of the viewport it sits
    /// in, taking the edge under the cursor with it.
    func noteFocusedInteraction() {
        focusedInteractionGeneration &+= 1
    }

    /// Records which device drove the event now being dispatched. Called by the
    /// app's event funnel, before the event reaches any handler.
    package func noteInputSource(_ source: InputSource) {
        _lastInputSource = source
        if case .keyboard = source { keyGeneration &+= 1 }
    }

    /// Declares that `id` may rest with nothing focused — see
    /// ``optionalFocusSectionIDs``. Re-mark it every render while it applies.
    func markSectionFocusOptional(id: String) {
        optionalFocusSectionIDs.insert(id)
    }

    /// Activates the next section (wrapping around).
    ///
    /// When switching sections, the first focusable element in the new
    /// section receives focus automatically.
    func activateNextSection() {
        cycleSection(direction: .forward)
    }

    /// Activates the previous section (wrapping around).
    ///
    /// When switching sections, the first focusable element in the new
    /// section receives focus automatically.
    func activatePreviousSection() {
        cycleSection(direction: .backward)
    }

    /// Activates a specific section by ID.
    ///
    /// If the section was not previously active, focus moves to the section's
    /// first focusable element. If the section is *already* the active one,
    /// the current `focusedID` is preserved across re-renders — overlay
    /// surfaces (`ModalPresentationModifier`, an open `Picker` drop-down)
    /// call `registerSection` + `activatePresentedSection(id:)` on every
    /// frame — which lands here unless a surface presented ON TOP of theirs
    /// holds the active section — and
    /// `beginRenderPass` has already cleared the section's focusables by
    /// the time activateSection runs. Resetting focus here would snap the
    /// user's focus back to the first child of the (still-empty) section.
    /// `endRenderPass` validates the stale `focusedID` once the section
    /// has been re-populated, so it is safe to defer the choice.
    ///
    /// - Parameters:
    ///   - id: The section identifier to activate.
    ///   - focusBoundary: When non-`nil`, focus lands on the section's boundary
    ///     element for a directional move — its first focusable for `.forward`,
    ///     its last for `.backward` — rather than on its remembered element.
    ///     Tab / Shift+Tab section cycling passes this so the ring keeps
    ///     advancing; modal presentation leaves it `nil` to resume where the
    ///     user left off.
    ///   - revertsClickFocus: Whether the section returns the focus to where
    ///     it was before a click on a `Button` moved it to the button, while it
    ///     is still there (``focusForClick(id:)``): a pushed screen's and a
    ///     presented surface's, which the click opened. `false` by default,
    ///     for Tab cycling and a split view's columns.
    package func activateSection(id: String, focusBoundary: FocusDirection? = nil, revertsClickFocus: Bool = false) {
        guard sectionsByID[id] != nil else { return }

        // Re-activating the section we're already on is a no-op: leave
        // `focusedID` alone and let `endRenderPass` validate it once the
        // section's focusables have been re-registered during this render.
        if activeSectionID == id {
            return
        }
        noteResizeDrop(leavingFor: id)

        // Remember the section we're leaving so returning to it restores focus,
        // and record it as the revert target for `deactivateSection(id:)`.
        rememberFocusForActiveSection()
        var leaving = activeSectionID
        // A click put the focus on the button that opened this: going back
        // returns it to where it was before the click (owner ruling
        // NR-CLICKFOCUS (a), 2026-11-30). Where the click crossed sections,
        // the button's own still remembers the button, for a return to it.
        if revertsClickFocus, focusBoundary == nil, let origin = clickFocusOrigin, origin.clickedID == focusedID,
            let section = origin.sectionID
        {
            sectionFocusMemory[section] = origin.focusedID
            leaving = section
        }
        // Not when coming back to a presentation from a section drawn inside
        // it (Tab round a sheet's split view): the presentation reverts to
        // where the focus was before it was presented, and a section of its
        // own content, gone once it is dismissed, would strand the focus.
        if let leaving, !isDrawn(leaving, inside: id) {
            recordActivation(of: id, over: leaving)
        }

        // Notify current focused element
        notifyFocusLost()

        activeSectionID = id
        focusedID = nil

        // Enter at the directional boundary when cycling with Tab / Shift+Tab;
        // otherwise restore the section's remembered focus.
        if let focusBoundary {
            focusBoundaryOfActiveSection(direction: focusBoundary)
        } else {
            restoreFocusForActiveSection()
        }

        onFocusChange?()
    }

    /// Deactivates `id` if it is the active section, reverting to the section it
    /// was activated over (or the default), and restoring that section's
    /// remembered focus.
    ///
    /// Called when a transient overlay (a modal) is dismissed. The focus is set
    /// *directly* from memory — the reverted-to section's elements may not be
    /// re-registered until later in this render pass, and setting `focusedID`
    /// non-nil now both targets the right element and stops the first
    /// re-registered element from grabbing focus (see `register(_:inSection:)`).
    /// `endRenderPass` validates the result once registration completes.
    public func deactivateSection(id: String) {
        // Or a section drawn inside it: a presentation dismissed with the focus
        // in a `.focusSection` of its content gives the focus back all the same.
        guard wouldDeactivateSection(id: id) else { return }
        // What was presented inside it goes with it.
        closePresentations(inside: id)
        rememberFocusForActiveSection()
        // The modal's control loses focus here as surely as the page's control
        // did when the modal opened (`activateSection` notifies) — and it must
        // hear so, or whatever its focus began (an editing session, a latch)
        // never ends. It is found through LAST frame's ring: this runs
        // mid-pass, after the sections cleared, and a dismissed modal never
        // re-registers.
        notifyFocusLost()
        let target = sectionRevertTarget[id] ?? Self.defaultSectionID
        sectionRevertTarget[id] = nil
        activeSectionID = target
        focusedID = sectionFocusMemory[target]
        // The restored control cannot be notified yet — it may not re-register
        // until later this pass — so the arrival is deferred to `endRenderPass`.
        pendingRestoreNotificationID = focusedID
        onFocusChange?()
    }

    /// Moves the focus to `place` — where it rested in a window coming back to
    /// the front, which was not drawn while another was — or, for a window
    /// that has never had it, into `section`, on its first element.
    ///
    /// Set directly, as ``deactivateSection(id:)`` sets the section it reverts
    /// to: the window's elements register later this pass, and `endRenderPass`
    /// validates the result once they have. The element losing the focus is
    /// told, as one is when a modal opens over it; the one gaining it is told
    /// at the end of the pass.
    ///
    /// - Parameters:
    ///   - place: Where the focus rested in the window, or `nil` for a window
    ///     the focus has never been in.
    ///   - section: The section the window's content registers in.
    package func move(to place: Place?, enteringSection section: String) {
        rememberFocusForActiveSection()
        notifyFocusLost()
        if let place { restorePlace(place) }
        activeSectionID = place?.sectionID ?? section
        focusedID = place?.focusedID
        pendingRestoreNotificationID = focusedID
        onFocusChange?()
    }

    /// Saves the active section's currently focused element so it can be
    /// restored when that section is next activated.
    private func rememberFocusForActiveSection() {
        if let active = activeSectionID, let focused = focusedID {
            sectionFocusMemory[active] = focused
            sweepSectionTablesIfGrown()
        }
    }

    /// Focuses the active section's remembered element if it is still present
    /// and focusable; otherwise focuses the section's first focusable element.
    private func restoreFocusForActiveSection() {
        guard let section = activeSection else { return }
        if let saved = sectionFocusMemory[section.id],
            let element = section.focusables.first(where: { $0.focusID == saved && $0.canBeFocused })
        {
            focusPreservingPendingIntent(element)
        } else if let firstFocusable = section.focusables.first(where: { $0.canBeFocused }) {
            focusPreservingPendingIntent(firstFocusable)
        }
    }

    /// Focuses the active section's boundary element for a directional move:
    /// the first focusable when moving `.forward`, the last when moving
    /// `.backward`.
    ///
    /// Used when Tab / Shift+Tab crosses a section boundary, so the new section
    /// is entered at its edge rather than at whatever element was remembered
    /// from a previous visit — otherwise the ring collapses into a two-element
    /// oscillation between adjacent sections' remembered elements.
    private func focusBoundaryOfActiveSection(direction: FocusDirection) {
        guard let section = activeSection else { return }
        let available = section.focusables.filter { $0.canBeFocused }
        guard let boundary = direction == .forward ? available.first : available.last else { return }
        focusedID = boundary.focusID
        boundary.onFocusReceived()
    }

    /// Prepares the focus manager for a new render pass.
    ///
    /// Clears all sections and focusable elements so they can be re-registered
    /// from the current view tree. The active section ID and focused element ID
    /// are **preserved** — if they still exist after the render pass, focus
    /// continues seamlessly. If they don't, the first available element is
    /// auto-focused.
    ///
    /// Call this at the start of each render pass instead of ``clear()``.
    package func beginRenderPass() {
        // Last frame's ring, kept for one frame so a LOSS can still reach its
        // element. Focus-lost moments routinely involve an element this frame
        // never registers: a modal's control at dismissal (`deactivateSection`
        // runs mid-pass, after this clear and before anything re-registers),
        // or a focused element that left the tree. The handler objects persist
        // in StateStorage regardless — this only preserves reachability.
        previousSections = sections
        // Last frame's modal marks, likewise, before `beginSceneRender` clears
        // them: see ``previousModalSectionIDs``.
        previousModalSectionIDs = modalSectionIDs
        previousSectionPresenters = sectionPresenters
        previousMenuSectionIDs = menuSectionIDs
        previousPresentationDismissals = presentationDismissals
        panes.beginFrame()
        beginSceneRender()
        // A new generation so this pass's @FocusState registrations can be told
        // apart from prior ones (see `pruneFocusRegistry`). The registry itself
        // is NOT cleared here — a body-top read must resolve against last frame's
        // mapping before this frame's `.focused` modifiers re-register.
        focusRenderGeneration &+= 1
        // activeSectionID and focusedID are intentionally preserved.
        // They will be validated after the render pass re-registers sections.
    }

    /// Drops the CURRENT frame's ring so one walk of the view tree rebuilds it
    /// from scratch.
    ///
    /// A render pass may walk the tree more than once (the app header's
    /// height-discovery and correction re-renders — see
    /// `RenderLoop.beginSceneRender()`), and only the last walk is drawn.
    /// Registration merely de-duplicates by focusID, so without this the Tab
    /// ring of a corrected frame was the UNION of both walks, ordered by the
    /// walk that was thrown away — a walk laid out at a different content
    /// height, whose windowed lists and height-dependent branches can register
    /// focusables the drawn frame does not contain.
    ///
    /// Narrower than ``beginRenderPass()`` by exactly the state that belongs to
    /// the frame rather than the walk: `previousSections` (last frame's ring,
    /// kept so a focus LOSS can still reach its element), `focusRenderGeneration`,
    /// `activeSectionID` and `focusedID` are all left alone.
    package func beginSceneRender() {
        lastWalkSeeds.removeAll(keepingCapacity: true)
        for section in sections {
            if let seed = section.walkSeed { lastWalkSeeds[section.id] = seed }
        }
        sections.removeAll()
        sectionsByID.removeAll(keepingCapacity: true)
        invalidateFocusedCache()
        // Modal sections are re-marked each render by the presentation modifiers;
        // clearing here means a dismissed modal (which no longer renders, so no
        // longer re-marks) stops grabbing input on the very next frame.
        modalSectionIDs.removeAll()
        sectionPresenters.removeAll()
        enclosingSections.removeAll()
        presentedContentStack.removeAll()
        menuSectionIDs.removeAll()
        presentationDismissals.removeAll()
        panes.beginWalk()
        // Re-posted each render by whatever lays the columns out, for the same reason.
        sectionGroups.removeAll()
        optionalFocusSectionIDs.removeAll()
        focusedValues.beginWalk()
        focusScopes.beginWalk()
    }

    /// Validates focus state after a render pass.
    ///
    /// If the previously active section no longer exists, the first
    /// registered section is activated. If the previously focused element
    /// no longer exists, the first focusable in the active section is focused.
    ///
    /// Every focus decision here — drop-the-dead, restore-the-remembered,
    /// resolve-the-default, focus-the-first — has to happen at the END of the
    /// pass, because only then is the set of registered elements complete. But
    /// that means the frame those decisions apply to has ALREADY been drawn:
    /// the newly focused control rendered itself as unfocused, and in a
    /// demand-driven loop nothing would ever draw it again. So any focus this
    /// pass assigns MUST announce itself, which is what schedules the repaint
    /// (``onFocusChange`` → `appState.setNeedsRender()`). Without it a page
    /// whose focus lands here — anything with no `.defaultFocus` — sits there
    /// showing no focus indicator at all until the user presses a key, and that
    /// keypress then moves focus off the element the user never saw it on.
    package func endRenderPass() {
        resizeFocus.isSettling = true
        defer { resizeFocus.isSettling = false }
        let focusOnEntry = focusedID
        let sectionOnEntry = activeSectionID
        // First, a control a resize took the focus from takes it back, if it is
        // here again and the focus has not moved since (`Scroll anchoring.md`
        // §6): before the section the focus is in now is validated, which a
        // split view's expanding hands on as its collapsed stack goes.
        returnFocusResizedAway()
        // Validate active section. If the active section vanished (e.g. a modal
        // overlay that activated its own section was dismissed), remember its
        // focus, fall back to the first section, and restore THAT section's
        // remembered focus — so the page returns to where it was, not its top.
        // A focus a frame laid out at a new size drops — with its section, or
        // alone below — is noted, to be handed back (`Scroll anchoring.md` §6).
        var droppedByResize = vanishedSectionDrop(of: focusOnEntry)
        if let activeID = activeSectionID, sectionsByID[activeID] == nil {
            closeUndrawnPresentation(id: activeID)
            rememberFocusForActiveSection()
            notifyFocusLost()
            // Revert to the section that presented the vanished modal/menu
            // before falling back to the first section that takes the keyboard.
            activeSectionID =
                revertedPresentedSection(from: activeID)
                ?? (sections.first { !passiveSectionIDs.contains($0.id) } ?? sections.first)?.id
            // Its remembered focus, handed back as `deactivateSection(id:)`
            // hands it: unannounced, for the validation below to keep, or, where
            // that control has gone — a menu's item removed the view its menu
            // hung from — to walk to its neighbour, as for any control that
            // leaves the tree. Restored on the spot, a gone control's focus fell
            // to the section's first control instead.
            focusedID = activeSectionID.flatMap { sectionFocusMemory[$0] }
            pendingRestoreNotificationID = focusedID
        }

        // Drop focus that is gone or no longer focusable. "Present but not
        // focusable" is treated like "gone": some elements register with a
        // dynamic `canBeFocused` (a ScrollView is focusable only while its
        // content overflows), and focus resting on one would silently eat key
        // events while showing no focus indicator anywhere. Either way the
        // element is told (`onFocusLost` — through last frame's ring when it
        // left the tree), so its editing session or latch ends with its focus.
        // Except when the focus being dropped is the one THIS pass handed it and
        // has not announced yet (a modal dismissal's restore): there is no
        // session to end, and `notifyFocusLost` stays silent — see
        // ``pendingRestoreNotificationID``.
        //
        // Either way it goes to its nearest neighbour in the ring: the next focusable,
        // else the previous, never round the end. That is what `unregister` promises.
        // A control that is STILL HERE but can no longer hold focus (a button that
        // just disabled itself) walks from where it stands; one that has LEFT the
        // tree walks from where it stood last frame (`recoveryTarget(after:)`). Both
        // used to fall through to the section's FIRST focusable, so a gradient
        // editor's ▶, pressed until its stop reached the end and disabled itself,
        // sent the keyboard back to the toggle at the top of the dialog.
        //
        // Not Qt's rule, which this once claimed to be: Qt's `setEnabled(false)`
        // calls `focusNextChild()`, which wraps round the chain, and then clears the
        // focus. This deliberately never wraps.
        //
        // Ahead of the neighbour, a control's `.focusHandoff(_:_:)` names where its
        // focus goes instead — followed along a chain, possibly into another
        // section, which the auto-focus below then activates.
        var recovery: RecoveryTarget?
        if let focusID = focusedID, let section = activeSection {
            let focused = section.focusables.first { $0.focusID == focusID }
            if focused == nil || focused?.canBeFocused == false {
                // New content in a window's place chooses as a window's first
                // content does, below (``chooseFocusAfresh()``).
                recovery = choosesFocusAfresh ? nil : arrangedTarget(of: focusID) ?? recoveryTarget(after: focusID)
                // The section's own drop above, if any, was the person's focus;
                // this is the one its section's memory handed on.
                droppedByResize = droppedByResize ?? (choosesFocusAfresh ? nil : resizeDrop(of: focusID, in: section.id))
                notifyFocusLost()
                self.focusedID = nil
            }
        }
        choosesFocusAfresh = false

        // `.defaultFocus` overrides the automatic first-focusable choice for the
        // INITIAL focus — applied here, after this pass's `.focused` bindings
        // have all registered (so there is no first-frame flash) and BEFORE the
        // first-focusable fallback (so the default target takes focus directly,
        // never via a transient focus on the wrong control). `register` holds
        // off auto-focusing while a default is unresolved, so `focusedID` is
        // still nil here on that first frame.
        let holdsDefault = resolvePendingDefaultFocus()

        // Then a `.prefersDefaultFocus` whose scope appeared this pass, if
        // nothing holds the focus but what the manager chose for itself.
        resolveScopeDefaults()

        // A passive section holding the keyboard with nothing focused hands it
        // to the first section that has something to focus — a page whose
        // controls arrived after the bar did.
        // So does a section left holding it with nothing to focus where the
        // focus was dropped, this pass or since: a split view's divider gone
        // with its columns' room, and back.
        if let section = idlePassiveHandBackSection() ?? owedFocusSection(focusOnEntry) { activeSectionID = section }

        // Auto-focus if, after validation and any default, nothing holds focus: the
        // dropped control's handoff target or neighbour when it had one, the first
        // focusable that takes the focus by itself otherwise (not a search field:
        // ``AutomaticFocusDeclining``), and one that declines it only where there
        // is nothing else to focus. Not in a section the app resigned the focus
        // of (``resignedSectionID``).
        // Not while a default is kept for the next pass, where its row is.
        if focusedID == nil, !holdsDefault, let section = activeSection,
            !optionalFocusSectionIDs.contains(section.id), section.id != resignedSectionID,
            let target = recovery?.element
                ?? section.focusables.first(where: { $0.canBeFocused && $0.takesAutomaticFocus })
                ?? section.focusables.first(where: { $0.canBeFocused })
        {
            if let sectionID = recovery?.sectionID { activeSectionID = sectionID }
            // The first focusable, or the untouched choice's neighbour, is the
            // manager's choice as much as `register`'s first-control focus is.
            focusPreservingPendingIntent(target, automatically: recovery?.isAutomatic ?? true)
        }

        // A restore that was assigned directly from section memory (a modal
        // dismissal, before the target could re-register) still owes its
        // element the arrival notification — deliverable only now, once
        // registration has completed. Skipped if focus has since moved on or
        // the element never materialised (validation cleared it above).
        if let restoreID = pendingRestoreNotificationID {
            pendingRestoreNotificationID = nil
            if focusedID == restoreID,
                let element = activeSection?.focusables.first(where: { $0.focusID == restoreID })
            {
                element.onFocusReceived()
            }
        }

        // A Tab that passed over a lazy stack it should have come into: taken
        // on once the walk was done, before the frame was written, by a driver
        // that settles its frame with this manager (`FrameSettling`); here for
        // one that does not, and to let go of what the last walk noted.
        resolveEdgeArrival()

        // Resume a Home/End that ran out of laid-out rows to travel through.
        // Here, because this is the moment this pass's rows have registered —
        // the same reason `.defaultFocus` resolves here.
        if let pending = pendingSubtreeJump {
            pendingSubtreeJump = nil
            if moveFocus(inSubtreeAt: pending.path, jump: pending.jump) {
                // It moved, so it may have more to travel: keep the intent for
                // the pass the scroll it just requested will produce.
                pendingSubtreeJump = pending
            }
        }

        // Drop `@FocusState` entries whose control left the tree this pass.
        pruneFocusRegistry()

        // A pending intent unresolved by this pass either just triggered its
        // routing render (give it that one) or matches nothing — bound it.
        if pendingFocusID != nil {
            pendingFocusPassesRemaining -= 1
            if pendingFocusPassesRemaining <= 0 {
                pendingFocusID = nil
            }
        }

        // Repaint the frame that was drawn before these decisions were made —
        // see the note on this method. Guarded on an actual change, or a steady
        // frame would request another one forever and the loop would never idle.
        // (The helpers above announce their own moves; this catches the paths
        // that only DROP focus, which is just as invisible.)
        //
        // A change of SECTION is one too, with or without a change of focus.
        // The window's chrome is drawn in the walk, before this: the line of
        // key hints shows the active section's items, and the bars go inert
        // while the active section is a modal's. A section that vanished hands
        // the keyboard on here, and when nothing was focused on either side of
        // the hand-over the focus test above saw no change, so the frame on
        // screen went on showing the dead section's hints.
        noteFocusResizedAway(droppedByResize)
        if focusedID != focusOnEntry || activeSectionID != sectionOnEntry { onFocusChange?() }
        noteFocusAtPassEnd(focusOnEntry)
        runAfterPresentations()

        // Last, once the focus is settled: a reader handed a value this frame
        // went on to change asks for the frame that shows the change.
        focusedValues.endPass(focusedAt: focusedValuesIdentity)
    }
}

// MARK: - Private Helpers

extension FocusManager {
    /// Notifies the currently focused element that it lost focus.
    ///
    /// Silent for a focus tenure whose ARRIVAL was never announced. This is NOT
    /// the "element has left the tree" case — that one is the `previousSections`
    /// fallback below, and it does get told. It is the window opened by
    /// ``deactivateSection(id:)``, which assigns `focusedID` straight from
    /// section memory at a moment its element cannot possibly be registered yet
    /// and defers the `onFocusReceived` to ``endRenderPass()``. If that restore
    /// is invalidated before the deferred arrival is delivered — the remembered
    /// control came back `.disabled(true)`, so end-of-pass validation drops it —
    /// the element is right here in the ring and would be told it lost a focus
    /// it was never told it had: a second `onEditingChanged(false)` on a text
    /// field, which is where a combo box records its recents.
    fileprivate func notifyFocusLost() {
        guard let currentID = focusedID else { return }
        if currentID == pendingRestoreNotificationID {
            pendingRestoreNotificationID = nil
            return
        }
        for section in sections {
            if let current = section.focusables.first(where: { $0.focusID == currentID }) {
                current.onFocusLost()
                return
            }
        }
        // Not registered this frame — a modal's control at dismissal, or an
        // element that left the tree while focused. Last frame's ring still
        // reaches it, and its session must still end.
        for section in previousSections {
            if let current = section.focusables.first(where: { $0.focusID == currentID }) {
                current.onFocusLost()
                return
            }
        }
    }
}
