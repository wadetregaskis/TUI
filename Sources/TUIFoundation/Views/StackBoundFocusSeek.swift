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
//  An app's `LazyVStack` and `LazyHStack` look too (LAZY-1206 B), where
//  SwiftUI's lazy stack does not make the row and the focus stays where it
//  was (the same probe): a deliberate deviation the owner approved
//  (2026-12-07), on their principle that a lazy container's compromises
//  should buy performance and no more. Bounded, since a lazy stack may hold a million rows: first
//  the row whose `ForEach` data id is the value, found by the keys alone as a
//  `scrollTo` finds it, and only that row built; the walk only when it does
//  not bind, and then at most 256 rows out from the window, on one pass, for
//  each write or default; a walk that finds nothing is remembered by the
//  value, the rows' version and count, and where the window stood
//  (`StackWindowState.boundFocusMisses`), and not walked again until one of
//  them changes, so a stale value costs one frame a budget, once, however
//  often it is written. A default whose store no control has registered for
//  yet waits a pass (``FocusManager/holdDefaultFocus(ofStore:)``), so a
//  default on a control outside the stack sends no stack walking. The
//  budget's price: a row bound by a value that is not its id, outside the
//  256 rows nearest the window (128 each way, where there are rows both
//  ways), is not found (2026-12-07, for the owner to weigh).
//  The walk leaves the rows it builds their state, as a lazy stack keeps a
//  row's that was scrolled past; bounded by the budget a miss, that is what
//  scrolling past them would leave, where walking on with each write of a
//  stale value kept the state of every row it reached (measured: 100,001
//  rows, 230 MB and a frame's end ~15 ms slower once every row was reached).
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
}

@MainActor extension _VStackCore {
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
    /// a pass later, ``boundFocusRows(count:child:locate:width:viewportHeight:context:)``).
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
    /// (``nearestFocusableRow(from:direction:within:cap:child:width:viewportHeight:isolated:)``):
    /// against a scratch focus manager, its key channels and lifecycle
    /// throwaways, so nothing it draws is seen, runs an `onAppear` or takes the
    /// focus. A walk of the rows up to the last one bound, or all of them when
    /// a value binds none, only on the pass or two a value waits.
    ///
    /// An app's lazy stack, which may hold a million rows, walks less
    /// (`lazy`): first the row a value is the `ForEach` data id of, found by
    /// the keys alone; then, for what that row did not bind, at most
    /// ``lazyFocusWalkBudget`` rows, outward from the window, on the one pass a
    /// write or a default walks, a walk that found nothing not made again for
    /// the value until the rows or the window's place change
    /// (``StackWindowState/boundFocusMisses``); and a default
    /// waits a pass where no control of its store has registered
    /// (``holdingUnplacedDefaults(_:context:)``).
    func boundFocusRows(
        count: Int, child: (Int) -> ChildView, lazy: LazyFocusSeek?, width: Int, viewportHeight: Int,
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
        /// binds a value still sought.
        func draw(_ ordinal: Int) {
            _ = child(ordinal).render(width: width, height: viewportHeight, context: probing)
            let waiting = seeking.count
            seeking.removeAll { scratch.bindsFocus(store: $0.store, value: $0.value) }
            if seeking.count < waiting { rows.append(ordinal) }
        }
        guard isLazyContainer else {
            for ordinal in 0..<count {
                guard !seeking.isEmpty else { break }
                draw(ordinal)
            }
            return rows
        }
        // A value the same walk found no row for before, by its id or
        // otherwise, is looked for no further: not even the id's row, whose
        // key a miss reads past every row's.
        if let lazy {
            seeking.removeAll { lazy.state.boundFocusMisses[$0.store] == lazy.miss($0, count: count) }
        }
        // An app's lazy stack first draws the row each value is the `ForEach`
        // data id of: the usual idiom, `.focused($focus, equals: item.id)`,
        // binds the row keyed by the value, so one row is built and nothing
        // walked.
        var located: Set<Int> = []
        if let locate = lazy?.locate {
            for ordinal in Set(seeking.compactMap { locate(identityKey($0.value)) }).sorted() where ordinal < count {
                located.insert(ordinal)
                draw(ordinal)
            }
        }
        seeking = holdingUnplacedDefaults(seeking, context: context)
        // Then a bounded walk for each value, outward from the window.
        for seek in seeking {
            func sought() -> Bool { seeking.contains { $0.store == seek.store && $0.value == seek.value } }
            guard sought() else { continue }
            let walk = lazy?.miss(seek, count: count) ?? LazyFocusMiss(seek, count: count, around: 0, version: nil)
            var budget = Self.lazyFocusWalkBudget
            var ordinals = OutwardOrdinals(around: walk.around, count: count)
            while budget > 0, sought(), let ordinal = ordinals.next() {
                guard !located.contains(ordinal) else { continue }
                budget -= 1
                draw(ordinal)
            }
            // Remembered only where it found nothing (a row it found is found
            // again by the next write of its value), and where something tells
            // the same walk from the next: the rows' version, or the write.
            let kept = sought() && (walk.version != nil || walk.write != nil)
            lazy?.state.boundFocusMisses[seek.store] = kept ? walk : nil
        }
        return rows
    }

    /// How many rows an app's lazy stack draws for a waiting value, or a
    /// default, to look for the row it binds, past the row its `ForEach` id
    /// names (``boundFocusRows(count:child:lazy:width:viewportHeight:context:)``):
    /// what a value no row binds costs, on one frame, once, and how far from
    /// the window a row bound by a value that is not its id is found.
    static var lazyFocusWalkBudget: Int { 256 }

    /// What an app's lazy stack of `children`, whose window starts at row
    /// `around`, looks for a waiting value's row with
    /// (``boundFocusRows(count:child:lazy:width:viewportHeight:context:)``);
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

    /// Whether the control bound to `value` of `store` drew last outside the
    /// subtree at `path`: a default naming a control beside the column, not
    /// in it.
    func bindsFocus(store: String, value: AnyHashable, outsideSubtreeAt path: String) -> Bool {
        guard let binding = focusBindings[store]?[value] else { return false }
        return !Self.focusID(identityPath(of: binding.focusID), addressesSubtreeAt: path)
    }

    /// Whether a control bound to any value of `store` has registered.
    func bindsAnyControl(ofStore store: String) -> Bool {
        focusBindings[store]?.isEmpty == false
    }

    /// Whether a control bound to a value of `store` drew last frame in the
    /// subtree at `path`.
    func bindsControl(ofStore store: String, inSubtreeAt path: String) -> Bool {
        focusBindings[store]?.values.contains {
            Self.focusID(identityPath(of: $0.focusID), addressesSubtreeAt: path)
        } ?? false
    }
}

/// What an app's lazy stack looks for a waiting value's row with: `locate`,
/// the row a `ForEach` id names, by the keys alone (`nil` where reading them
/// would build the rows); `around`, the first row of its window, which the
/// walk goes out from; and where a walk that found nothing is kept, by the
/// rows' `version` (`nil` with no data signature).
@MainActor
struct LazyFocusSeek {
    let locate: ((String) -> Int?)?
    let around: Int
    let state: StackWindowState
    let version: DataVersion.Token?

    /// The walk for `seek` over `count` rows from the window, as a miss would
    /// be remembered (``StackWindowState/boundFocusMisses``).
    func miss(_ seek: BoundFocusSeek, count: Int) -> LazyFocusMiss {
        LazyFocusMiss(seek, count: count, around: min(max(around, 0), max(count - 1, 0)), version: version)
    }
}

/// A lazy stack's walk for a waiting value that found no row binding it, by
/// what would make the same walk find one: the value, the rows' `count` and
/// `version`, and the row it went out from. Rows with no data signature
/// (`version` `nil`), which may change unseen, are kept to the one write
/// (`write`), so the pass after it walks no further; a default's, there, not
/// at all, as it walks on its one pass only.
struct LazyFocusMiss: Equatable {
    let value: AnyHashable
    let count: Int
    let around: Int
    let version: DataVersion.Token?
    let write: UInt64?

    init(_ seek: BoundFocusSeek, count: Int, around: Int, version: DataVersion.Token?) {
        value = seek.value
        self.count = count
        self.around = around
        self.version = version
        write = version == nil ? seek.write : nil
    }
}

/// The rows of `0..<count` in order of distance from `around`: `around`, the
/// row after it, the row before it, and so on out.
struct OutwardOrdinals: IteratorProtocol {
    private let around: Int
    private let count: Int
    private var step = 0

    init(around: Int, count: Int) {
        self.around = around
        self.count = count
    }

    mutating func next() -> Int? {
        // Step 0 is `around`; odd steps go after it, even ones before.
        while step < 2 * count + 1 {
            let distance = (step + 1) / 2
            let ordinal = step == 0 ? around : (step.isMultiple(of: 2) ? around - distance : around + distance)
            step += 1
            if (0..<count).contains(ordinal) { return ordinal }
        }
        return nil
    }
}
