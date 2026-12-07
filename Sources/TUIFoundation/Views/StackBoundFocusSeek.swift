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
//  value focuses it, and the scroll view reveals the focus. An app's lazy
//  stack does not look, as SwiftUI's lazy stack does not (the same probe):
//  its row is not made.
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

@MainActor extension _VStackCore {
    /// Whether this column looks for the row a value waiting for its control
    /// binds (``boundFocusRows(count:child:width:viewportHeight:context:)``):
    /// a column the framework windows, not an app's lazy stack.
    var seeksBoundFocus: Bool { !isLazyContainer }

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
    /// is looked for in every column that seeks: once, on that pass. Empty, the one
    /// check a frame with nothing waiting pays, when nothing waits or this
    /// column does not seek (``seeksBoundFocus``).
    func boundFocusToSeek(context: RenderContext) -> [(store: String, value: AnyHashable)] {
        guard seeksBoundFocus, !context.isMeasuring, let focusManager = context.environment.focusManager,
            !focusManager.pendingFocusValues.isEmpty || focusManager.hasUnresolvedDefaultFocus
        else { return [] }
        let path = context.identity.path
        var seeking: [(store: String, value: AnyHashable)] = []
        for (store, pending) in focusManager.pendingFocusValues
        where focusManager.bindsControl(ofStore: store, inSubtreeAt: path) {
            seeking.append((store, pending.value))
        }
        // A default has its shot on the pass it is declared, which is often the
        // first its controls draw in: none has registered yet, so where they
        // are is not known, and a column looks unless they are known elsewhere.
        for (store, value) in focusManager.unresolvedDefaultFocusValues
        where (!focusManager.bindsAnyControl(ofStore: store)
            || focusManager.bindsControl(ofStore: store, inSubtreeAt: path))
            && !focusManager.bindsFocus(store: store, value: value, outsideSubtreeAt: path)
        {
            seeking.append((store, value))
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
    /// a value binds none, only on the pass or two a value waits, in a column
    /// that seeks (``seeksBoundFocus``).
    func boundFocusRows(
        count: Int, child: (Int) -> ChildView, width: Int, viewportHeight: Int, context: RenderContext
    ) -> [Int] {
        var seeking = boundFocusToSeek(context: context)
        guard !seeking.isEmpty else { return [] }
        let scratch = FocusManager()
        scratch.suppressesAutoFocus = true
        var probing = probeContext(context)
        probing.environment.focusManager = scratch
        var rows: [Int] = []
        for ordinal in 0..<count {
            _ = child(ordinal).render(width: width, height: viewportHeight, context: probing)
            let waiting = seeking.count
            seeking.removeAll { scratch.bindsFocus(store: $0.store, value: $0.value) }
            if seeking.count < waiting { rows.append(ordinal) }
            if seeking.isEmpty { break }
        }
        return rows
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
