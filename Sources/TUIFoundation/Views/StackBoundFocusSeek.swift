//  🖥️ TUI — A Terminal UI framework for Swift
//  StackBoundFocusSeek.swift
//
//  A `@FocusState` binding set to a row a windowed column has not built
//  (WINDOWED-FIX (4), parity with measured SwiftUI), and a `.defaultFocus`
//  naming one (DEFAULTFOCUS-FAR). The binding names a value, not a control:
//  the control bound to it is known only once it has drawn
//  (`FocusManager.registerFocusBinding`), so the value waits as a pending one
//  (``FocusManager/pendingFocusValues``) for a pass or two and is then
//  forgotten, and a default has its one shot on the pass it is declared
//  (``FocusManager/unresolvedDefaultFocusValues``) and is then spent. SwiftUI's grouped form, which builds every row, focuses
//  the row and scrolls it into view, and its eager stack focuses it
//  (measured, `Tools/SwiftUIProbes/Focus state on rows off screen`); TUI's
//  drawn whole do both. Windowed, the row was never drawn, so the focus
//  stayed where it was. A column the framework windows where SwiftUI draws
//  every row — a grouped form's, a `GroupBox`'s, any that is not an app's
//  `LazyVStack` — where a control bound to the same `@FocusState` drew last
//  frame, now looks for the row as Tab looks for the next one: each
//  row drawn against a scratch focus manager until one binds the pending
//  value; that row is then drawn for the ring, so its control registers, the
//  value focuses it, and the scroll view reveals the focus.
//
//  An app's `LazyVStack` and `LazyHStack` look too (LAZY-1206 B, approved
//  by the owner 2026-12-07), where SwiftUI's lazy stack does not make the row
//  and the focus stays where it was (the same probe). First the row whose
//  `ForEach` data id is the value, found by the keys alone as a `scrollTo`
//  finds it, and only that row built. Where it does not bind the value, a
//  search of every row, out from the window, a few milliseconds of it on
//  each frame (``FocusManager/lazySearchSlice``) while the frames go on drawing, until
//  it finds the row or has looked at them all (B2, the owner 2026-12-07:
//  better to take a while than to fail only sometimes). The value waits for
//  it (``FocusManager/keepPendingFocusValue(ofStore:write:)``, a default
//  ``FocusManager/keepHoldingDefaultFocus(ofStore:)``). A newer write
//  replaces the search; any move of the focus since it began, by a key, a
//  click, the pointer or the app (``FocusManager/focusChoiceGeneration``),
//  ends it, so a late find never takes the focus from where it was put. A
//  search that found nothing is remembered by the value and the rows'
//  version and count (`StackWindowState.boundFocusMisses`), so a stale value
//  costs its search once. The rows a search draws keep none of the state
//  their drawing made (``StateStorage/beginThrowawayDraw()``): kept, a
//  search of 100,001 rows left 230 MB of it. A default whose store no
//  control has registered for yet waits a pass first
//  (``FocusManager/holdDefaultFocus(ofStore:)``), so a default on a control
//  outside the stack sends no stack searching.
//
//  A default is looked for the same way, on its one pass: drawn whole, the
//  column registers the default's control before the pass ends, and the
//  default focuses it there (``FocusManager/endRenderPass()``), with no other
//  control focused on the way, since the first control does not take the
//  focus by itself while a default waits. Windowed, the row was not drawn,
//  the shot was spent on nothing, and the first control took the focus.
//  Where SwiftUI applies a default, it reaches a row off screen exactly where
//  a `@FocusState` write does: its grouped form, `GroupBox` and eager stack,
//  not its lazy stack (measured,
//  `Tools/SwiftUIProbes/Default focus on rows off screen`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// A value a windowed column looks for among its rows
/// (``_VStackCore/boundFocusToSeek(context:)``): its store, the value, and
/// whether it is a `.defaultFocus`'s rather than a `@FocusState` write's; for
/// a write, the pass it was made on, which tells one write from the next.
struct BoundFocusSeek {
    let store: String
    let value: AnyHashable
    let isDefault: Bool
    var write: UInt64?

    /// Whether `seeking` still holds an entry for this store and value.
    func isSought(in seeking: [Self]) -> Bool {
        seeking.contains { $0.store == store && $0.value == value }
    }
}

@MainActor extension _VStackCore {
    // A method, not a closure in `boundFocusRows`'s nested `draw`: Swift 6.3's
    // region isolation at -O calls the nested function's capture of `child`
    // a data race there (as CI-127's capture was).
    /// Draws `row` as a probe draws one, its volatile reads going to a
    /// tracker of its own rather than the pass's.
    private func renderProbe(_ row: ChildView, width: Int, height: Int, context: RenderContext) {
        _ = context.withVolatileReadTracker(VolatileReadTracker()) {
            row.render(width: width, height: height, context: $0)
        }
    }

    /// The values waiting for a control bound to them to draw that this
    /// column looks for among its rows, each with its store: a `@FocusState`
    /// value set before its control drew (``FocusManager/pendingFocusValues``)
    /// and a `.defaultFocus` value not yet applied
    /// (``FocusManager/unresolvedDefaultFocusValues``), of a store some
    /// control drawn inside this column is bound to
    /// (``FocusManager/bindsControl(ofStore:inSubtreeAt:)``). A store whose
    /// controls are all elsewhere — a sheet's field the sheet's `onAppear`
    /// focuses — sends no column of thousands of rows walking them; nor does a
    /// default whose control has drawn outside this column. A default whose
    /// store has no control registered yet, on the first pass its scope draws,
    /// where this column's own rows have not registered by the time it looks,
    /// is looked for in every column: once, on that pass (an app's lazy stack
    /// a pass later, ``boundFocusRows(count:child:lazy:width:rowHeight:context:)``).
    /// Empty, the one check a frame with nothing waiting pays.
    func boundFocusToSeek(context: RenderContext) -> [BoundFocusSeek] {
        guard !context.isMeasuring, let focusManager = context.environment.focusManager,
            !focusManager.pendingFocusValues.isEmpty || focusManager.hasUnresolvedDefaultFocus
        else { return [] }
        let path = context.identity.path
        var seeking: [BoundFocusSeek] = []
        for (store, pending) in focusManager.pendingFocusValues
        where focusManager.bindsControl(ofStore: store, inSubtreeAt: path) {
            seeking.append(
                BoundFocusSeek(store: store, value: pending.value, isDefault: false, write: pending.generation))
        }
        // A default has its shot on the pass it is declared, which is often the
        // first its controls draw in: none has registered yet, so where they
        // are is not known, and a column looks unless they are known elsewhere.
        for (store, value) in focusManager.unresolvedDefaultFocusValues
        where (!focusManager.bindsAnyControl(ofStore: store)
            || focusManager.bindsControl(ofStore: store, inSubtreeAt: path))
            && !focusManager.bindsFocus(store: store, value: value, outsideSubtreeAt: path)
        {
            seeking.append(BoundFocusSeek(store: store, value: value, isDefault: true))
        }
        return seeking
    }

    /// Whether this column looks for a row now (``boundFocusToSeek(context:)``).
    func hasBoundFocusToSeek(context: RenderContext) -> Bool {
        !boundFocusToSeek(context: context).isEmpty
    }

    /// The rows among `count` whose drawing binds a value waiting for its
    /// control (``boundFocusToSeek(context:)``), in order, or none when no row
    /// does or nothing waits. Each row is drawn as the ring's probe draws one
    /// (``nearestFocusableRow(from:direction:within:cap:child:width:rowHeight:isolated:)``):
    /// against a scratch focus manager, its key channels and lifecycle
    /// throwaways, so nothing it draws is seen, runs an `onAppear` or takes the
    /// focus. A walk of the rows up to the last one bound, or all of them when
    /// a value binds none, only on the pass or two a value waits.
    ///
    /// An app's lazy stack, which may hold a million rows, looks otherwise
    /// (`lazy`): first the row a value is the `ForEach` data id of, found by
    /// the keys alone; then, for what that row did not bind, a search of the
    /// rows out from the window, ``FocusManager/lazySearchSlice`` of it a pass, the
    /// value kept waiting and the column drawn again on the next pass until
    /// the search finds the row, has looked at every row (remembered,
    /// ``StackWindowState/boundFocusMisses``; over rows that changed while it
    /// looked, a second time round at most), or the focus moves; and a
    /// default waits a pass where no control of its store has registered
    /// (``holdingUnplacedDefaults(_:context:)``). The rows looked at and not
    /// kept keep no state.
    func boundFocusRows(
        count: Int, child: (Int) -> ChildView, lazy: LazyFocusSeek?, width: Int, rowHeight: (Int) -> Int,
        context: RenderContext
    ) -> [Int] {
        var seeking = boundFocusToSeek(context: context)
        guard !seeking.isEmpty else { return [] }
        let scratch = FocusManager()
        scratch.suppressesAutoFocus = true
        var probing = probeContext(context)
        probing.environment.focusManager = scratch
        var rows: [Int] = []
        /// Draws row `ordinal` against the scratch manager, keeping it if it
        /// binds a value still sought, and otherwise none of the state its
        /// drawing made.
        func draw(_ ordinal: Int) {
            context.stateStorage?.beginThrowawayDraw(cache: context.renderCache)
            renderProbe(child(ordinal), width: width, height: rowHeight(ordinal), context: probing)
            let waiting = seeking.count
            seeking.removeAll { scratch.bindsFocus(store: $0.store, value: $0.value) }
            let binds = seeking.count < waiting
            if binds { rows.append(ordinal) }
            context.stateStorage?.endThrowawayDraw(keeping: binds, cache: context.renderCache)
        }
        guard isLazyContainer, let lazy, let focusManager = context.environment.focusManager else {
            for ordinal in 0..<count {
                guard !seeking.isEmpty else { break }
                draw(ordinal)
            }
            return rows
        }
        // A value a search found no row for, over the same rows, is looked
        // for no further: not even the id's row, whose key a miss reads past
        // every row's.
        seeking.removeAll { seek in
            lazy.miss(seek, count: count).map { lazy.state.boundFocusMisses[seek.store] == $0 } ?? false
        }
        // An app's lazy stack first draws the row each value is the `ForEach`
        // data id of: the usual idiom, `.focused($focus, equals: item.id)`,
        // binds the row keyed by the value, so one row is built and nothing
        // walked.
        // Only on a search's first pass, and its first over other rows: the
        // row has been drawn then, and a value that is no row's id reads
        // every row's key to say so, which a search did again on each of its
        // frames.
        var located: Set<Int> = []
        if let locate = lazy.locate {
            let starting = seeking.filter { seek in
                lazy.state.boundFocusSearches[seek.store].map {
                    !($0.isFor(seek) && $0.isOver(count: count, version: lazy.version))
                } ?? true
            }
            for ordinal in Set(starting.compactMap { locate(Self.idKey(of: $0.value)) }).sorted() where ordinal < count {
                located.insert(ordinal)
                draw(ordinal)
            }
        }
        seeking = holdingUnplacedDefaults(seeking, context: context)
        // A search for what no longer waits here is over: found, replaced or
        // dropped. Not one whose rows changed, which goes on over them
        // (`LazyFocusSeek.search(for:count:choice:)`).
        lazy.state.boundFocusSearches = lazy.state.boundFocusSearches.filter { store, search in
            seeking.contains { $0.store == store && search.isFor($0) }
        }
        // Then a search for each value, out from the window, a slice a pass.
        for seek in seeking {
            guard seek.isSought(in: seeking) else { continue }
            var search = lazy.search(for: seek, count: count, choice: focusManager.focusChoiceGeneration)
            // The focus moved since the search began: whoever moved it chose,
            // and a late find must not take it from there.
            guard search.choice == focusManager.focusChoiceGeneration else {
                lazy.state.boundFocusSearches[seek.store] = nil
                if let write = seek.write { focusManager.dropPendingFocusValue(ofStore: seek.store, write: write) }
                continue
            }
            // One slice a pass, however often the pass draws the column.
            if search.pass != focusManager.focusRenderGeneration {
                search.pass = focusManager.focusRenderGeneration
                var slice = focusManager.lazySearchSlice.start()
                while seek.isSought(in: seeking), slice.goesOn(), let ordinal = search.ordinals.next() {
                    guard !located.contains(ordinal) else { continue }
                    draw(ordinal)
                }
            }
            settle(search, of: seek, found: !seek.isSought(in: seeking), lazy: lazy, count: count, context: context)
        }
        return rows
    }

    /// Where `search` for `seek` stands once its slice for this pass is
    /// looked at: over if `found`; over and remembered if every row has been
    /// looked at; otherwise kept for the next pass, the value kept waiting
    /// for it and the column drawn again then, which a memo would otherwise
    /// serve as it was.
    private func settle(
        _ search: LazyFocusSearch, of seek: BoundFocusSeek, found: Bool, lazy: LazyFocusSeek, count: Int,
        context: RenderContext
    ) {
        var search = search
        if !found, search.ordinals.isExhausted, search.rowsChanged, !search.isSecondLap {
            // Every row looked at, but not all of them as they are now: a
            // change above a row moves it, perhaps to where the search had
            // been. Once more round, then, from the window. The focus's moves
            // are still counted from the search's beginning.
            //
            // Once, and no more: that lap is a whole one of the rows as they
            // were when it set out and of every row added since, and a value
            // it finds no row for is dropped, whatever the rows did meanwhile.
            // Taken again for as long as the rows changed, a value no row
            // binds was looked for lap after lap over a log that never stops
            // growing, a slice and a frame on every pass, for good. The bound
            // is the data's: each row at most twice. A row that comes to bind
            // the value after that is not focused; the app writes it again.
            search.rowsChanged = false
            search.isSecondLap = true
            search.ordinals = lazy.ordinals(count: count)
        }
        if found {
            lazy.state.boundFocusSearches[seek.store] = nil
        } else if search.ordinals.isExhausted {
            // Every row looked at: no row binds it while the rows stay the
            // same. Rows with no data signature, which may change unseen,
            // remember nothing; nor does a lap the rows changed under, which
            // did not look at every row as it now is.
            lazy.state.boundFocusSearches[seek.store] = nil
            lazy.state.boundFocusMisses[seek.store] =
                lazy.version == nil || search.rowsChanged ? nil : lazy.miss(seek, count: count)
        } else {
            lazy.state.boundFocusSearches[seek.store] = search
            if let write = seek.write {
                context.environment.focusManager?.keepPendingFocusValue(ofStore: seek.store, write: write)
            } else {
                context.environment.focusManager?.keepHoldingDefaultFocus(ofStore: seek.store)
            }
            // The next pass, with nothing the cache keeps dropped: the
            // search's progress is a read no memo keys on, so nothing above
            // the column stores this drawing and the next pass draws the
            // column, and its next slice, afresh, while every size stays.
            // Invalidating the column dropped the sizes of the column and the
            // scroll view around it as well, and the rows on screen were
            // measured and drawn twice on each frame a search ran.
            context.environment.volatileReadTracker?.recordUnkeyedRead()
            context.renderCache?.link.requestFrame()
        }
    }

    /// The key of the row whose `ForEach` data id is `value`, a value written
    /// to a `@FocusState`. A `@FocusState` holds an optional, `String?` for a
    /// row bound by a `String`, and writes its value as one, where the row is
    /// keyed by its id's own type (``identityKey(_:)``): `"k9000"`, never
    /// `"Optional(\"k9000\")"`. So the value is looked through, once: a
    /// `@FocusState` of an optional id holds an optional of an optional, and
    /// a cast would look through both.
    static func idKey(of value: AnyHashable) -> String {
        let mirror = Mirror(reflecting: value.base)
        guard mirror.displayStyle == .optional else { return identityKey(value) }
        guard let wrapped = mirror.children.first?.value else { return identityKey(value) }
        return identityKey(wrapped)
    }

    /// What an app's lazy stack of `children`, whose window starts at row
    /// `around`, looks for a waiting value's row with
    /// (``boundFocusRows(count:child:lazy:width:rowHeight:context:)``);
    /// `nil` for a column that is not an app's lazy stack.
    func lazyFocusSeek(children: ChildViewCollection, state: StackWindowState, around: Int) -> LazyFocusSeek? {
        guard isLazyContainer else { return nil }
        let locate: ((String) -> Int?)? = children.readsKeysWithoutBuilding
            ? { resolveOrdinal(forKey: $0, children: children, state: state) } : nil
        return LazyFocusSeek(
            locate: locate, around: around, state: state,
            version: children.dataSignature.map { state.rowsVersion.token(for: $0) })
    }

    /// What an app's lazy stack walks its rows for, of `seeking`, once it has
    /// drawn the row each value is the `ForEach` data id of: all of it but the
    /// defaults whose store no control has registered for yet, held a pass
    /// instead (``FocusManager/holdDefaultFocus(ofStore:)``), as where the
    /// store's controls are is not known. Once a pass has drawn them, the
    /// default is sought only by the column they drew in, and walked there; a
    /// default held once is not held again, so one naming no row is still
    /// spent after one walk. A hold asks for the next pass, and for this
    /// column drawn afresh in it.
    private func holdingUnplacedDefaults(_ seeking: [BoundFocusSeek], context: RenderContext) -> [BoundFocusSeek] {
        guard let focusManager = context.environment.focusManager else { return [] }
        return seeking.filter { seek in
            guard seek.isDefault, !focusManager.bindsAnyControl(ofStore: seek.store) else { return true }
            // Held once; asked again, on the next pass, it walks.
            guard focusManager.holdDefaultFocus(ofStore: seek.store) else { return true }
            // Nothing else may draw this column again on the next pass, a
            // memo serving it as stored: ask for the pass, and for the column
            // drawn afresh in it (as `@State` written would), once.
            context.renderCache?.invalidateRender(for: context.identity)
            return false
        }
    }
}

extension FocusManager {
    /// Whether a control bound to `value` of `store` has registered.
    func bindsFocus(store: String, value: AnyHashable) -> Bool {
        focusBindings[store]?[value] != nil
    }

    /// Whether the controls bound to `value` of `store` drew last outside the
    /// subtree at `path`: a default naming a control beside the column, not
    /// in it.
    func bindsFocus(store: String, value: AnyHashable, outsideSubtreeAt path: String) -> Bool {
        guard let binding = focusBindings[store]?[value] else { return false }
        return binding.controls.allSatisfy {
            !Self.focusID(identityPath(of: $0.focusID), addressesSubtreeAt: path)
        }
    }

    /// Whether a control bound to any value of `store` has registered.
    func bindsAnyControl(ofStore store: String) -> Bool {
        focusBindings[store]?.isEmpty == false
    }

    /// Whether a control bound to a value of `store` drew last frame in the
    /// subtree at `path`.
    func bindsControl(ofStore store: String, inSubtreeAt path: String) -> Bool {
        focusBindings[store]?.values.contains { binding in
            binding.controls.contains {
                Self.focusID(identityPath(of: $0.focusID), addressesSubtreeAt: path)
            }
        } ?? false
    }
}

/// What an app's lazy stack looks for a waiting value's row with: `locate`,
/// the row a `ForEach` id names, by the keys alone (`nil` where reading them
/// would build the rows); `around`, the first row of its window, which the
/// search goes out from; and where its searches and misses are kept, by the
/// rows' `version` (`nil` with no data signature).
@MainActor
struct LazyFocusSeek {
    let locate: ((String) -> Int?)?
    let around: Int
    let state: StackWindowState
    let version: DataVersion.Token?

    /// A search for `seek` that found no row binding it over `count` rows, as
    /// it is remembered (``StackWindowState/boundFocusMisses``).
    func miss(_ seek: BoundFocusSeek, count: Int) -> LazyFocusMiss? {
        version.map { LazyFocusMiss(value: seek.value, count: count, version: $0) }
    }

    /// The search for `seek` over `count` rows: the one under way for it,
    /// or a new one out from the window, begun with the focus's moves at
    /// `choice`.
    ///
    /// One under way goes on when the rows change, from where it had got to
    /// and with the focus's moves counted from when it began. Begun again on
    /// each change, a search over rows that changed faster than it could look
    /// at them all (a log that grows) never reached the far rows, and each new
    /// beginning took the focus's moves as they then were, so a move made
    /// since no longer ended it: the row, found at last, took the focus from
    /// where the person had put it.
    func search(for seek: BoundFocusSeek, count: Int, choice: UInt64) -> LazyFocusSearch {
        if var search = state.boundFocusSearches[seek.store], search.isFor(seek) {
            if !search.isOver(count: count, version: version) {
                search.count = count
                search.version = version
                search.rowsChanged = true
                search.ordinals.cover(count: count)
            }
            return search
        }
        return LazyFocusSearch(
            seek: seek, count: count, version: version, choice: choice, ordinals: ordinals(count: count))
    }

    /// Every one of `count` rows, out from the window.
    func ordinals(count: Int) -> OutwardOrdinals {
        OutwardOrdinals(around: min(max(around, 0), max(count - 1, 0)), count: count)
    }
}

/// A lazy stack's search for the row a waiting value binds, under way across
/// passes: what it is for, the focus's moves when it began (``choice``),
/// where it has got to and the pass it last looked on.
struct LazyFocusSearch {
    let value: AnyHashable
    let isDefault: Bool
    let write: UInt64?
    var count: Int
    var version: DataVersion.Token?
    let choice: UInt64
    var ordinals: OutwardOrdinals
    var pass: UInt64?
    /// Whether the rows changed since ``ordinals`` set out: rows it has given
    /// may not be the rows now at those places.
    var rowsChanged = false
    /// Whether ``ordinals`` is the second time round, taken because the rows
    /// changed under the first: the last, whatever the rows do during it.
    var isSecondLap = false

    init(seek: BoundFocusSeek, count: Int, version: DataVersion.Token?, choice: UInt64, ordinals: OutwardOrdinals) {
        value = seek.value
        isDefault = seek.isDefault
        write = seek.write
        self.count = count
        self.version = version
        self.choice = choice
        self.ordinals = ordinals
    }

    /// Whether this is the search for `seek`: the same write, or the same
    /// default, of the same value.
    func isFor(_ seek: BoundFocusSeek) -> Bool {
        seek.value == value && seek.isDefault == isDefault && seek.write == write
    }

    /// Whether the rows it last looked over are these.
    func isOver(count: Int, version: DataVersion.Token?) -> Bool {
        count == self.count && version == self.version
    }
}

/// A search that looked at every row and found none binding `value`, among
/// `count` rows at `version`.
struct LazyFocusMiss: Equatable {
    let value: AnyHashable
    let count: Int
    let version: DataVersion.Token
}

/// The rows of `0..<count` in order of distance from `around`: `around`, the
/// row after it, the row before it, and so on out.
struct OutwardOrdinals: IteratorProtocol {
    private let around: Int
    private var count: Int
    private var step = 0
    /// Rows added at the end after the walk had gone past where they are,
    /// still to give (``cover(count:)``).
    private var passed: [Int] = []

    init(around: Int, count: Int) {
        self.around = around
        self.count = count
    }

    /// Whether every row has been given.
    var isExhausted: Bool { passed.isEmpty && (step + 1) / 2 > max(around, count - 1 - around) }

    /// Goes on over `count` rows where there were another number: rows past
    /// the old end are given like any other, those the walk had already gone
    /// by first, and rows past a nearer end are given no more.
    mutating func cover(count newCount: Int) {
        if newCount > count, step > 0 {
            // The furthest row after `around` given so far.
            let reached = around + step / 2
            if reached >= count { passed.append(contentsOf: count..<min(newCount, reached + 1)) }
        }
        count = newCount
        passed.removeAll { $0 >= newCount }
    }

    mutating func next() -> Int? {
        if !passed.isEmpty { return passed.removeFirst() }
        // Step 0 is `around`; odd steps go after it, even ones before.
        while step < 2 * max(count, around + 1) + 1 {
            let distance = (step + 1) / 2
            let ordinal = step == 0 ? around : (step.isMultiple(of: 2) ? around - distance : around + distance)
            step += 1
            if (0..<count).contains(ordinal) { return ordinal }
        }
        return nil
    }
}

/// How much of one pass an app's lazy stack spends looking for the row a
/// waiting focus value binds (``FocusManager/lazySearchSlice``): what a
/// search adds to each frame it runs over. At least one row is looked at a
/// pass, however slow, so a search always ends.
package enum LazySearchSlice: Equatable, Sendable {
    /// As many rows as this long allows: an app's, so no frame waits on the
    /// search however slow its rows are to draw.
    case time(Duration)
    /// This many rows: a test's, so the pass the search ends on is the same
    /// on every machine.
    case rows(Int)

    /// One pass's slice, begun now.
    func start() -> Running {
        switch self {
        case .time(let budget): Running(deadline: ContinuousClock.now.advanced(by: budget), rowsLeft: .max)
        case .rows(let rows): Running(deadline: nil, rowsLeft: max(1, rows))
        }
    }

    /// One pass's slice under way.
    struct Running {
        let deadline: ContinuousClock.Instant?
        var rowsLeft: Int
        private var first = true

        init(deadline: ContinuousClock.Instant?, rowsLeft: Int) {
            self.deadline = deadline
            self.rowsLeft = rowsLeft
        }

        /// Whether the slice has room for another row, counting it if so: the
        /// first always, then while the rows and the time last.
        mutating func goesOn() -> Bool {
            defer { first = false }
            guard rowsLeft > 0 else { return false }
            if !first, let deadline, ContinuousClock.now >= deadline { return false }
            rowsLeft -= 1
            return true
        }
    }
}
