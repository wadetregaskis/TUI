//  🖥️ TUI — A Terminal UI framework for Swift
//  StackBoundFocusSeek.swift
//
//  A `@FocusState` binding set to a row a windowed column has not built
//  (WINDOWED-FIX (4), parity with measured SwiftUI). The binding names a
//  value, not a control: the control bound to it is known only once it has
//  drawn (`FocusManager.registerFocusBinding`), so the value waits as a
//  pending one (``FocusManager/pendingFocusValues``) for a pass or two and is
//  then forgotten. SwiftUI's grouped form, which builds every row, focuses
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
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

@MainActor extension _VStackCore {
    /// Whether this column looks for the row a pending `@FocusState` value
    /// binds (``boundFocusRow(count:child:width:viewportHeight:context:)``):
    /// a column the framework windows, not an app's lazy stack.
    var seeksBoundFocus: Bool { !isLazyContainer }

    /// The `@FocusState` values waiting for a control bound to them to draw
    /// (``FocusManager/pendingFocusValues``) that this column looks for among
    /// its rows: those of a store some control drawn last frame inside this
    /// column is bound to (``FocusManager/bindsControl(ofStore:inSubtreeAt:)``).
    /// A store whose controls are all elsewhere — a sheet's field the sheet's
    /// `onAppear` focuses — sends no column of thousands of rows walking them.
    /// Empty, the one check a frame with nothing pending pays, when nothing
    /// waits or this column does not seek (``seeksBoundFocus``).
    func boundFocusToSeek(context: RenderContext) -> [String: AnyHashable] {
        guard seeksBoundFocus, !context.isMeasuring, let focusManager = context.environment.focusManager,
            !focusManager.pendingFocusValues.isEmpty
        else { return [:] }
        let path = context.identity.path
        var seeking: [String: AnyHashable] = [:]
        for (store, pending) in focusManager.pendingFocusValues
        where focusManager.bindsControl(ofStore: store, inSubtreeAt: path) {
            seeking[store] = pending.value
        }
        return seeking
    }

    /// Whether this column looks for a row now (``boundFocusToSeek(context:)``).
    func hasBoundFocusToSeek(context: RenderContext) -> Bool {
        !boundFocusToSeek(context: context).isEmpty
    }

    /// The first of `count` rows whose drawing binds a `@FocusState` value
    /// waiting for its control (``FocusManager/pendingFocusValues``), or `nil`
    /// when none does or nothing waits. Each row is drawn as the ring's probe
    /// draws one (``nearestFocusableRow(from:direction:within:cap:child:width:viewportHeight:isolated:)``):
    /// against a scratch focus manager, its key channels and lifecycle
    /// throwaways, so nothing it draws is seen, runs an `onAppear` or takes the
    /// focus. A walk of the rows up to the one bound, on the pass or two a
    /// value waits, in a column that seeks (``seeksBoundFocus``).
    func boundFocusRow(
        count: Int, child: (Int) -> ChildView, width: Int, viewportHeight: Int, context: RenderContext
    ) -> Int? {
        let seeking = boundFocusToSeek(context: context)
        guard !seeking.isEmpty else { return nil }
        let scratch = FocusManager()
        scratch.suppressesAutoFocus = true
        var probing = probeContext(context)
        probing.environment.focusManager = scratch
        for ordinal in 0..<count {
            _ = child(ordinal).render(width: width, height: viewportHeight, context: probing)
            for (store, value) in seeking where scratch.bindsFocus(store: store, value: value) {
                return ordinal
            }
        }
        return nil
    }
}

extension FocusManager {
    /// Whether a control bound to `value` of `store` has registered.
    func bindsFocus(store: String, value: AnyHashable) -> Bool {
        focusBindings[store]?[value] != nil
    }

    /// Whether a control bound to a value of `store` drew last frame in the
    /// subtree at `path`.
    func bindsControl(ofStore store: String, inSubtreeAt path: String) -> Bool {
        focusBindings[store]?.values.contains {
            Self.focusID(identityPath(of: $0.focusID), addressesSubtreeAt: path)
        } ?? false
    }
}
