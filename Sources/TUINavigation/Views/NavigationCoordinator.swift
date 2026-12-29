//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoordinator.swift
//
//  The rendezvous between a NavigationStack, the links inside it, and the
//  .navigationDestination modifiers that say what each pushed value shows.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - View destination token

/// The value a ``NavigationLink`` pushes when it was given a *view* to show
/// rather than a value to look up (`NavigationLink("Detail") { DetailView() }`).
///
/// The link has no data of its own to put on the path, so it pushes this token
/// and registers the view under the same id. The id is the link's own render
/// identity path, which is stable frame to frame and distinct per link — the
/// same property every default `focusID` in the framework relies on.
struct NavigationViewToken: Hashable {
    let id: String
}

// MARK: - NavigationCoordinator

/// Per-``NavigationStack`` state that has to outlive a single frame: the
/// destination registry, and the accessors for whichever path storage the
/// stack was created with.
///
/// Held by the stack in `@State` so it is one object for the stack's lifetime —
/// a `NavigationLink` rendered in frame 1 captures it, and the button action it
/// installs is still pushing onto the same path in frame 500.
///
/// `@MainActor`, unlike ``ScrollToRegistry`` which it otherwise resembles: this
/// one *builds views* (a destination is a `AnyView`-returning closure), and
/// every `View` initialiser is main-actor isolated. Both of its callers — the
/// render loop and event dispatch — are already on the main actor.
@MainActor
final class NavigationCoordinator {

    // Measured: `Tools/SwiftUIProbes/Navigation identities (H-69)/navident.out`, case 3C.
    /// Destination builders, keyed by the type a value is pushed as
    /// (``PushedNavigationValue/lookupType(of:)``), each type's ordered by the
    /// depth of the screen that declared it, the root's (`0`) first.
    ///
    /// Registered by `.navigationDestination(for:)` as it renders, and kept
    /// while its screen is on the stack: a builder must still be found on the
    /// frames where the modifier itself did not re-render, a buried screen's
    /// or a memoised root's. Forgotten when the stack no longer reaches its
    /// screen (``forgetDestinations(above:)``), as SwiftUI forgets a popped
    /// screen's.
    private var builders: [ObjectIdentifier: [DestinationBuilder]] = [:]

    /// One `.navigationDestination(for:)`, and the depth of the screen it is
    /// declared on.
    private struct DestinationBuilder {
        let depth: Int
        let build: (AnyHashable) -> AnyView
        /// Which declaration it is: ``nextDeclaration()``.
        let declaration: UInt64
    }

    /// The declarations made so far: ``nextDeclaration()``.
    private var declarations: UInt64 = 0

    /// The deepest screen any builder was declared on, so a pass that pops
    /// nothing pays nothing to forget.
    private var deepestBuilderDepth = 0

    /// Views pushed directly by `NavigationLink(destination:)`, keyed by the
    /// link's identity path, each with the pass that last registered it.
    /// Refreshed every pass the link renders — the stack renders its root and
    /// every covered screen while a screen is pushed — and swept by
    /// ``endRegistrationPass()``.
    private var viewDestinations: [String: ViewDestination] = [:]

    /// The stack's render passes, counted by ``beginRegistrationPass()``.
    private var registrationPass: UInt64 = 0

    /// Whether a registration has added a destination since the last sweep.
    private var addedSinceSweep = false

    /// What clears the app's binding for each screen a
    /// `navigationDestination(isPresented:)` or `(item:)` pushed, keyed by
    /// that screen's token id, for as long as the token is on the path.
    ///
    /// The modifier notices a pop itself while it renders, but a pop to the
    /// root takes off the screen it is written on too, and then nothing
    /// renders it: the flag stayed true, and the next visit to that screen
    /// pushed the destination straight back on. SwiftUI sets the binding back
    /// to false whatever route the pop took, so the stack does it here, at the
    /// start of its next pass (``beginRegistrationPass()``).
    ///
    /// And the other way about: a modifier in a covered lazy row is not
    /// rendered, so it cannot see the app clear its binding while the screen
    /// it pushed is up. The stack reads the binding instead
    /// (``popClearedPresentations()``).
    private var presentedBindings: [String: PresentedBinding] = [:]

    /// The binding that put a screen on the path, as the stack needs it.
    private struct PresentedBinding {
        /// Whether the binding still asks for the screen.
        let isPresented: () -> Bool
        /// Clears the binding.
        let dismiss: () -> Void
    }

    /// The screen each view destination's token was pushed over, by token id
    /// (``push(_:over:)``): what tells a destination written beside another on
    /// one screen from the screens above that screen.
    private var presentedDepths: [String: Int] = [:]

    /// A view a link registered, and the pass it was last registered in.
    private struct ViewDestination {
        let view: AnyView
        let pass: UInt64
        /// Which declaration it is: ``nextDeclaration()``.
        let declaration: UInt64
    }

    /// How many passes may go by between sweeps when nothing has been added:
    /// how long a link that left keeps its destination at most.
    static let sweepInterval: UInt64 = 64

    /// Reads the current path. Re-installed by the stack each render pass, so
    /// it always reflects the binding the stack was given this frame.
    var read: () -> [AnyHashable] = { [] }

    /// Writes the path back. See ``read``.
    var write: ([AnyHashable]) -> Void = { _ in }

    /// The depth the last render pass drew, so a pop can be told from a push.
    ///
    /// Each depth is its own focus section, and a section only gives its
    /// remembered focus back when it is *deactivated* — so the stack has to
    /// notice that it has come back UP and say which levels it left. Nothing
    /// else in the tree knows: a frame at depth 1 looks the same whether it
    /// arrived from 0 or from 2.
    var renderedDepth = 0

    /// The title each depth showed while it was the top screen, indexed by
    /// depth (0 is the root).
    ///
    /// A title is a preference — published by the screen that drew it, on
    /// the frame it drew — and the bar is drawn with the screen on top alone.
    /// So each screen's title is recorded here as it is drawn: the top's on
    /// screen, the root's and the covered screens' off it
    /// (``recordTitle(_:atDepth:buried:)``).
    ///
    /// A covered screen is drawn again when what it reads changes
    /// (``renderCovered(_:declaration:depth:at:draw:)``), so the crumbs name
    /// the screens as they are now.
    private var titlesByDepth: [String] = []

    /// The path ``titlesByDepth`` was recorded along, as the stack last drew
    /// it: the value at index `depth - 1` is the one whose screen showed the
    /// title at `depth`. See ``forgetTitles(offPath:)``.
    private var titledPath: [AnyHashable] = []

    /// The pushed screens as they were last made, by depth: see
    /// ``screen(for:atDepth:at:)``.
    var madeScreens: [Int: MadeScreen] = [:]

    /// A pushed screen, as it was last made.
    struct MadeScreen {
        let view: AnyView
        /// Which declaration made it: ``nextDeclaration()``.
        let declaration: UInt64
        /// The path it was made on: ``pathSerial``.
        let path: UInt64
    }

    /// Moves whenever the path does: which path a covered screen was rendered
    /// under (`RenderContext.keepingCoveredScreen`). See ``forgetTitles(offPath:)``.
    private(set) var pathSerial: UInt64 = 0

    /// What the stack keeps to zoom a screen in and out
    /// (``ZoomNavigationTransition``, `NavigationZoom.swift`).
    var zoom = NavigationZoomState()

    /// The top-bar items the screen on top declares, which the stack's bar
    /// draws: one object for the stack's life, so the environment value that
    /// carries it is the same every frame.
    let barItems = NavigationBarItems()

    nonisolated init() {}
}

// MARK: - Path

extension NavigationCoordinator {

    /// How many screens are pushed above the root.
    var depth: Int { read().count }

    /// The value at the top of the path, or `nil` when showing the root.
    var top: AnyHashable? { read().last }

    /// Pushes a value, showing whatever destination matches its type.
    ///
    /// A typed path binding (`NavigationStack(path: $recipes)`) can only carry
    /// values of its own element type; pushing anything else onto one is
    /// dropped by the write-back, exactly as the binding's type says it must
    /// be. Use ``NavigationPath`` when the screens are driven by more than one
    /// type of value.
    func push(_ value: AnyHashable) {
        var elements = read()
        elements.append(value)
        write(elements)
    }

    // Measured: `Tools/SwiftUIProbes/Navigation path and view destinations/navpath.out`, case B.
    /// Pushes `value`, a view destination's token, over the screen at
    /// `depth` — the root at `0` — taking off what is over that screen first,
    /// as SwiftUI does for a screen a view destination written on that screen
    /// pushes: a `navigationDestination(isPresented:)` on the root, presented
    /// while values are pushed, empties the path, and Back returns to the root.
    ///
    /// Kept: the screens right over that one that destinations written beside
    /// this one pushed, so two stacked on one view still stack, each over the
    /// other (unmeasured on SwiftUI; TUI's behaviour before, kept).
    func push(_ value: AnyHashable, over depth: Int) {
        let elements = read()
        var kept = Array(elements.prefix(depth))
        for element in elements.dropFirst(depth) {
            guard let token = element.base as? NavigationViewToken, presentedDepths[token.id] == depth else { break }
            kept.append(element)
        }
        kept.append(value)
        if let token = value.base as? NavigationViewToken { presentedDepths[token.id] = depth }
        write(kept)
    }

    /// Records the title `depth` is showing, for later crumbs.
    ///
    /// Whatever is on top reports each frame. The root and the covered screens
    /// report off-screen, `buried`, on the frames they are drawn, and are
    /// remembered from the last of those.
    ///
    /// Which is why a *changed* title from the screen on top drops the depths
    /// above it and an unchanged one does not. A change there means a different
    /// screen is at that depth, so the names below it in the trail describe
    /// screens the user never opened. An unchanged one is just a screen
    /// re-reporting itself, as the one on top does every frame; truncating on that
    /// would erase the middle of the trail before anything could read it.
    ///
    /// A `buried` report — the root's or a covered screen's, drawn off-screen,
    /// or a collapsed split's column behind the one on top — cannot mean a
    /// different screen: what is at a buried depth is fixed by the path above it. So its title, changed,
    /// is replaced where it stands. Read as a different screen, a root titled
    /// "Inbox (4)" turning "Inbox (5)" dropped every depth above it, and the
    /// middle of the trail came back as "…".
    func recordTitle(_ title: String, atDepth depth: Int, buried: Bool = false) {
        if depth < titlesByDepth.count {
            guard titlesByDepth[depth] != title else { return }
            if buried {
                titlesByDepth[depth] = title
                return
            }
            titlesByDepth.removeSubrange(depth...)
        }
        while titlesByDepth.count < depth { titlesByDepth.append("") }
        titlesByDepth.append(title)
    }

    /// Forgets the titles of the screens that are no longer on `path`, the
    /// stack's path this pass: every depth from the first whose value is not
    /// the one its title was recorded for.
    ///
    /// The middle of the trail is remembered, not reported
    /// (``recordTitle(_:atDepth:buried:)``), and a title was dropped only
    /// when the screen on top reported another at its own depth. So a path
    /// that was replaced kept the names of the screens it had held: back at
    /// the root after Inbox › Work › Budget, a jump to `[home, holiday]`
    /// drew Inbox › Work › Holiday, and its Work crumb went to Home. A depth
    /// with no title is drawn as `…`, which is all that is known of a screen
    /// that has not been seen.
    ///
    /// Only the stack, or a collapsed split view, calls it, once a pass, with the path it is about to
    /// draw. A value replaced where it stands is the same screen
    /// (`NavigationScreen`), which reports its title again when it is drawn.
    func forgetTitles(offPath path: [AnyHashable]) {
        defer { titledPath = path }
        var kept = 0
        while kept < path.count, kept < titledPath.count, path[kept] == titledPath[kept] { kept += 1 }
        if kept < max(path.count, titledPath.count) {
            pathSerial &+= 1
            madeScreens = madeScreens.filter { $0.key <= path.count }
        }
        // The root's title, and those of the first `kept` screens over it.
        guard titlesByDepth.count > kept + 1 else { return }
        titlesByDepth.removeSubrange((kept + 1)...)
    }

    /// The remembered titles from the root up to (and including) `depth`.
    func titles(upTo depth: Int) -> [String] {
        Array(titlesByDepth.prefix(depth + 1))
    }

    /// Pops `count` screens, stopping at the root. A count of none, or of
    /// fewer, pops nothing.
    func pop(_ count: Int = 1) {
        var elements = read()
        guard count > 0, !elements.isEmpty else { return }
        elements.removeLast(min(count, elements.count))
        write(elements)
    }

    /// Pops back to the screen at `depth`, the root's being `0`, and does
    /// nothing where the path is already that short.
    ///
    /// What a crumb does. It is drawn for the path of its frame and pressed
    /// later, and the path may have shortened between: two Escapes and the
    /// Return that presses the crumb can be read together, before any frame
    /// is drawn, and an app may take screens off from a task. Worked out as a
    /// count from the depth the crumb was drawn for, that was a pop of fewer
    /// than no screens, which `Array.removeLast(_:)` traps on.
    func pop(toDepth depth: Int) {
        pop(self.depth - max(0, depth))
    }
}

// MARK: - Focus sections

extension NavigationCoordinator {
    /// Activates the focus section for `depth`, deactivating any deeper ones
    /// this navigation had entered — deepest first, so each level hands its
    /// focus back up the way it was given.
    ///
    /// `sectionID` names each depth's section, or gives `nil` for a depth with
    /// none of its own: a stack's root is ordinary page content and belongs in
    /// whatever section the page is already using, which is also where the
    /// deepest `deactivateSection` reverts to.
    ///
    /// - Returns: the section the screen at `depth` should register in, or
    ///   `nil` where `sectionID` gives none.
    func enterSection(depth: Int, context: RenderContext, sectionID: (Int) -> String?) -> String? {
        let focusManager = context.environment.focusManager
        // Not while rendering as a modal's dimmed backdrop: that pass carries a
        // THROWAWAY focus manager, so the deactivation would land on an object
        // nobody reads — and consuming `renderedDepth` here would spend the
        // trigger, so the real manager would never hear about the pop at all.
        // The page under a presentation is not navigating; it is a picture.
        guard let focusManager, !focusManager.isBackdrop else { return nil }
        if renderedDepth > depth {
            for deeper in stride(from: renderedDepth, to: depth, by: -1) {
                if let id = sectionID(deeper) { focusManager.deactivateSection(id: id) }
            }
        }
        let pushed = renderedDepth < depth
        renderedDepth = depth
        guard let id = sectionID(depth) else { return nil }
        // Registration is per-frame presence: sections are rebuilt every pass,
        // so the section has to be declared again each time or its controls
        // have nowhere to register. For the same reason it is declared to any
        // value-memoizing ancestor, as `.focusSection` declares its own: a
        // navigation served from the cache registers no section at all.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        focusManager.registerSection(id: id, inside: context.environment.activeFocusSectionID)
        // Activation is NOT. It is a transition — it remembers the section it
        // leaves, drops the focus, and restores this one's memory — so calling
        // it every frame while something else is active (an alert or sheet
        // presented FROM a pushed screen) took the focus back from it on every
        // pass: the dialog's control was focused for under a frame, a field in
        // it was torn down and restarted continuously, and the render loop
        // spun at the frame cap for as long as the dialog was up.
        // A push a click on a button made gives the focus back on the pop to
        // where it was before the click (owner ruling NR-CLICKFOCUS (a)).
        if pushed { focusManager.activateSection(id: id, revertsClickFocus: true) }
        return id
    }
}

// MARK: - Destinations

extension NavigationCoordinator {

    /// Registers the view to show for pushed values of the type `type`
    /// identifies, read as `D`, declared on the screen at `depth` (the root's
    /// is `0`). It replaces the one that screen declared before, and stands
    /// beside the other screens' (``destination(for:atDepth:)``).
    func register<D: Hashable>(_ type: ObjectIdentifier, depth: Int, builder: @escaping (D) -> AnyView) {
        let entry = DestinationBuilder(
            depth: depth,
            build: { erased in
                guard let value = erased.base as? D else { return AnyView(EmptyView()) }
                return builder(value)
            },
            declaration: nextDeclaration())
        // In place: a type has one entry per declaring screen, nearly always one.
        if let index = builders[type]?.firstIndex(where: { $0.depth == depth }) {
            builders[type]?[index] = entry
            return
        }
        builders[type, default: []].append(entry)
        builders[type]?.sort { $0.depth < $1.depth }
        deepestBuilderDepth = max(deepestBuilderDepth, depth)
    }

    /// Forgets the destinations declared on screens deeper than `depth`, the
    /// stack's depth this pass: those screens have been popped.
    ///
    /// Only the stack calls it, where every screen states its depth. A value
    /// replaced at a depth in one action keeps its screen (`NavigationScreen`),
    /// and so keeps what that screen declared until it renders again.
    func forgetDestinations(above depth: Int) {
        guard deepestBuilderDepth > depth else { return }
        deepestBuilderDepth = depth
        for (type, entries) in builders where entries.contains(where: { $0.depth > depth }) {
            let kept = entries.filter { $0.depth <= depth }
            builders[type] = kept.isEmpty ? nil : kept
        }
    }

    /// A number for a destination a screen's body has just declared, unlike
    /// every other's: while it stands, the destination is the same closure or
    /// view, holding the same values.
    func nextDeclaration() -> UInt64 {
        declarations &+= 1
        return declarations
    }

    /// Registers the view a `NavigationLink(destination:)` pushes, declared as
    /// `declaration`: a new one, unless a memo is making the registration again.
    func register(viewDestination: AnyView, forToken id: String, as declaration: UInt64) {
        let entry = ViewDestination(view: viewDestination, pass: registrationPass, declaration: declaration)
        if viewDestinations.updateValue(entry, forKey: id) == nil { addedSinceSweep = true }
    }

    /// How many view destinations are registered. For tests: a number that
    /// only grows is a leak.
    var viewDestinationCount: Int { viewDestinations.count }

    /// Starts one of the stack's render passes: the links in it register
    /// under this pass.
    func beginRegistrationPass() {
        registrationPass &+= 1
        guard !presentedBindings.isEmpty else { return }
        popClearedPresentations()
        dismissPoppedPresentations()
    }

    /// Remembers how to read and to clear the binding that put token `id` on
    /// the path. See ``presentedBindings``.
    func trackPresentation(token id: String, isPresented: @escaping () -> Bool, dismiss: @escaping () -> Void) {
        presentedBindings[id] = PresentedBinding(isPresented: isPresented, dismiss: dismiss)
    }

    /// Forgets token `id`'s binding: its modifier saw the screen go itself.
    func untrackPresentation(token id: String) {
        presentedBindings[id] = nil
        presentedDepths[id] = nil
    }

    /// Takes off the path the lowest tracked screen whose binding the app has
    /// cleared, and with it the screens above, as the modifier does when it
    /// renders: a screen reached through one that is gone goes too.
    ///
    /// The modifier is the only other thing that turns a cleared binding into
    /// a pop, and it sees one only in a frame it is rendered in: not in a
    /// covered lazy row, and on a pushed screen not at all before the stack
    /// drew its covered screens. A "Done" button there that set the flag to
    /// false did nothing, and nor did the app clearing it after a save.
    ///
    /// The binding is read in the frame's walk, so one kept in an observable
    /// model asks for a frame when it changes, as any binding read there does.
    private func popClearedPresentations() {
        let path = read()
        let cleared = path.firstIndex { value in
            guard let token = value.base as? NavigationViewToken, let binding = presentedBindings[token.id]
            else { return false }
            return !binding.isPresented()
        }
        if let cleared { pop(path.count - cleared) }
    }

    /// Clears the binding of every tracked screen that is no longer on the
    /// path, by whatever route it left.
    private func dismissPoppedPresentations() {
        var onPath: Set<String> = []
        for value in read() {
            if let token = value.base as? NavigationViewToken { onPath.insert(token.id) }
        }
        let popped = presentedBindings.filter { !onPath.contains($0.key) }
        for (id, binding) in popped {
            presentedBindings[id] = nil
            binding.dismiss()
        }
    }

    /// Ends the pass ``beginRegistrationPass()`` started, dropping the view
    /// destinations no link registered in it, unless their token is on the
    /// path: a link in a covered lazy row is not rendered, yet the screen it
    /// pushed, and popping back to it, need its view.
    ///
    /// Every link that ever drew used to stay registered for the stack's life,
    /// holding its destination view and whatever that captured: a list of
    /// links over changing data grew by a view per row it ever showed.
    ///
    /// Swept when a pass added a destination, which is the only way the table
    /// grows, and otherwise once every ``sweepInterval`` passes for the links
    /// that left, so a steady frame pays nothing proportional to the table.
    /// A link served from a memo registers again from the memo's effect
    /// journal (`NavigationLink`), so it is not taken for gone. One on a
    /// covered screen that rests is, unless its view is on the path: its screen
    /// is drawn again, and the link with it, before anybody can press it.
    func endRegistrationPass() {
        guard addedSinceSweep || registrationPass.isMultiple(of: Self.sweepInterval) else { return }
        addedSinceSweep = false
        var onPath: Set<String> = []
        for value in read() {
            if let token = value.base as? NavigationViewToken { onPath.insert(token.id) }
        }
        var gone: [String] = []
        for (id, entry) in viewDestinations where entry.pass != registrationPass && !onPath.contains(id) {
            gone.append(id)
        }
        for id in gone {
            viewDestinations[id] = nil
        }
    }

    // Measured: `Tools/SwiftUIProbes/Navigation identities (H-69)/navident.out`, case 3A.
    /// The view for a pushed value, or `nil` when nothing has claimed its type.
    ///
    /// `depth` is where the value's screen is: only the destinations declared
    /// below it can show it, and of those the one closest to the root does, as
    /// in SwiftUI, which warns that "only the destination declared closest to
    /// the root view of the stack will be used".
    /// The root renders first each pass, so the screen's, declared after it,
    /// used to win, and always did over a root served from its memo.
    ///
    /// A `nil` here is the navigation equivalent of a broken link: the value is
    /// on the path but no `.navigationDestination(for:)` for its type has ever
    /// rendered. The stack shows an empty screen with a working back button
    /// rather than dropping the value, so the app stays navigable.
    func destination(for value: AnyHashable, atDepth depth: Int = .max) -> AnyView? {
        declared(for: value, atDepth: depth)?.view
    }

    /// ``destination(for:atDepth:)``, and which declaration made it.
    func declared(for value: AnyHashable, atDepth depth: Int) -> (view: AnyView, declaration: UInt64)? {
        if let token = value.base as? NavigationViewToken {
            return viewDestinations[token.id].map { ($0.view, $0.declaration) }
        }
        // By the type the value was pushed as, not its own, as SwiftUI's
        // stack finds it (`PushedNavigationValue`).
        let pushed = PushedNavigationValue.value(of: value)
        guard let closest = builders[PushedNavigationValue.lookupType(of: value)]?.first, closest.depth < depth
        else { return nil }
        return (closest.build(pushed), closest.declaration)
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// The enclosing ``NavigationStack``'s coordinator: the path the links
    /// inside push onto, and the registry `.navigationDestination(for:)` fills
    /// in. `nil` outside any stack, which is what makes a `NavigationLink`
    /// there inert rather than a crash.
    ///
    /// Kept in the substrate's `.navigationCoordinator` slot
    /// (``FeatureObjectSlot``), which detaching an environment clears.
    var navigationCoordinator: NavigationCoordinator? {
        get { self[featureObject: .navigationCoordinator] as? NavigationCoordinator }
        set { self[featureObject: .navigationCoordinator] = newValue }
    }

    private struct NavigationScreenDepthKey: EnvironmentKey {
        static let defaultValue: Int? = nil
    }

    /// Which screen of the enclosing ``NavigationStack`` this is: `0` on its
    /// root, the screen's place on the path above it. `nil` outside a stack's
    /// screens. A view destination written here puts its screen over this one
    /// (`NavigationCoordinator.push(_:over:)`).
    var navigationScreenDepth: Int? {
        get { self[NavigationScreenDepthKey.self] }
        set { self[NavigationScreenDepthKey.self] = newValue }
    }
}
