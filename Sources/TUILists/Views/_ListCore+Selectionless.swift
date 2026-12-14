//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+Selectionless.swift
//
//  A list without a selection, whose `SelectionValue` is `Never` as SwiftUI's
//  is, drawn as one whose selection is `Int` and unbound.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Q-API-3 (owner, 2026-12-13): a selectionless `List`'s `SelectionValue` was `Int` until it became `Never`, and
// everything a list does with its rows was built on that: a row the selection can name by its `Int` id or its place
// is the row the cursor lands on, the one whose badge and separators are drawn as content, the one a flat `ForEach`
// windows by. `Never` names no row, so a `_ListCore<Never, _>` would make every row unselectable chrome, and a long
// list eager. Drawn as `_ListCore<Int, _>` with no binding, it is exactly what it was: the same rows, keys, windowing
// and state (each slot at the list's identity, as before), and nothing to select.
extension _ListCore {
    /// This list as one keyed by `Int`, with no selection, where its own
    /// `SelectionValue` is `Never`; `nil` for any other list.
    ///
    /// Asked first by the two ways in (``renderToBuffer(context:)`` and
    /// ``sizeThatFits(proposal:context:)``), which hand the list to it whole,
    /// at the same identity and in the same context, so nothing below them
    /// ever runs as `_ListCore<Never, _>`.
    var keyedByIntWithoutSelection: _ListCore<Int, Content>? {
        guard SelectionValue.self == Never.self else { return nil }
        return _ListCore<Int, Content>(
            title: title,
            titleSource: titleSource,
            content: content,
            footer: footer,
            singleSelection: nil,
            multiSelection: nil,
            selectionMode: selectionMode,
            focusID: focusID,
            isDisabled: isDisabled,
            showFooterSeparator: showFooterSeparator)
    }
}
