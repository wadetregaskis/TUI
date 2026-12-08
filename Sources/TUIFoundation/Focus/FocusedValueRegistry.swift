//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusedValueRegistry.swift
//
//  What `.focusedValue(_:_:)` and `.focusedSceneValue(_:_:)` publish, kept
//  across frames on the focus manager, and what `@FocusedValue` reads back for
//  wherever the focus is.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// The focused-value tables published this frame and last, and the reading
/// of them for a focus location.
///
/// ## Which value a reader sees
///
/// A value published with `.focusedValue` is seen while the focus is on the
/// publishing view or inside it; one published with `.focusedSceneValue` is
/// seen wherever the focus is. Where several publish one key, the one closest
/// to the focus wins — the deepest publisher on the focus's path — and failing
/// any on the path, the scene value published first in the tree.
///
/// ## Why last frame's tables, and the second frame
///
/// A reader is usually NOT an ancestor of the focused control — a detail pane
/// beside a list, a status line above it — so it may render before the view
/// that publishes what it reads. A table filled only by this frame's walk would
/// read empty to every reader drawn ahead of its publisher. So a read answers
/// from this walk's tables where the publisher has posted, and from last
/// frame's where it has not yet.
///
/// That is right unless a publisher's value changed this frame after a reader
/// read the old one, or the publisher published nothing this frame — it was
/// removed, or it publishes `nil` — and a reader read what it published last.
/// Every table handed to a reader during a render is kept, and at the end of
/// the pass the reading is repeated against this frame's walk alone, at the
/// frame's final focus: if any differs, ``requestFrame`` asks for one more
/// frame, which reads what this one published. The repeat reads the walk
/// alone, NOT last frame's tables beneath it as a reader does: through those,
/// a publisher gone this frame still answered with its old value, the check
/// agreed with every reader that had read it, and nothing asked for the frame
/// that shows it gone (a menu item enabled by it stayed enabled until some
/// other event drew a frame). A value that cannot be compared
/// (a closure, a `Binding`) counts as unchanged while the same view publishes
/// it — so the check cannot ask for frames forever over a closure rebuilt each
/// render — and it is read through at the moment it is used anyway.
package final class FocusedValueRegistry {
    /// One modifier's publication. Two modifiers on one view render at one
    /// identity, so a publication is keyed by its kind as well.
    private struct Key: Hashable {
        let identity: ViewIdentity
        let isScene: Bool
    }

    private struct Publication {
        let table: FocusedValues
        let identity: ViewIdentity
        let isScene: Bool
        /// The order it was published in, within its walk.
        let order: Int
    }

    /// The last pass's final walk.
    private var previous: [Key: Publication] = [:]

    /// This walk's, so far.
    private var current: [Key: Publication] = [:]

    /// Publications made so far this walk.
    private var order = 0

    /// Whether a walk is in progress: a read outside one (an event closure)
    /// is not kept for the end-of-pass check.
    private var isRendering = false

    /// The tables handed to readers this walk, each kept once in a row.
    private var reads: [FocusedValues] = []

    // FOCUS-10.
    /// The last reading ``tableAtTheFocus()`` made, and the focus it was made
    /// at — the menu-open focus while a menu is open
    /// (`FocusManager.focusedValuesIdentity`), so a menu opening or closing
    /// cannot be answered for the other's focus.
    ///
    /// A reading changes only when a publication does or the focus moves, and
    /// every read made one afresh: it merged this walk's publications over
    /// the last pass's, filtered and sorted them, and overlaid every table —
    /// for every reader, every frame. Dropped by whatever changes
    /// either set of publications: ``post(_:by:isScene:)``, ``beginWalk()``,
    /// ``carryWalkForward()`` and ``endPass(focusedAt:)``.
    ///
    /// Kept outside a walk too, for the reads an event's closures make, and
    /// never wrong for it: a hit was made in the same state, so while
    /// rendering it is already the last of ``reads``.
    private var reading: (focus: ViewIdentity?, table: FocusedValues)?

    /// How many readings ``tableAtTheFocus()`` made rather than kept, for the
    /// tests that hold it to one per change.
    private(set) var readingsMade = 0

    /// The manager that made this registry, whose focus every reading follows
    /// (``tableAtTheFocus()``). Weak: the manager holds the registry.
    ///
    /// Not the manager a reader renders under. A view drawn as a backdrop —
    /// the page beneath a sheet, a `.dimmed()` view — renders under a
    /// throwaway manager that reads this registry too
    /// (`RenderContext.isolatedForBackground()`) and focuses nothing. Read at
    /// ITS focus, such a reader was handed the scene values alone, while the
    /// end of the pass repeated every reading at this manager's focus: with a
    /// focused value published on the focus's path, every pass found the
    /// backdrop's reading stale and asked for another frame, and the app never
    /// idled while the sheet was up. A backdrop reads what a live reader
    /// reads, as a class property's reader does, which never takes a
    /// backdrop's manager (`PropertyWalk.SharedStores`).
    weak var owner: FocusManager?

    /// Asks the app for another frame. Wired by the run loop; a test drives
    /// its own frames.
    package var requestFrame: (() -> Void)? { get { _requestFrame } set { _requestFrame = newValue } }

    /// ``requestFrame``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _requestFrame: (() -> Void)?

    /// Starts a walk of the view tree: what it publishes replaces, view by
    /// view, what the last pass published.
    func beginWalk() {
        current.removeAll(keepingCapacity: true)
        reads.removeAll(keepingCapacity: true)
        reading = nil
        order = 0
        isRendering = true
    }

    /// Records `table`, published by the modifier rendered at `identity`.
    ///
    /// Two modifiers of one kind on one view meet here at one identity; the
    /// later of them is the inner one, nearer the view, and its value for a
    /// key both name wins.
    ///
    /// An empty table — a modifier publishing `nil` — is recorded too: it
    /// stands in this walk for what the same modifier published last frame,
    /// so a reader drawn after it reads nothing there at once, rather than
    /// last frame's value until the frame the end of the pass asks for.
    func post(_ table: FocusedValues, by identity: ViewIdentity, isScene: Bool) {
        reading = nil
        let key = Key(identity: identity, isScene: isScene)
        let stamped = table.published(by: identity)
        if let existing = current[key] {
            var merged = existing.table
            merged.overlay(stamped)
            current[key] = Publication(
                table: merged, identity: identity, isScene: isScene, order: existing.order)
        } else {
            order += 1
            current[key] = Publication(
                table: stamped, identity: identity, isScene: isScene, order: order)
        }
    }

    /// The values a reader sees, for wherever the focus is now: the focus of
    /// the manager this registry belongs to (``owner``), the focus
    /// ``endPass(focusedAt:)`` repeats the reading at — and while a menu is
    /// open, the focus it was opened over (`FocusManager.focusedValuesIdentity`).
    func tableAtTheFocus() -> FocusedValues {
        let focus = owner?.focusedValuesIdentity
        if let reading, reading.focus == focus { return reading.table }
        readingsMade &+= 1
        var publications = previous
        publications.merge(current) { _, new in new }
        let table = Self.resolve(publications, focusedAt: focus)
        if isRendering, reads.last != table { reads.append(table) }
        reading = (focus, table)
        return table
    }

    /// Lets what the walk just made published answer the readers of the walk
    /// made again in its place, ahead of their publishers, over what the last
    /// pass published: the walk after a Tab into a lazy stack, which found the
    /// row the focus goes on to and drew it, publishing its values, before
    /// the frame is walked again with the focus there
    /// (`FocusManager.resolveEdgeArrival()`). Read from the last pass's alone,
    /// a reader drawn above the row read nothing for it, and only the frame
    /// after showed its value.
    func carryWalkForward() {
        previous.merge(current) { _, new in new }
        reading = nil
    }

    /// Ends the pass: keeps what its last walk published, and asks for one
    /// more frame if a reader was handed something the frame then changed,
    /// or something no publisher published this frame (the type's notes).
    func endPass(focusedAt focused: ViewIdentity?) {
        isRendering = false
        let final = Self.resolve(current, focusedAt: focused)
        let stale = reads.contains { $0 != final }
        previous = current
        current = [:]
        reads.removeAll()
        reading = nil
        if stale { requestFrame?() }
    }

    /// The reading of `publications` at `focused` — see the type's notes.
    private static func resolve(_ publications: [Key: Publication], focusedAt focused: ViewIdentity?)
        -> FocusedValues
    {
        var table = FocusedValues()
        guard !publications.isEmpty else { return table }
        // Scene values, the first published winning: overlaid last to first.
        for publication in publications.values.filter(\.isScene).sorted(by: { $0.order > $1.order }) {
            table.overlay(publication.table)
        }
        guard let focused else { return table }
        // The focus's path, outermost first so the innermost wins; at one
        // identity a focused value over a scene value.
        let path = publications.values.filter {
            $0.identity == focused || $0.identity.isAncestor(of: focused)
        }
        for publication in path.sorted(by: outermostFirst) {
            table.overlay(publication.table)
        }
        return table
    }

    private static func outermostFirst(_ lhs: Publication, _ rhs: Publication) -> Bool {
        if lhs.identity.depth != rhs.identity.depth { return lhs.identity.depth < rhs.identity.depth }
        return lhs.isScene && !rhs.isScene
    }
}
