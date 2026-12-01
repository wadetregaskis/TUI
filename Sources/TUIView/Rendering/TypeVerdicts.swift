//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeVerdicts.swift
//
//  Which of two ways to one answer suited a type the last time it was asked,
//  learned per render cache.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A yes or no learned for each type, for a choice between two ways to the
/// same answer where which is cheaper depends on the type: a button sizes a
/// `@ViewBuilder` label's row by measuring it where the row fills its offer,
/// and by drawing it where it does not, and only the measure says which
/// (`_ButtonStyleBody.viewLabelSize`). A verdict that has gone wrong costs the
/// other way's work, never another answer.
///
/// Per render cache, not process-wide: a verdict is learned from an app's own
/// views. Bounded by the types a program has. Main actor only, as the cache's
/// tables are.
package final class TypeVerdicts {
    private var verdicts: [ObjectIdentifier: Bool] = [:]

    package init() {}

    /// What was learned for `type`, or `nil` when it has not been asked.
    package func verdict(for type: Any.Type) -> Bool? {
        verdicts.isEmpty ? nil : verdicts[ObjectIdentifier(type)]
    }

    /// Learns `verdict` for `type`.
    package func note(_ verdict: Bool, for type: Any.Type) {
        let key = ObjectIdentifier(type)
        if verdicts[key] != verdict { verdicts[key] = verdict }
    }
}
