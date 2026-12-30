//  🖥️ TUI — A Terminal UI framework for Swift
//  StateStorage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Synchronization
import TUICore

// MARK: - State Storage

/// Persistent store for `@State` values, indexed by `ViewIdentity`.
///
/// `StateStorage` is the backbone of TUI's state persistence across render
/// passes. It maps each `@State` property to a stable key derived from the
/// view's structural position in the tree (`ViewIdentity`) and the property's
/// declaration order within that view.
///
/// ## Lifecycle
///
/// - **Created** by `TUIContext` (one per application).
/// - **Populated** during rendering: when `renderToBuffer` hydrates a view's
///   `@State` properties, it looks up or creates `Storage` objects here.
/// - **Pruned** at the end of each render pass: identities not seen during
///   the current frame are removed. This runs *alongside* `LifecycleManager`'s
///   own sweep, not in coordination with it — the two key on different things
///   (`ViewIdentity` here, a lifecycle token string there) and
///   `RenderLoop.endRenderPass` simply calls them in sequence. Retaining a
///   subtree here therefore does **not** retain its `.task`s or its
///   `onDisappear`.
///
/// ## Thread Safety
///
/// Not `Sendable`, so the compiler keeps the store on the main-actor render
/// path that holds it. A write to a `StateBox` takes no lock here: it hands off
/// to the box's sink, a ``RenderInvalidationSink``, which does.
@usableFromInline package final class StateStorage {

    // MARK: - State Key

    // The -220… range is SCROLL-FIT's parallel pull.
    /// A unique key for a single `@State` property on a specific view.
    ///
    /// ## The property-index namespace
    ///
    /// Indices `0...` belong to a composite view's own wrapped properties,
    /// bound by declaration order. Framework infrastructure that persists a
    /// box at the SAME identity as content it renders — a `Renderable`
    /// modifier or control that pushes no child identity — must use
    /// **negative** indices, or a wrapped composite view's first `@State`
    /// aliases the infrastructure's box: same type and the two share one
    /// value; different types and `storage(for:)` replaces the box each
    /// frame, resetting both sides to their defaults every render.
    ///
    /// Negative indices are reserved in RANGES, one per purpose, so wrappers
    /// stacked on one identity cannot collide with each other either. The
    /// allocation, in tens (a purpose grows downward within its ten):
    ///
    /// | range | owner |
    /// |---|---|
    /// | -10… | `FocusableModifier` |
    /// | -20… | `RefreshableModifier` |
    /// | -30… | `NavigationPresentationModifier` |
    /// | -40… | `_UserResizableCore` |
    /// | -50… | `_ToggleCore` |
    /// | -60… | `TaskModifier` |
    /// | -70… | `_VStackCore` (windowed lazy stacks) |
    /// | -80… | `_ListCore` (a lone row is drawn at the list's own identity) |
    /// | -100… | `ItemProviderDropModifier`: `onDrop(of:delegate:)`'s drag in progress (-100), and its own focus stop's id, for a carry and Paste (-101) |
    /// | -110… | free (was `contentTransition(_:)`'s, which now keeps nothing: its leaves keep their dissolves at identities of their own) |
    /// | -120… | `GestureAttachment` (`gesture(_:including:)` and its siblings) |
    /// | -130… | the property walk's record of an enum's case (`enumCaseIndex`) |
    /// | -140… | the property walk's record of a view holding an object (`objectHolderIndex`) |
    /// | -150… | `_ScrollIndicatorsFlashCore` (`scrollIndicatorsFlash(trigger:)`, a tracked value) |
    /// | -160… | `_InspectorHost` (`inspector(isPresented:content:)`'s toggle) |
    /// | -170… | `_SwipeActionsView` (`swipeActions(edge:allowsFullSwipe:content:)`'s revealed strip) |
    /// | -180… | `DraggableModifier` (its own focus stop's id, for Copy) |
    /// | -190… | `DropDestinationModifier` (its own focus stop's id, for Paste) |
    /// | -200… | `_printChanges()`'s record of the body it last reported on (`bodyChangeRecordIndex`) |
    /// | -210… | a scrolling view's indicator placement, kept for its render as a backdrop (`heldIndicatorPlacementIndex`) |
    /// | -220… | The parallel pull: `_HStackCore`'s pulled row (-220), `_ZStackCore`'s pulled layers (-221), `_LayoutCore`'s pulled layout (-222), `_GridCore`'s pulled grid (-223) |
    /// | -230… | `_FormLayout`: a windowed columns form's kept widths (-230, `FormColumnsWindowing.swift`), the version of what its content walk read, which its loop rows are memoised under (-231, `FormRowMemo.swift`), and a windowed grouped form's kept widths (-232, `FormGroupedWindowing.swift`) |
    /// | -240… | `_TextEditorCore`'s first frame: the layout its measures make before its handler exists (a tracked value) |
    /// | -250… | `_TimelineViewCore`: the animation entry it shows until its next wake (-250), its place among a schedule's listed dates (-251), and the entries of the app's own schedule (-252), each a tracked value |
    /// | -260… | `_ButtonCore` (a `ButtonStyle`'s body is drawn at the button's own identity) |
    /// | -270… | `AnyView`: the type of the content it draws and the state that content made (`erasedContentIndex`), one per depth in `scope` |
    /// | -280… | `_NavigationStackCore`: the box its pushed screens' `\.dismiss` runs (`navigationStackDismissIndex`) |
    /// | -290… | an inline menu's column: its scroller's position, kept while a size drops the scroller (`keptScrollPositionIndex`) |
    /// | -300… | a layout windowed as a lazy stack of its lines: where its last item asked about lies (-300), and whether its lines fit its scroll view (-301) (`LayoutLineWindowing.swift`) |
    /// | -310… | a window's root: the `EditMode` its `\.editMode` binding reads and writes (`windowEditModeIndex`) |
    ///
    /// Taking a new range: claim the next free ten here, in this table.
    /// (Leaf `Renderable` views whose slots can never share an identity with
    /// composite content keep their historical `0...` constants; anything
    /// that renders a caller-supplied `@ViewBuilder` at its own identity
    /// belongs in this table.)
    ///
    /// ## Nested properties
    ///
    /// A property inside another one the view holds — an app's
    /// `DynamicProperty`, a modifier, an enum's case — is keyed in a
    /// `scope` of its own: a code for where it is declared inside the view
    /// (`NestedScope`), with `propertyIndex` its position there. Neither
    /// depends on what the view's other fields hold, so an optional, an
    /// existential or an enum's case changing moves no other property's
    /// key. A view's own properties are in scope `0`.
    package struct StateKey: Hashable {
        /// The view's structural identity in the render tree.
        package let identity: ViewIdentity

        /// The property's declaration index within the view (0, 1, 2, ...),
        /// or a reserved NEGATIVE infrastructure index — see the
        /// property-index namespace note above. In a nested `scope`, the
        /// property's position among the values stored there.
        package let propertyIndex: Int

        /// Where inside the view a nested property is declared: `0` for the
        /// view's own properties. See "Nested properties" above.
        package let scope: UInt64

        /// Creates a new state key.
        package init(identity: ViewIdentity, propertyIndex: Int) {
            self.identity = identity
            self.propertyIndex = propertyIndex
            self.scope = 0
        }

        /// Creates the key of a property nested at `scope` inside the view.
        package init(identity: ViewIdentity, propertyIndex: Int, scope: UInt64) {
            self.identity = identity
            self.propertyIndex = propertyIndex
            self.scope = scope
        }

        /// Where the property walk records which case an enum keyed at a
        /// ``scope`` holds (``StateStorage/enumCaseRecord(at:)``). From the table
        /// above, because a view that is itself an enum keeps its record in
        /// its own scope, `0`.
        package static let enumCaseIndex = -130

        /// Where the property walk records that a view drawn holds an object
        /// in a field, at the field's scope (``HolderToken``). From the table
        /// above: kept at the view's own identity, so it lives exactly as long
        /// as the view's own state.
        package static let objectHolderIndex = -140

        /// Where `_printChanges()` keeps what a view's body was evaluated with
        /// when it last reported, to say what changed by the next
        /// (``BodyChangeReport``). From the table above: kept at the view's own
        /// identity, so it is pruned with the view's own state.
        static let bodyChangeRecordIndex = -200

        /// Where a scrolling view placed `.overContent` keeps whether it last
        /// found the focus inside it, for its render as a modal's backdrop
        /// (`HeldIndicatorPlacement`, in TUIFoundation). From the table above:
        /// kept at the view's own identity, beside its content's `@State`.
        package static let heldIndicatorPlacementIndex = -210

        /// Where an `AnyView` keeps the record of the content it draws — its
        /// erased type, and the keys of the state that content made
        /// (``ErasedContentRecord``) — in the `scope` of its depth, so two
        /// `AnyView`s nested at one identity keep one each. From the table
        /// above: kept at the `AnyView`'s identity, beside its content's own
        /// state, and pruned with it.
        static let erasedContentIndex = -270

        /// Where a `NavigationStack` keeps the box its pushed screens'
        /// `\.dismiss` runs (`DismissAction.forPresentation`, in TUIFoundation), so
        /// the action is the same value every frame. From the table above: the
        /// stack's core shares its identity with the stack, whose `@State` has
        /// the indices from `0`.
        package static let navigationStackDismissIndex = -280

        /// Where an inline menu keeps the position of the scroller it draws
        /// only while it is short of room for its rows, across the sizes that
        /// drop it (`ScrollPositionKeeper`, in TUIFoundation). From the table
        /// above: kept at the menu's own identity, where its rows draw, and
        /// never below it, where the scroller's own state is dropped.
        package static let keptScrollPositionIndex = -290

        /// Where a window keeps the edit mode it supplies as `\.editMode`
        /// (`ScenePresenter`, in TUIApp). From the table above: kept at the
        /// window's root identity, where its scene's content draws.
        package static let windowEditModeIndex = -310

        /// The fields folded into one word before `Hasher` sees any — see
        /// ``HashFold/mix(_:_:)``, and ``RenderCache/MeasureKey`` for why a
        /// process-local cache key does not need SipHash per field. `scope`
        /// is XORed into the index's word rather than mixed in after it: a
        /// view's own keys, scope `0`, fold as they did before scopes, and
        /// the equality that follows a hash match tells keys apart.
        package func hash(into hasher: inout Hasher) {
            let folded = HashFold.mix(
                HashFold.mix(HashFold.seed, UInt64(bitPattern: Int64(identity.structuralHash))),
                UInt64(bitPattern: Int64(propertyIndex)) ^ scope)
            hasher.combine(HashFold.finalize(folded))
        }
    }

    // MARK: - Storage

    /// All persisted state values, keyed by view identity + property index.
    var values: [StateKey: AnyObject] = [:]

    /// Tracked values for `onChange(of:)`, keyed by view identity + property index.
    ///
    /// Unlike `values` (which stores `StateBox` objects that trigger re-renders),
    /// tracked values are plain values used only for change detection. Writing to
    /// them does not trigger a re-render.
    private(set) var trackedValues: [StateKey: Any] = [:]

    /// Per-identity counters for `onChange(of:)` index assignment.
    ///
    /// Reset at the start of each render pass. Each `OnChangeModifier` claims the
    /// next index for its identity, ensuring chained `.onChange(of:)` modifiers at
    /// the same identity get unique keys.
    private var onChangeCounters: [ViewIdentity: Int] = [:]

    /// Identities seen during the current render pass (for garbage collection).
    /// What the last ``endRenderPass()`` pruned the values by, so a pass that
    /// changed none of it skips the walk (``PruneWitness``, as the render
    /// cache's prune does). Internal for the objects' extension, which stores.
    var pruneWitness = PruneWitness()

    /// How many prunes ran and how many walked the values (``PruneCounts``).
    package var pruneCounts: PruneCounts { pruneWitness.counts }

    /// How many sweeps dropped the state of branches conditionals left, and
    /// what they visited (``BranchDropCounts``). Kept across ``reset()``.
    package internal(set) var branchDropCounts = BranchDropCounts()

    /// The branches conditionals left in this walk, whose state goes in one
    /// sweep before anything draws again (``dropLeftBranch(_:)``).
    var leftBranches: Set<ViewIdentity> = []

    /// Subtrees that left the screen during this render pass (sheet dismissal,
    /// left conditional branch, or absent optional content), their state
    /// dropped or kept (``noteHiddenBranch(_:includingItself:)``), so ``isLiveThisPass(_:)``
    /// returns `false` even when an enclosing `List`/`Table` retains the subtree.
    var droppedSubtrees: [(root: ViewIdentity, includingItself: Bool)] = []

    /// Where the effect wrappers whose content is being resolved or drawn
    /// keep what they track, outermost first
    /// (``keepingEffectAnchor(_:_:)``). Empty outside every such wrapper.
    private(set) var enclosingEffectAnchors: [ViewIdentity] = []

    private var activeIdentities: Set<ViewIdentity> = []
    private var activeScratch = ScratchTrimmer()

    // Probe: Tools/SwiftUIProbes/Row state lifetime. "Row state lifetime" is in
    // Documentation/Historical/State and dynamic properties. State outlives
    // the window: §5h of "Locating things without drawing them".
    /// Subtree roots whose descendants' state survives this pass's prune even
    /// when the descendant was not hydrated. Declared each frame by windowing
    /// containers (lazy stacks, `List`, `Table`): a row they skipped left the
    /// *window*, not the *tree*. Cleared by ``beginRenderPass``, so a container that stops
    /// rendering stops protecting and its subtree prunes on the next pass.
    /// Deliberately NOT pruned per-row on data deletion: a deleted row's state
    /// lives until its container dies, as SwiftUI's lazy containers keep it
    /// (measured: a `List` or `LazyVStack` row whose id leaves the data and
    /// comes back has its old `@State`, even after 300 other ids came and
    /// went). Pruning on deletion would
    /// also need the full id set every frame, the identity tax. A row's
    /// decoded picture is not kept here but by the bounded image cache, so
    /// what lingers is small.
    private var retainedSubtreeRoots: [ViewIdentity] = []

    /// Whether the containers that window their rows note which they drew
    /// this walk (``noteWindowedRows(_:)``): set, before the walk's content,
    /// by whoever will ask about it afterwards (``wasLeftOutOfAWindow(_:)``),
    /// and cleared when the next walk begins. A walk nobody will ask about —
    /// every walk but one a live sheet docks — notes nothing.
    package var notesWindowedRows = false

    /// Where `_printChanges()` and `_logChanges()` send their lines for views
    /// drawn with this storage, in place of the channel they go to by default
    /// (``BodyChangeReport``): what a test sets to read them.
    package var bodyChangeSink: ((String) -> Void)?

    /// What this WALK's windowing containers drew of their rows
    /// (``noteWindowedRows(_:)``). Per walk, not per pass: a pass that walks
    /// twice — a `.global` reader's correction — draws only its last walk,
    /// and a row an earlier walk drew may be one the drawn walk left out. And
    /// a subtree drawn twice within the walk keeps its last drawing's notes
    /// alone (``rewindWindowedRows(to:)``).
    private var windowedRows: [WindowedRows] = []

    /// The render cache that state changes should invalidate — the cache of the
    /// `TUIContext` this storage belongs to. Wired by the context at creation;
    /// its link is stamped onto each ``StateBox`` at hydration, so a state
    /// change clears only its own context's cache (no process-wide singleton →
    /// no cross-test bleed).
    ///
    /// Kept as the cache's `RenderCache.Handle`, not as a reference to the
    /// cache: the storage does not own the cache, and a weak reference would
    /// put every retain and release of the cache, for the rest of its life,
    /// through the runtime's slow path. Reads `nil` once the cache has gone.
    package var renderCache: RenderCache? {
        get { renderCacheHandle?.cache }
        set {
            renderCacheHandle = newValue?.handle
            renderCacheLink = newValue?.link
        }
    }

    /// The handle of ``renderCache``.
    private var renderCacheHandle: RenderCache.Handle?

    /// The link of ``renderCache``, which every box is given as its sink.
    var renderCacheLink: RenderCache.Link?

    /// The last-rendered branch of each `ConditionalView`, keyed by the
    /// conditional's own identity (`true` ⇒ the `.trueContent` branch was last
    /// rendered, `false` ⇒ `.falseContent`).
    ///
    /// `ConditionalView.renderToBuffer` consults this to skip the inactive-branch
    /// `invalidateDescendants` (and the identity-node alloc it needs) on frames
    /// where the branch did **not** flip — the common case — only paying that cost
    /// on an actual flip. Written only on the render path (never while measuring,
    /// per the measure-side-effect rule) and pruned in ``endRenderPass`` alongside
    /// the rest of the per-identity state, so removed conditionals don't leak.
    private var lastConditionalCase: [ViewIdentity: ConditionalRecord] = [:]

    /// What each `if` without an `else` held when it last rendered — see
    /// `OptionalPresence`. Pruned as ``lastConditionalCase`` is, by the pass
    /// stamped on each record rather than the active set.
    var optionalPresence: [ViewIdentity: OptionalPresence] = [:]

    /// The walk in which an `if` last drew its view part of the way through
    /// its arrival (``hasArrivingOptionals``), or `nil` when none has.
    var optionalArrivalWalk: UInt32?

    /// How many presence records the last sweep of ``optionalPresence`` kept.
    private var optionalRecordsAfterSweep = 0

    /// How many branch records the last sweep of ``lastConditionalCase`` kept.
    ///
    /// The sweep runs when the table has grown well past that, not every pass.
    /// Each record a pass did not render costs a check of the retained
    /// subtrees, and a memo-served page renders none of its conditionals — a
    /// dashboard of a dozen cards, each with an `if` in a style host, spent a
    /// tenth of its frame confirming that every record was still wanted. A
    /// record left over a few passes is harmless: a conditional that returns
    /// compares against its old branch, and invalidating a branch whose state
    /// has already been pruned does nothing.
    private var conditionalRecordsAfterSweep = 0

    /// The hub of each object a render walk has reached in a property field
    /// (``ObjectHub``), by object: each holds its object weakly, so a new
    /// object at a freed one's address is not taken for it — its hub takes
    /// that entry, and the dead object's hub goes. Swept of dead objects'
    /// hubs at the end of a pass once it has doubled since the last sweep
    /// (``objectHubsAfterSweep``): until then, a dead object's hub waits for
    /// one of the two, and an app whose new objects keep landing at the
    /// addresses of a few freed ones may not sweep for a long time.
    var objectHubs: [ObjectIdentifier: ObjectHub] = [:]

    /// How many hubs the last sweep of ``objectHubs`` kept.
    var objectHubsAfterSweep = 0

    /// How many objects have been given ids of their own
    /// (``ObjectHub/idPath``): a count per storage, not a global.
    var objectIDs = 0

    /// The `@Environment` boxes inside class properties' objects that walks
    /// other than the objects' primary holders' render walks resolved, each
    /// with what it held before (``pushEnvironmentRestore(_:previous:)``), and
    /// those a primary's render walk resolved inside another holder's content
    /// (``notePrimaryEnvironment(_:_:)``): put back,
    /// last first, after the holder's content (``restoreEnvironments(to:)``).
    var environmentRestores: [EnvironmentRestore] = []

    /// ``environmentRestores``' count, read before and after every composite
    /// body's content. `@exclusivity(unchecked)`: a class's stored variable is
    /// otherwise checked for exclusive access at run time on each read, and
    /// the storage is used on the main actor alone, so two accesses never
    /// overlap.
    @exclusivity(unchecked) var restoreDepth = 0

    /// What each animating value in the tree is doing.
    ///
    /// Held here rather than standing alone because its lifetime is exactly
    /// this one's: an animation belongs to a view identity, and dies with it.
    /// ``endRenderPass()``, `invalidateDescendants(of:)` and ``reset()``
    /// forward to it, so an animating view that leaves the tree — or a
    /// conditional branch that flips — takes its animations along.
    package let animations = AnimationStore()

    /// What each removed view left behind, so a removal transition has
    /// something to play out. See ``DepartureStore``.
    package let departures = DepartureStore()

    /// Where each container last placed its children, so a change of layout
    /// under an animation moves them from there. See ``PlacementStore``.
    package let placements = PlacementStore()

    /// The completions waiting on the animations a change started. See
    /// `AnimationCompletionTracker`.
    package let animationCompletions = AnimationCompletionTracker()

    /// The side effects of drawings the walk may still discard, held until
    /// each is kept. See ``EffectStage``.
    package let effectStage = EffectStage()

    /// How many times each `onChange` and `onPreferenceChange` action has run
    /// in the frame being drawn, by its tracked value's key — see
    /// ``admitsActionRun(at:warning:)``. Emptied when the pass it counts
    /// (``actionRunsPass``) is not the current one.
    private var actionRuns: [StateKey: Int] = [:]

    /// The pass ``actionRuns`` counts.
    private var actionRunsPass: UInt32 = 0

    /// The `@Environment` boxes a view value drawn this pass held resolved
    /// for another place (``noteDisplacedEnvironment(_:from:)``), by box.
    private var displacedEnvironments: [ObjectIdentifier: DisplacedEnvironment] = [:]

    /// How many entries the private tables hold: ``entryCounts``'s share of them.
    var privateEntryCounts: [(name: String, count: Int)] {
        [
            ("state.tracked", trackedValues.count), ("state.onChangeCounters", onChangeCounters.count),
            ("state.retainedRoots", retainedSubtreeRoots.count), ("state.windowedRows", windowedRows.count),
            ("state.lastConditionalCase", lastConditionalCase.count), ("state.actionRuns", actionRuns.count),
            ("state.displacedEnvironments", displacedEnvironments.count),
            ("state.activeIdentities", activeIdentities.count),
        ]
    }

    /// The render pass under way, or the last one: a serial from one count
    /// for the process (``renderPassSerials``), taken by
    /// ``beginRenderPass()``, so a pass of this storage is never another's,
    /// and never `0`, what a `@State` made outside every pass notes
    /// (``StateBacking/createdIn``). `0` before the first pass. Main actor
    /// only, as the pass is.
    package private(set) var currentPass: UInt32 = 0

    /// The pass before ``currentPass``, of this storage: the serials are one
    /// count for the process, so this one's passes are not consecutive.
    package private(set) var previousPass: UInt32 = 0

    /// The walk under way, a serial of this storage's that every walk of the
    /// tree moves on (``beginSceneRender()``, ``beginRewalk()``), several
    /// within a pass: what an `AnyView` compares its erased type once in
    /// (``noteErasedContentDrawn(_:at:depth:handsOverMembers:)``).
    private(set) var currentWalk: UInt32 = 0

    /// The `AnyView`s whose content is being drawn or measured, outermost
    /// first: what the state made meanwhile is noted as their content's
    /// (``noteMadeInErasedContent(_:)``). Empty outside every `AnyView`,
    /// which is all a box made there pays to ask.
    var erasedContentDraws: [ErasedContentDraw] = []

    /// The draws nobody keeps under way, outermost first: the state they make
    /// for the first time goes with them unless kept
    /// (`StateStorage+ThrowawayDraws.swift`). Empty outside them, which is
    /// all a box made there pays to ask.
    var throwawayDraws: [ThrowawayDraw] = []

    /// Creates an empty state storage.
    package init() {
        animations.completionTracker = animationCompletions
        departures.completionTracker = animationCompletions
    }

    /// The number of stored state entries (for testing/debugging).
    package var count: Int { values.count }
}

// MARK: - Internal API

extension StateStorage {
    /// Returns the persistent storage for a `@State` property, creating it if needed.
    ///
    /// If a storage object already exists for the given key, it is returned as-is
    /// (preserving the current value across render passes). Otherwise, a new storage
    /// is created with the provided default value.
    ///
    /// `defaultValue` is an `@autoclosure` because the common case is a HIT, and
    /// on a hit the default is built and thrown away. That is not free for every
    /// caller: a control's focus id is `"\(prefix)-\(context.identity.path)"`,
    /// and `path` walks the identity chain rendering a string of demangled
    /// generic type names — on every measure and every render of every focusable
    /// view, to be discarded on all but the frame that created the box.
    ///
    /// - Parameters:
    ///   - key: The state key (identity + property index).
    ///   - defaultValue: The initial value for newly created storage. Evaluated
    ///     only when there is no storage yet.
    /// - Returns: The persistent `Storage` object for this property.
    package func storage<Value>(
        for key: StateKey, default defaultValue: @autoclosure () -> Value
    ) -> StateBox<Value> {
        box(for: key, default: defaultValue(), softly: false)
    }

    /// ``storage(for:default:)`` for a composite view's `@State`: a box whose
    /// writes are a parent's (``StateBox/invalidatesSoftly``). Called only by
    /// `@State`'s binding; a core's slots go through
    /// ``storage(for:default:)`` and stay hard.
    func compositeStorage<Value>(
        for key: StateKey, default defaultValue: @autoclosure () -> Value
    ) -> StateBox<Value> {
        box(for: key, default: defaultValue(), softly: true)
    }

    private func box<Value>(
        for key: StateKey, default defaultValue: @autoclosure () -> Value, softly: Bool
    ) -> StateBox<Value> {
        if let existing = values[key] as? StateBox<Value> {
            assert(existing.invalidatesSoftly == softly, "one state key reached as a core's slot and a composite's")
            // Its identity is the key's it was placed at, which this key
            // equals; its sink is written only if the storage's link moved.
            existing.setInvalidationSink(renderCacheLink)
            return existing
        }
        let fresh = StateBox(defaultValue(), invalidatesSoftly: softly)
        fresh.place(at: key.identity)
        fresh.setInvalidationSink(renderCacheLink)
        // A box of another type under the key — the property's type changed
        // at its place — is dropped.
        pruneWitness.changes += 1
        (values.updateValue(fresh, forKey: key) as? any DroppableBox)?.markDropped()
        if !erasedContentDraws.isEmpty { noteMadeInErasedContent(key) }
        if !throwawayDraws.isEmpty { noteMadeInThrowawayDraw(key) }
        return fresh
    }

    /// Notes that a view value drawn in this pass held `box`, an
    /// `@Environment`'s, resolved for `place`, another place. If `place` is
    /// not drawn in this pass, the value was kept and moved: at the pass's
    /// end the box is unplaced, so the next body resolves it where it lies
    /// rather than in a box of its own every body (``Environment``'s
    /// `resolveEnvironment(at:_:place:storage:)`).
    func noteDisplacedEnvironment(_ box: EnvironmentBox, from place: ViewIdentity) {
        displacedEnvironments[ObjectIdentifier(box)] = DisplacedEnvironment(box: box, place: place)
    }

    /// The record of the case the enum whose properties are keyed at `key`'s
    /// scope held when the property walk last visited it, and of the state
    /// the walk created in that case (``setEnumCaseRecord(_:at:)``), or `nil`
    /// if it keeps none.
    ///
    /// - Parameter key: The scope's record key, at ``StateKey/enumCaseIndex``.
    func enumCaseRecord(at key: StateKey) -> EnumCaseRecord? {
        values[key] as? EnumCaseRecord
    }

    /// Keeps `record` for the enum whose properties are keyed at `key`'s
    /// scope. Kept among the values, beside the state it describes, so it is
    /// pruned and invalidated with that state's identity.
    func setEnumCaseRecord(_ record: EnumCaseRecord, at key: StateKey) {
        pruneWitness.changes += 1
        if values.updateValue(record, forKey: key) == nil {
            if !erasedContentDraws.isEmpty { noteMadeInErasedContent(key) }
            if !throwawayDraws.isEmpty { noteMadeInThrowawayDraw(key) }
        }
    }

    // Probe: Tools/SwiftUIProbes/State keys in dynamic properties/skey.out.
    /// Removes what is stored under each of `keys`: the state an enum's case
    /// created, when another case replaces it, so the case starts at its
    /// defaults when it comes back, as SwiftUI's does (measured on macOS 15).
    /// An enum's record among them —
    /// one inside the case — has what it lists removed with it. And a core's
    /// own slot that holds what no longer fits the view drawn there, so the
    /// next ``storage(for:default:)`` makes it afresh without a write (a
    /// `Stepper`'s handler for a value of another type).
    ///
    /// An `AnyView`'s record among them (``ErasedContentRecord``), one inside
    /// the content that went, has the state its own content made removed too.
    package func removeValues(forKeys keys: [StateKey]) {
        for key in keys {
            switch dropValue(forKey: key) {
            case let record as EnumCaseRecord:
                removeValues(forKeys: record.keys)
            case let record as ErasedContentRecord:
                removeValues(forKeys: record.keys)
                removeTrackedValues(forKeys: record.trackedKeys)
            default:
                break
            }
        }
    }

    /// Removes the tracked values (``setTrackedValue(_:for:)``) under each of
    /// `keys`.
    func removeTrackedValues(forKeys keys: [StateKey]) {
        for key in keys {
            trackedValues.removeValue(forKey: key)
        }
    }

    /// Removes what is stored under `key`, telling a box it is no longer
    /// kept (``StateBox/wasDropped``), and returns it.
    @discardableResult
    private func dropValue(forKey key: StateKey) -> AnyObject? {
        let removed = values.removeValue(forKey: key)
        (removed as? any DroppableBox)?.markDropped()
        return removed
    }

    /// The storage for a property **if one already exists**, never creating it.
    ///
    /// The measure pass's ``storage(for:default:)``. A measure runs
    /// speculatively and more than once per frame, so it must not create a box
    /// — that is a persistent mutation, at an identity that may never be
    /// rendered. But it does have to READ what the render put there, or a view
    /// that sizes itself from stored state measures one size and draws another.
    ///
    /// - Parameter key: The state key (identity + property index).
    /// - Returns: The existing box, or `nil` if nothing has been stored under
    ///   `key` (or something of another type has).
    package func existingStorage<Value>(for key: StateKey) -> StateBox<Value>? {
        values[key] as? StateBox<Value>
    }

    /// Marks an identity as active during the current render pass.
    ///
    /// Called by `renderToBuffer` when hydrating a view. Identities not marked
    /// active by the end of the render pass are candidates for garbage collection.
    ///
    /// - Parameter identity: The view identity to mark as active.
    @usableFromInline package func markActive(_ identity: ViewIdentity) {
        activeIdentities.insert(identity)
    }

    /// Declares that every identity below `root` must survive this pass's
    /// prune, hydrated or not.
    ///
    /// Called on the render path by containers that *window* their children —
    /// render only the rows meeting the viewport — so the skipped rows' state
    /// (`@State`, `onChange` baselines, conditional-branch records) persists
    /// exactly as if they had rendered. Per-pass: declare on every frame the
    /// container renders; the declaration lapses (and the subtree becomes
    /// prunable) the first frame it doesn't.
    ///
    /// - Parameter root: The windowing container's own identity.
    package func retainSubtree(_ root: ViewIdentity) {
        retainedSubtreeRoots.append(root)
    }

    /// The subtrees this pass has declared retained so far
    /// (``retainSubtree(_:)``), indexed for asking of many identities: whether a
    /// view that drew nothing this pass is still in the tree — windowed out of
    /// a lazy container — or has left it.
    package func retainedSubtrees() -> RetainedSubtreeIndex {
        RetainedSubtreeIndex(roots: retainedSubtreeRoots)
    }

    /// Whether `identity` was marked active or lies inside a retained subtree
    /// during the current render pass (excluding subtrees explicitly dropped
    /// this pass by dismissal or conditional-branch teardown).
    package func isLiveThisPass(_ identity: ViewIdentity) -> Bool {
        if activeIdentities.contains(identity) { return true }
        for dropped in droppedSubtrees
        where dropped.root.isAncestor(of: identity) || (dropped.includingItself && identity == dropped.root) {
            return false
        }
        for root in retainedSubtreeRoots where root == identity || root.isAncestor(of: identity) {
            return true
        }
        return false
    }

    /// Notes which of its rows a container that windows them drew this walk,
    /// when ``notesWindowedRows`` asks for it — built only then: `rows` is not
    /// evaluated on a walk nobody will ask about. The render path only, and
    /// after the window is chosen.
    ///
    /// - Parameter rows: The container's rows, and which it drew.
    @MainActor
    package func noteWindowedRows(_ rows: @autoclosure () -> WindowedRows) {
        guard notesWindowedRows else { return }
        windowedRows.append(rows())
    }

    /// Whether `identity` lies in a row that a container windowing its rows
    /// left out of its window in this walk (``noteWindowedRows(_:)``): the
    /// row is among the container's rows, and the walk did not draw it.
    ///
    /// Not merely below such a container: a view below a drawn `List` that
    /// drew nothing because its branch was not taken, a disclosure group
    /// around it was collapsed, or its row left the data was not left out of
    /// any window. `false` on a walk that noted nothing.
    @MainActor
    package func wasLeftOutOfAWindow(_ identity: ViewIdentity) -> Bool {
        windowedRows.contains { $0.leftOut(identity) }
    }

    /// How many containers have noted their rows so far this walk
    /// (``noteWindowedRows(_:)``) — where a view that may draw a subtree again
    /// in the same walk notes the walk stands (`RenderWalkCheckpoint`).
    package var windowedRowsNoted: Int { windowedRows.count }

    /// Forgets what containers noted after the first `count` — a subtree's
    /// first drawing, which the same walk is about to draw again: only the
    /// drawing kept may say which rows were drawn, or a row the discarded
    /// drawing left out reads as left out of the walk, and the settle holds a
    /// sheet off the dock whose presenter the drawn rows include.
    package func rewindWindowedRows(to count: Int) {
        if windowedRows.count > count { windowedRows.removeSubrange(count...) }
    }

    // MARK: - Conditional Branch Tracking

    /// Records which branch a `ConditionalView` rendered this frame, and reports
    /// whether that **flipped** since the last frame it was recorded.
    ///
    /// Called by ``ConditionalView`` on the render path (gated `!isMeasuring`).
    /// On the first record for an identity — or the first after the conditional
    /// reappeared (its entry having been pruned while absent) — there is no prior
    /// branch, so this returns `false`: the inactive branch has no persisted
    /// state yet (nothing was ever rendered there, or it was already pruned when
    /// the conditional left the tree), so its `invalidateDescendants` would be a
    /// no-op and can be skipped.
    ///
    /// The identity is marked active so its entry survives `endRenderPass`'s
    /// prune; entries for conditionals no longer in the tree are dropped there,
    /// once enough have gathered. One that reappears before then reports a flip
    /// against the branch it left with, and the invalidation that follows finds
    /// that branch's state already pruned.
    ///
    /// - Parameters:
    ///   - identity: The conditional view's own identity.
    ///   - isTrueBranch: `true` if the `.trueContent` branch rendered this frame.
    /// - Returns: `true` if the branch differs from the last recorded one.
    package func recordConditionalBranch(_ identity: ViewIdentity, isTrueBranch: Bool) -> Bool {
        let pass = currentPass
        return recordingConditionalBranch(identity, isTrueBranch: isTrueBranch) { record in
            let flipped = record.seen && record.isTrueBranch != isTrueBranch
            record.isTrueBranch = isTrueBranch
            record.seen = true
            record.pass = pass
            return flipped
        }
    }

    /// Whether a view whose record was last written on `pass` — an `if`'s, a
    /// conditional's — was on screen on the pass before this one, or earlier
    /// in this one: written then, or standing in a subtree a memo served then
    /// (``PlacementStore/wasServedLastPass(_:)``), which renders nothing and
    /// is on screen as it was. A record a pass went by without is of a view
    /// that went and has come back: a new view, as SwiftUI's is, whose first
    /// frame is a first sight — not a change to play from what the record
    /// kept of a frame nobody has seen since.
    func wasOnScreenLastPass(writtenOn pass: UInt32, at identity: ViewIdentity) -> Bool {
        pass == currentPass || pass == previousPass || placements.wasServedLastPass(identity)
    }

    /// ``recordConditionalBranch(_:isTrueBranch:)``'s access to the record of
    /// the conditional at `identity`, for a caller that records more than the
    /// branch: `body` reads and writes the record where it lies, one access
    /// to the table, and the identity is marked active as that method marks
    /// it. A record made here is a first sight (``ConditionalRecord/seen``).
    func recordingConditionalBranch<Result>(
        _ identity: ViewIdentity, isTrueBranch: Bool, _ body: (inout ConditionalRecord) -> Result
    ) -> Result {
        activeIdentities.insert(identity)
        if !throwawayDraws.isEmpty, lastConditionalCase[identity] == nil { noteConditionalInThrowawayDraw(identity) }
        return body(&lastConditionalCase[identity, default: ConditionalRecord(isTrueBranch: isTrueBranch)])
    }

    /// Drops the branch records of the conditionals at `identities`: those a
    /// draw nobody keeps made (`StateStorage+ThrowawayDraws.swift`).
    func dropConditionalRecords(at identities: [ViewIdentity]) {
        for identity in identities { lastConditionalCase.removeValue(forKey: identity) }
    }

    // MARK: - onChange Tracking

    /// Claims the next `onChange` property index for the given identity.
    ///
    /// Each `OnChangeModifier` at a given identity calls this to get a unique
    /// index, ensuring chained `.onChange(of:)` modifiers don't collide.
    ///
    /// Claim it BEFORE rendering content. The index is positional, so one
    /// claimed afterwards is the count of claimants the CONTENT contributed at
    /// the same identity — and an `if` without `else` (or an `AnyView`) changes
    /// that from frame to frame, since both render at the parent identity. A
    /// claim made first depends only on the chain above, which is body order.
    ///
    /// - Parameter identity: The view identity requesting an index.
    /// - Returns: The next available index (starting at 0).
    package func nextOnChangeIndex(for identity: ViewIdentity) -> Int {
        let index = onChangeCounters[identity, default: 0]
        onChangeCounters[identity] = index + 1
        return index
    }

    /// How many `onChange` indices `identity` has claimed so far in this walk.
    package func onChangeCount(at identity: ViewIdentity) -> Int? {
        onChangeCounters[identity]
    }

    /// Puts the `onChange` counters back to where they were before a subtree
    /// rooted at `identity` rendered: `identity`'s own to `count`, and every
    /// identity below it to none — so a subtree drawn a second time in one walk
    /// claims the indices its first drawing claimed, and compares against what
    /// that drawing stored rather than an empty slot. See
    /// `MouseHandlerIDTable.rewind(at:to:)`, which does the same for ids.
    package func rewindOnChangeCounters(at identity: ViewIdentity, to count: Int?) {
        onChangeCounters[identity] = count
        let below = onChangeCounters.keys.filter { identity.isAncestor(of: $0) }
        for key in below { onChangeCounters.removeValue(forKey: key) }
    }

    /// Returns the previously tracked value for the given key, if any.
    ///
    /// - Parameter key: The state key (identity + property index).
    /// - Returns: The tracked value, or `nil` if no value was stored yet.
    package func trackedValue<V>(for key: StateKey) -> V? {
        // Absent is `nil`, for an Optional `V` too. Cast straight from the
        // lookup, a missing entry — itself an Optional's `nil` — cast to an
        // Optional `V` as `V`'s own `nil`, as though `nil` had been tracked:
        // `onChange(of:)` an optional that started set fired on its first
        // render, from a `nil` it never had.
        guard let tracked = trackedValues[key] else { return nil }
        return tracked as? V
    }

    // Hunt 11-20, VIEWS-5.
    /// Stores a tracked value for change detection across render passes.
    ///
    /// Only a key stored for the first time counts as a store for the prune
    /// (``PruneWitness``): a prune's verdict reads keys and their identities,
    /// never values, so a key written again — an `onChange` or an
    /// `onPreferenceChange` whose value did not change, on every pass it
    /// renders — leaves every verdict as the last prune found it. Counting
    /// every write made the state prune walk every value on every frame of a
    /// page holding one.
    ///
    /// - Parameters:
    ///   - value: The value to store.
    ///   - key: The state key (identity + property index).
    package func setTrackedValue<V>(_ value: V, for key: StateKey) {
        guard trackedValues.updateValue(value, forKey: key) == nil else { return }
        pruneWitness.changes += 1
        if !erasedContentDraws.isEmpty { noteMadeInErasedContent(key, tracked: true) }
        if !throwawayDraws.isEmpty { noteMadeInThrowawayDraw(key, tracked: true) }
    }

    /// Stores `value` as ``setTrackedValue(_:for:)`` does, for a caller that
    /// found it differs from what was tracked — and, inside a drawing that may
    /// be discarded, notes how to put back what it replaces
    /// (``EffectStage``): the drawing that replaces a discarded one compares
    /// against what the frame began with. A caller whose value is unchanged
    /// writes with ``setTrackedValue(_:for:)``, and notes nothing.
    package func setChangedTrackedValue<V>(_ value: V, for key: StateKey) {
        if effectStage.isStaging {
            let prior = trackedValues[key]
            effectStage.noteUndo { [weak self] in
                self?.pruneWitness.changes += 1
                self?.trackedValues[key] = prior
            }
        }
        // A first store only, as ``setTrackedValue(_:for:)`` counts.
        guard trackedValues.updateValue(value, forKey: key) == nil else { return }
        pruneWitness.changes += 1
        if !erasedContentDraws.isEmpty { noteMadeInErasedContent(key, tracked: true) }
        if !throwawayDraws.isEmpty { noteMadeInThrowawayDraw(key, tracked: true) }
    }

    // Decisions B-D5G-11.
    /// How many times an `onChange` or `onPreferenceChange` action runs in one
    /// frame, at most: SwiftUI's, which runs one that keeps triggering itself
    /// twice per draw and then refuses it.
    package static let actionRunsPerFrame = 2

    /// Whether the action whose value is tracked at `key` may run again in
    /// this frame — counting the run if so. The third run in one frame is
    /// refused, with `warning` (SwiftUI's words) reported once
    /// (`SoftTrap.warn`): the change is dropped, not deferred, since its
    /// value is already tracked as seen, so the next frame does not fire it
    /// either — as SwiftUI drops it. A later change runs it again.
    ///
    /// Asked as the action runs, once its drawing is kept, so a drawing a
    /// correction discarded counts nothing. Only an action that runs pays the
    /// count: one dictionary update.
    package func admitsActionRun(at key: StateKey, warning: () -> String) -> Bool {
        if actionRunsPass != currentPass {
            actionRunsPass = currentPass
            actionRuns.removeAll(keepingCapacity: true)
        }
        let runs = actionRuns[key, default: 0] + 1
        actionRuns[key] = runs
        guard runs > Self.actionRunsPerFrame else { return true }
        SoftTrap.warn(warning())
        return false
    }

    // MARK: - Render Pass Lifecycle

    /// Begins a new render pass by clearing the active identity set.
    ///
    /// Draw the pass inside ``inRenderPass(_:)``, the view values its bodies
    /// make included: a `@State` made outside it notes no pass, and an object
    /// made with a view value is then taken for one made before the pass, and
    /// restarts at its defaults every frame.
    package func beginRenderPass() {
        effectStage.beginRenderPass()
        previousPass = currentPass
        currentPass = Self.renderPassSerials.withLock { serial in
            // Wrapping, and skipping `0`: at sixty passes a second the count
            // goes round after two years and three months.
            serial &+= 1
            if serial == 0 { serial = 1 }
            return serial
        }
        animations.beginRenderPass()
        departures.beginRenderPass()
        placements.beginRenderPass()
        activeScratch.note(activeIdentities.count)
        pruneWitness.adopt(active: &activeIdentities, roots: &retainedSubtreeRoots)
        activeScratch.endOfPass(&activeIdentities) { trimmer in
            pruneWitness.trimActive(using: trimmer)
        }
        retainedSubtreeRoots.removeAll(keepingCapacity: true)
        if !droppedSubtrees.isEmpty { droppedSubtrees.removeAll(keepingCapacity: true) }
        beginSceneRender()
    }

    /// Runs `body` as the render pass ``beginRenderPass()`` began, so each
    /// `@State` made in it notes the pass (`StateRegistration.renderPass`):
    /// what everything that draws a frame wraps the frame in, the view values
    /// its bodies make included — the run loop from the pass's beginning to
    /// its end, a snapshot render and the test harnesses around their walks.
    /// An object made with a view value in a frame not wrapped so is taken
    /// for one made before the pass.
    ///
    /// Public, beside ``beginRenderPass()`` and ``endRenderPass()``, so a
    /// package drawing frames through them can wrap its frames too.
    package func inRenderPass<R>(_ body: () throws -> R) rethrows -> R {
        try StateRegistration.$renderPass.withValue(currentPass, operation: body)
    }

    /// Starts a walk of the frame made again within the pass, for what the
    /// effects of the walk before it wrote (`FrameSettling`).
    ///
    /// The animation stores take it as a pass of their own: the walk before
    /// was the first sight of what it drew, so a value it showed and an
    /// effect changed under `withAnimation` animates from there — an
    /// `onAppear { withAnimation { shown = true } }` fades in, as SwiftUI's
    /// does, rather than appearing at its end because the walk before was
    /// never written (the rule a discarded drawing keeps,
    /// `AnimationStore.beginWalk()`). Nothing else here is the pass's to
    /// start again: what the pass has marked active stays marked, and
    /// `currentPass` stays the frame's.
    package func beginRewalk() {
        sweepLeftBranches()
        currentWalk &+= 1
        animations.beginRenderPass()
        departures.beginRenderPass()
        placements.beginRenderPass()
    }

    /// Begins one WALK of the view tree, of which a render pass may contain
    /// more than one (the app header's height-discovery and correction
    /// re-renders — see `RenderLoop.beginSceneRender()`).
    ///
    /// Deliberately narrower than ``beginRenderPass()``: it resets only what
    /// belongs to one walk — the onChange counters, which are claimed
    /// POSITIONALLY, so a second walk that did not restart them would hand
    /// every `.onChange` / `.onPreferenceChange` a shifted index and read and
    /// write the wrong slots; and what the walk's windowing containers drew
    /// (`noteWindowedRows(_:)`), which only the walk drawn may answer.
    ///
    /// It must NOT clear `activeIdentities`. By the time a walk begins, that
    /// set already carries the App's own root identity (marked when the app
    /// body was evaluated); clearing it mid-pass would leave the root unmarked
    /// and let ``endRenderPass()`` prune App-level `@State` on every frame that
    /// walks the tree twice.
    package func beginSceneRender() {
        // What the last walk's conditionals left goes before this one draws.
        sweepLeftBranches()
        currentWalk &+= 1
        onChangeCounters.removeAll(keepingCapacity: true)
        // What the last walk drew of its windows is that walk's.
        notesWindowedRows = false
        if !windowedRows.isEmpty { windowedRows.removeAll() }
        // A value first seen by an earlier walk of this pass, seen differently
        // now, appears rather than animates: that walk's drawing is never shown.
        animations.beginWalk()
    }

    /// Ends a render pass by removing state for views no longer in the tree.
    ///
    /// Any state whose identity was not marked active during this render pass
    /// — and is not under a ``retainSubtree(_:)`` root — is removed. This
    /// prevents memory leaks from views that have been permanently removed
    /// (e.g., by navigation or conditional branches) while keeping windowed-out
    /// rows' state alive.
    package func endRenderPass() {
        // What a body evaluated outside the two places that put an object's
        // environment back left in place: a `List` asking a view for its rows
        // (`ListRowsBody.body`), a stack or a section taking a view's body apart
        // into its members (`compositeMembers`), a `Form` reading its rows
        // through a view's body, a guide asked for. Each is put back at the
        // end of the content of the composite around it, or here.
        restoreEnvironments(to: 0)
        sweepLeftBranches()
        // Indexed once for the pass: the prune asks of every unmarked box,
        // and a climb per root per box was most of a frame's end on a page
        // of memoised cards (see `RetainedSubtreeIndex`).
        var retained = RetainedSubtreeIndex(roots: retainedSubtreeRoots)
        // Not at all when nothing was stored since the last prune and the pass
        // marked and retained what it did: every value is live again.
        let unchanged = pruneWitness.isUnchanged(
            active: activeIdentities, roots: retainedSubtreeRoots, entryCount: values.count + trackedValues.count)
        pruneWitness.notePrune(walked: !unchanged)
        let staleKeys = unchanged ? [] : values.keys.filter {
            !activeIdentities.contains($0.identity) && !retained.retains($0.identity)
        }
        if !staleKeys.isEmpty {
            for key in staleKeys {
                dropValue(forKey: key)
            }
            ScratchTrimmer.shrinkIfSparse(&values)
        }
        let staleTrackedKeys = unchanged ? [] : trackedValues.keys.filter {
            !activeIdentities.contains($0.identity) && !retained.retains($0.identity) && !isClaimedOnChangeSlot($0)
        }
        for key in staleTrackedKeys {
            trackedValues.removeValue(forKey: key)
        }
        if !displacedEnvironments.isEmpty {
            for displaced in displacedEnvironments.values where displaced.box.place == displaced.place
                && !activeIdentities.contains(displaced.place) && !retained.retains(displaced.place) {
                displaced.box.place = nil
            }
            displacedEnvironments.removeAll(keepingCapacity: true)
        }
        // A view that held an object and was neither drawn nor retained has
        // had its `HolderToken` pruned above, and the object's hub forgot it.
        // The hubs of objects that have gone go once enough have gathered:
        // an object made with each value of a view brings a hub a pass.
        if objectHubs.count > 2 * objectHubsAfterSweep + 64 {
            objectHubs = objectHubs.filter { $0.value.object != nil }
            objectHubsAfterSweep = objectHubs.count
        }
        // Drop branch records for conditionals no longer in the tree, once
        // enough have gathered (`conditionalRecordsAfterSweep`), so the table
        // does not grow without bound. Retained rows keep theirs: if a
        // retained row's conditional flips on re-entry, the flip must be SEEN
        // so the stale branch's state gets invalidated.
        if lastConditionalCase.count > 2 * conditionalRecordsAfterSweep + 64 {
            let staleConditionals = lastConditionalCase.keys.filter {
                !activeIdentities.contains($0) && !retained.retains($0)
            }
            for identity in staleConditionals {
                lastConditionalCase.removeValue(forKey: identity)
            }
            conditionalRecordsAfterSweep = lastConditionalCase.count
        }
        if optionalPresence.count > 2 * optionalRecordsAfterSweep + 64 {
            // By the pass that last wrote each record, which an `if` stamps
            // rather than marking itself active (`presentOptional`); and the
            // records of rows a window left out, which a retained subtree
            // kept, go too unless they hold the way to drop state.
            sweepOptionalRecords(retained: &retained)
            optionalRecordsAfterSweep = optionalPresence.count
        }
        animations.endRenderPass()
        departures.endRenderPass()
        placements.endRenderPass()
    }

    /// ``endRenderPass()``, then lets go now of the identities the pass
    /// marked when they can spare the next pass's prune nothing, rather than
    /// in a later frame (``PruneWitness/letGo(of:entryCount:)``). For the run
    /// loop, whose passes prune once: a prune after it in the same pass would
    /// find nothing marked.
    package func endRenderPassLettingGoOfMarks() {
        endRenderPass()
        activeScratch.note(activeIdentities.count)
        pruneWitness.letGo(of: &activeIdentities, entryCount: values.count + trackedValues.count)
    }

    /// Removes all state for descendants of the given identity.
    ///
    /// Called by ``ConditionalView`` when switching branches to clean up
    /// state from the now-inactive branch.
    ///
    /// - Parameters:
    ///   - ancestor: The branch identity whose descendants should be removed.
    ///   - includingItself: Whether the state kept AT `ancestor` goes too: a
    ///     composite view's `@State` is kept at the view's own identity, so a
    ///     view that has gone, rather than a branch label above one, is
    ///     dropped with its own. A presentation drops its content this way
    ///     when it is dismissed (`ModalPresentationModifier`).
    package func invalidateDescendants(of ancestor: ViewIdentity, includingItself: Bool = false) {
        droppedSubtrees.append((ancestor, includingItself))
        dropState { identity in ancestor.isAncestor(of: identity) || (includingItself && identity == ancestor) }
    }

    /// Drops what is stored, tracked and animated at every identity `isGone`
    /// names: one sweep of each table, for one subtree or for every branch a
    /// walk left (``sweepLeftBranches()``).
    func dropState(at isGone: (ViewIdentity) -> Bool) {
        branchDropCounts.sweeps &+= 1
        branchDropCounts.visits &+= values.count &+ trackedValues.count
        if !activeIdentities.isEmpty {
            activeIdentities = activeIdentities.filter { !isGone($0) }
        }
        let staleKeys = values.keys.filter { isGone($0.identity) }
        if !staleKeys.isEmpty {
            for key in staleKeys {
                dropValue(forKey: key)
            }
            ScratchTrimmer.shrinkIfSparse(&values)
        }
        let staleTrackedKeys = trackedValues.keys.filter { isGone($0.identity) }
        for key in staleTrackedKeys {
            trackedValues.removeValue(forKey: key)
        }
        animations.removeRecords(at: isGone)
    }

    /// Drops the state of the view an `if` without an `else` held at
    /// `scope`, now that it holds none (``DefaultTransition``'s records).
    ///
    /// Everything below `scope`, and — where the view drew at `scope` itself
    /// (`heldAt`), as an `if` drawing its view directly hands it its own
    /// identity — the view's own declaration-order properties there (scope
    /// `0`, indices `0...`). Not the negative indices there: those are the
    /// infrastructure of wrappers that draw their content at their own
    /// identity, which may be around the `if` rather than inside it.
    ///
    /// Nor what the wrappers round the `if` track, which share its identity
    /// without being its content: the `onChange` slots claimed there so far
    /// in this walk (``nextOnChangeIndex(for:)``), which are claimed before
    /// their content draws and so are never the view's the `if` held; and,
    /// below it, the places of the effects whose content this is
    /// (``keepingEffectAnchor(_:_:)``). Dropped, an `onChange(of:)` round the
    /// `if` took the change that emptied it, or the one after, for a first
    /// sight, and a `task(id:)` there forgot the id it had last seen.
    package func dropOptionalContent(at scope: ViewIdentity, heldAt: ViewIdentity?) {
        let ownProperties = heldAt == scope
        droppedSubtrees.append((scope, ownProperties))
        let anchors = enclosingEffectAnchors
        let isBelow = { (identity: ViewIdentity) in scope.isAncestor(of: identity) && !anchors.contains(identity) }
        if !activeIdentities.isEmpty {
            activeIdentities = activeIdentities.filter { !(isBelow($0) || (ownProperties && $0 == scope)) }
        }
        let isOwnProperty = { (key: StateKey, first: Int) in
            ownProperties && key.identity == scope && key.scope == 0 && key.propertyIndex >= first
        }
        let staleKeys = values.keys.filter { isBelow($0.identity) || isOwnProperty($0, 0) }
        if !staleKeys.isEmpty {
            for key in staleKeys {
                dropValue(forKey: key)
            }
            ScratchTrimmer.shrinkIfSparse(&values)
        }
        let claimed = onChangeCounters[scope] ?? 0
        let staleTrackedKeys = trackedValues.keys.filter { isBelow($0.identity) || isOwnProperty($0, claimed) }
        for key in staleTrackedKeys {
            trackedValues.removeValue(forKey: key)
        }
        animations.removeDescendants(of: scope, includingItself: false)
    }

    /// Runs `body`, which resolves or draws the content of an effect wrapper
    /// — a `task(id:)`, an `onChange(of:)` handed on to its content's members
    /// — that keeps what it tracks at `anchor`, a step below the identity it
    /// shares with that content.
    ///
    /// An `if` in that content that empties, and an `AnyView` there whose
    /// content changes type, drop everything below that identity as the
    /// content's (``dropOptionalContent(at:heldAt:)``). The anchor is the
    /// wrapper's, round them, and is left. Only while `body` runs: the same
    /// kind of wrapper inside the content is not round it, and still goes.
    package func keepingEffectAnchor<R>(_ anchor: ViewIdentity, _ body: () -> R) -> R {
        enclosingEffectAnchors.append(anchor)
        // Never traps: a ``reset()`` in the middle of a draw has emptied the
        // list already.
        defer { if !enclosingEffectAnchors.isEmpty { enclosingEffectAnchors.removeLast() } }
        return body()
    }

    /// Whether `key` is an `onChange` slot claimed in the walk just made
    /// (``nextOnChangeIndex(for:)``). Its claimant drew, so what it tracks
    /// is live, though an `if` drawn at the same identity has since emptied
    /// and unmarked it (``dropOptionalContent(at:heldAt:)``).
    private func isClaimedOnChangeSlot(_ key: StateKey) -> Bool {
        guard key.scope == 0, key.propertyIndex >= 0, let claimed = onChangeCounters[key.identity] else {
            return false
        }
        return key.propertyIndex < claimed
    }

    /// Removes all stored state. Used during app cleanup.
    package func reset() {
        for value in values.values {
            (value as? any DroppableBox)?.markDropped()
        }
        values.removeAll()
        objectHubs.removeAll()
        objectHubsAfterSweep = 0
        environmentRestores.removeAll()
        unsafe restoreDepth = 0
        displacedEnvironments.removeAll()
        trackedValues.removeAll()
        leftBranches.removeAll()
        onChangeCounters.removeAll()
        erasedContentDraws.removeAll()
        throwawayDraws.removeAll()
        departures.isDrawingThrowaway = false
        placements.isDrawingThrowaway = false
        animations.isDrawingThrowaway = false
        activeIdentities.removeAll()
        droppedSubtrees.removeAll()
        enclosingEffectAnchors.removeAll()
        pruneWitness.reset()
        windowedRows.removeAll()
        lastConditionalCase.removeAll()
        conditionalRecordsAfterSweep = 0
        optionalPresence.removeAll()
        optionalRecordsAfterSweep = 0
        optionalArrivalWalk = nil
        animations.removeAll()
        departures.removeAll()
        placements.removeAll()
    }
}

extension StateStorage {
    /// The serials every ``StateStorage`` numbers its render passes with
    /// (``currentPass``): one count for the process, so that a
    /// `@State` made in one storage's pass is never taken for one made in
    /// another's — the tests draw many contexts at once. A counter, behind a lock
    /// taken once a pass, not an object anything else reaches.
    private static let renderPassSerials = Lock(initialState: UInt32(0))
}

// MARK: - State Box

/// Type-erased reference container for a single state value.
///
/// `StateBox` is the persistent storage backing a `@State` property.
/// It is a reference type so that mutations are visible across all copies
/// of the `@State` struct (which uses `nonmutating set`).
///
/// On value change, the box asks its ``RenderInvalidationSink`` to drop the
/// affected subtree's cached buffers and request a re-render. Invalidation is
/// identity-aware: only the affected subtree is cleared, not the whole cache.
package final class StateBox<Value> {
    /// The identity of the view that owns this state property.
    ///
    /// Set when ``StateStorage`` first keeps the box at a place, and when an
    /// object's own box is placed at one; not again while the storage keeps
    /// it there, since the key it is found by is equal to it. Passed to the
    /// sink so it can invalidate only the affected subtree.
    private(set) var identity: ViewIdentity?

    /// The sink that turns a value change into a deferred cache invalidation
    /// plus a re-render request — the box's owning context's cache's
    /// ``RenderCache/Link`` (wired during hydration from ``StateStorage``).
    /// Routing through the per-context sink keeps each context (the app's, and
    /// every test's) invalidating only its own cache. `nil` before the box is
    /// first hydrated, in which case nothing has been cached for it yet. For a
    /// box a class property's object holds, the object's ``ObjectHub``, which
    /// hands the invalidation to that context's link for every view drawn
    /// holding the object.
    ///
    /// Strong: the link holds nothing that holds the box, where a weak store
    /// — which this was — made the cache's reference count a side table's
    /// from the first frame on.
    private(set) var invalidationSink: (any RenderInvalidationSink)?

    /// What ``value`` holds.
    private var stored: Value

    /// The current value.
    ///
    /// Written accessors rather than the `didSet` this was, for what comes
    /// before the store (``RenderInvalidationSink/willInvalidateRender()``),
    /// and not `willSet` and `didSet`: a `willSet` turns an in-place mutation
    /// of the value into a copy of it, which a `didSet` that never names
    /// `oldValue` does not (SE-0268), and an array in a `@State` would be
    /// copied at every append.
    package var value: Value {
        _read { yield stored }
        set {
            invalidationSink?.willInvalidateRender()
            stored = newValue
            reportChange()
        }
        _modify {
            invalidationSink?.willInvalidateRender()
            defer { reportChange() }
            yield &stored
        }
    }

    /// Tells the sink that the value changed: softly, for a parent's write.
    private func reportChange() {
        writeCount &+= 1
        if invalidatesSoftly, let identity {
            invalidationSink?.invalidateRenderSoftly(for: identity)
        } else {
            invalidationSink?.invalidateRender(for: identity)
        }
    }

    // The render-cache design (Option C), §2.1.
    /// Whether a write is a parent's — this is a composite `@State`'s box,
    /// made by ``StateStorage/compositeStorage(for:default:)`` — rather than
    /// a core's own slot. A `let`, fixed when the box is made.
    let invalidatesSoftly: Bool

    /// Whether the ``StateStorage`` that kept this box has dropped it: its
    /// view's place pruned, the storage reset, its enum case left. A `@State`
    /// still bound to it is then bound afresh (``State``'s `bindState`).
    private(set) var wasDropped = false

    /// How many times the value has been written, wrapping: what tells
    /// `_printChanges()` which of a view's `@State` changed since its last body
    /// (``BodyChangeReport``), with no value compared. Beside the `Bool`s, where
    /// the instance has room for it.
    private(set) var writeCount: UInt32 = 0

    /// The lock a `@State`'s every access takes but a read in a render pass
    /// on the main actor (``stateValueOnMainActor()``): ``stored``'s, for a
    /// box a `@State` holds. `Mutex` in place, as `Lock` is the same lock in
    /// an object of its own, which would be one more allocation a box. A
    /// core's slot, which only the main actor reaches, reads and writes
    /// ``value`` as is.
    private let lock = Mutex(())

    /// The value as the render pass ``snapshotPass`` names reads it, taken by
    /// the pass's first read: what every read in that pass on the main actor
    /// takes, unlocked. Read and written on the main actor only.
    private var renderSnapshot: Value?

    // O25-D-2.
    /// The render pass ``renderSnapshot`` is good for: `0` for none. Read and
    /// written on the main actor only, as ``renderSnapshot`` is: the pass's
    /// first read sets it, and only a write on the main actor drops it, so a
    /// plain field, not the atomic a write on any thread
    /// dropping it needed.
    private var snapshotPass: UInt32 = 0

    /// Creates a state box with an initial value.
    ///
    /// - Parameter value: The initial value.
    package init(_ value: Value) {
        stored = value
        invalidatesSoftly = false
    }

    init(_ value: Value, invalidatesSoftly: Bool) {
        stored = value
        self.invalidatesSoftly = invalidatesSoftly
    }
}

// MARK: - A @State's reads and writes, on any thread

extension StateBox {
    // Owner 2026-11-22, O25-D-2: "the safe option".
    /// The value as a `@State` reads it on the main actor: in a render pass,
    /// the pass's snapshot, unlocked once the pass's first read has taken it
    /// under the lock; elsewhere — an action, a handler — under the lock.
    ///
    /// Every read in a pass agrees with the first, a body's second read and a
    /// child's through a `Binding` included, however other threads write:
    /// only a write on the main actor drops the snapshot (``setStateValue(_:)``),
    /// so a body that writes its state reads it back. A write off the main
    /// actor that lands after the first read shows from the next pass, which
    /// its report asks for: the report is posted to the main actor, so it runs
    /// after this pass, which is drawn on the main actor without a break, and
    /// the next pass has a serial of its own, so its first read takes the
    /// value afresh. Stronger than SwiftUI, whose snapshot is each body's.
    func stateValueOnMainActor() -> Value {
        let pass = StateRegistration.renderPass
        guard pass != 0 else { return lockedValue() }
        if snapshotPass == pass, let renderSnapshot { return renderSnapshot }
        let value = lockedValue()
        snapshotPass = pass
        // After the lock, letting go of the last pass's.
        renderSnapshot = value
        return value
    }

    /// The value, copied under the lock: a `@State`'s read on any thread.
    func lockedValue() -> Value {
        var value: Value?
        lock.withLock { _ in value = stored }
        // swiftlint:disable:next force_unwrapping
        return value!
    }

    /// Stores `newValue` under the lock, on any thread; what it displaces is
    /// let go of after the lock. Leaves the render pass's snapshot alone, so
    /// a pass that has read the value goes on reading what it read
    /// (``stateValueOnMainActor()``). Reports nothing: the caller does, on
    /// the main actor.
    func storeStateValue(_ newValue: Value) {
        var displaced = newValue
        lock.withLock { _ in swap(&stored, &displaced) }
    }

    /// A `@State`'s write on the main actor: stored under the lock, the
    /// render pass's snapshot dropped, so a body that writes its state reads
    /// it back, and reported as ``value``'s setter reports one.
    func setStateValue(_ newValue: Value) {
        invalidationSink?.willInvalidateRender()
        storeStateValue(newValue)
        dropSnapshot()
        reportChange()
    }

    /// Reports, on the main actor, a write ``storeStateValue(_:)`` stored off
    /// it: as ``value``'s setter reports one, but after the store, which any
    /// thread may already have read.
    func reportStoredWrite() {
        invalidationSink?.willInvalidateRender()
        // Not in a pass, whose reads go on agreeing with its first.
        if StateRegistration.renderPass == 0 { dropSnapshot() }
        reportChange()
    }

    /// Forgets the last pass's snapshot, and lets go of the value: kept until
    /// the next read in a pass, an object a `@State` no longer held lived on
    /// for as long as no body read the state.
    private func dropSnapshot() {
        snapshotPass = 0
        // Taken out first, so that the value's `deinit`, which may read this
        // very state, runs with the box in order.
        _ = renderSnapshot.take()
    }
}

// MARK: - The Box's Place

extension StateBox {
    /// Points the box's writes at `sink`, unless they point there already.
    func setInvalidationSink(_ sink: (any RenderInvalidationSink)?) {
        guard invalidationSink !== sink else { return }
        invalidationSink = sink
    }

    /// Notes that the box is kept at `identity`'s place.
    func place(at identity: ViewIdentity) {
        self.identity = identity
    }
}

/// A box ``StateStorage`` keeps, told when the storage drops it.
protocol DroppableBox: AnyObject {
    /// Notes that the storage no longer keeps the box.
    func markDropped()
}

extension StateBox: DroppableBox {
    func markDropped() {
        wasDropped = true
        // Under the lock: a `@State`'s box may be written off the main actor.
        (lockedValue() as? any StateStorageDeparting)?.storageDidDrop()
    }
}

/// An object a view keeps in ``StateStorage`` that has something to do as the
/// storage lets go of it: when its view is no longer drawn, at the end of the
/// frame that stopped drawing it, rather than whenever its last reference
/// goes, which may be frames later and promises no isolation.
///
/// A text control's handler is one: its typing leaves the app's undo manager
/// with it (`DepartedUndoSteps`).
package protocol StateStorageDeparting: AnyObject {
    /// The storage has let go of the box holding this object, and the view
    /// it was kept for makes a new one if it is drawn again.
    func storageDidDrop()
}

/// A box that counts its writes, whatever its value's type: a `StateBox`.
protocol WriteCountingBox: AnyObject {
    /// How many times its value has been written, wrapping.
    var writeCount: UInt32 { get }
}

extension StateBox: WriteCountingBox {}

/// An `@Environment`'s box found resolved for another place
/// (``StateStorage/noteDisplacedEnvironment(_:from:)``).
private struct DisplacedEnvironment {
    let box: EnvironmentBox
    let place: ViewIdentity
}
