//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentStamp+Ink.swift
//
//  Comparing two environments for a kept SIZE: the ink left out.
//
//  A row kept below a parent's write is re-checked before it is served
//  (Option C), its environment compared key by key with the one it was kept
//  under. A buffer has to match on every key a render reads. A size does not:
//  an ink — a paint slot, the tint — draws a cell in another colour and never
//  in another cell, which is why each of those slots keeps the memoized sizes
//  below it when it changes (`keepingSizes: true`). The re-check did not know
//  it. On Stress `gradients`, whose subtree ramp rotates with the tick, every
//  one of the 392 rows under the ramp failed its size's re-check on
//  `EnvironmentValues.ForegroundStyleKey` every frame, and the scroll view measured all of them
//  again before drawing them: 30.7% of the frame (SIDEBAR-GRAD, 2026-12-05).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension EnvironmentStamps {
    /// Whether `stamp`, this pass's, and `kept`, one a kept SIZE's record
    /// holds, are equivalent but for keys that hold only ink
    /// (``_InkEnvironmentKey``): what a size measured under `kept` can be
    /// served under `stamp` by.
    ///
    /// Each pair of different stamps walked once a pass, whatever the answer:
    /// the rows of a column share one stamp and one kept one, and a walk per
    /// row was what ``isEquivalent(_:toKept:)`` keeps its pairs to avoid.
    package func isEquivalentApartFromInk(_ stamp: EnvironmentStamp, toKept kept: EnvironmentStamp) -> Bool {
        if stamp === kept { return true }
        let pair = StampPair(made: ObjectIdentifier(stamp), kept: ObjectIdentifier(kept))
        if let known = apartFromInkPairs[pair] { return known.equivalent }
        let equivalent = entriesMatchApartFromInk(stamp.entries, kept.entries)
        apartFromInkPairs[pair] = (stamp, kept, equivalent)
        return equivalent
    }

    /// Whether `mine` and `theirs`, two stamps' sorted entries, hold the same
    /// keys with equal tokens once every ink key is passed over on both
    /// sides. One walk of both lists, as ``EnvironmentStamp/isEquivalent(to:)``.
    private func entriesMatchApartFromInk(
        _ mine: [EnvironmentStamp.Entry], _ theirs: [EnvironmentStamp.Entry]
    ) -> Bool {
        var left = 0
        var right = 0
        while true {
            while left < mine.count, isInk(mine[left].key) { left += 1 }
            while right < theirs.count, isInk(theirs[right].key) { right += 1 }
            guard left < mine.count, right < theirs.count else {
                return left == mine.count && right == theirs.count
            }
            guard mine[left].key == theirs[right].key,
                EnvironmentStamp.equal(mine[left].token, theirs[right].token)
            else { return false }
            left += 1
            right += 1
        }
    }

    /// Whether the key `key` names is declared ``_InkEnvironmentKey``: decided
    /// once per key, as ``keyRule(_:)`` decides the rest.
    func isInk(_ key: ObjectIdentifier) -> Bool {
        if let known = inkKeys[key] { return known }
        let type = unsafe unsafeBitCast(key, to: Any.Type.self)
        let ink = type is _InkEnvironmentKey.Type
        inkKeys[key] = ink
        return ink
    }
}
