//  🖥️ TUI — A Terminal UI framework for Swift
//  PinnedHeaderCover.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

// MARK: - Pinned section header

// Decisions A45 (pinned headers); SCROLL-FIT P6b (a pulled list's).
/// A section header pinned over the top of a list's rows, as
/// the composers meet it: drawn FIRST, ahead of the window — it is the one
/// entry whose index is below the window's origin — and every line it drew a
/// line taken off the top of the rows after it, a row it covers wholly drawing
/// nothing at all. What is left of a covered row says how much went in its
/// range's `linesCutAbove`, which every payload consumer already adds to the
/// scroll's own clip, so its controls stay on their lines and the lines under
/// the header are the header's to click.
///
/// A header that ends in a rule is not followed by another: a row the cover
/// (or the scroll) leaves only the rule of is covered whole, its rule too, or
/// the list would draw the header's rule and then a row's, the line under it.
///
/// A pulled list's header covers nothing (`coversRows` false): drawn above
/// the rows, it is copied and pinned by the scroll view around the list,
/// which covers what it lands on.
struct PinnedHeaderCover {
    /// The pinned header's row index, when the first entry drawn is one.
    let pinned: Int?
    /// Lines of the rows still under the header.
    var remaining = 0
    /// Whether the header's last line is a rule (a separator).
    private var headerEndsInRule = false

    /// The cover for a frame whose window opens at `origin` and whose first
    /// entry is `first`: a header with an index above the window's is the
    /// pinned one. Asked of its TYPE as well as its index — the reorder slot
    /// is drawn under a sentinel index below every row's.
    init<SelectionValue: Hashable>(
        origin: Int, first: (Int, SelectableListRow<SelectionValue>)?, coversRows: Bool = true
    ) {
        if coversRows, let first, first.0 < origin, case .header = first.1.type {
            pinned = first.0
        } else {
            pinned = nil
        }
    }

    /// Whether the entry at `index` is the pinned header.
    func isPinned(_ index: Int) -> Bool { index == pinned }

    /// How many of the `lines` a row has left after the scroll's own clip the
    /// header covers — 0 for the header itself and every row below its lines —
    /// or `nil` where it covers them all and the row draws nothing.
    ///
    /// - Parameter endsInRule: Whether the row's last line is its separator.
    ///   Cut down to that line alone, under a header that ends in a rule, a
    ///   row is covered whole.
    mutating func cover(_ index: Int, lines: Int, endsInRule: Bool = false) -> Int? {
        guard !isPinned(index), remaining > 0 else { return 0 }
        // The lines that must be covered for the row to be: all of them, or all
        // but its rule under a header that ends in one.
        let mustCover = headerEndsInRule && endsInRule ? lines - 1 : lines
        guard remaining < mustCover else {
            remaining = max(0, remaining - max(0, lines))
            return nil
        }
        defer { remaining = 0 }
        return remaining
    }

    /// Notes the lines the entry at `index` drew: as many as the pinned header
    /// drew are taken from the rows after it.
    mutating func drew(_ index: Int, lines: Int, endsInRule: Bool = false) {
        guard isPinned(index) else { return }
        remaining = lines
        headerEndsInRule = endsInRule
    }
}
