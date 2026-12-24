//  🖥️ TUI — A Terminal UI framework for Swift
//  EagerListRow.swift
//
//  A row a `List` makes as it reads its content, of a list whose content is
//  not one loop.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A row of an eager source: its content, drawn when the list reads it (a
/// section's header and footer arrive drawn), and its type —
/// known, or a flattened child's selection value still to be asked of the
/// ``FlattenedRowIDs`` of the container it came from (``AskedRowID``).
///
/// A looped row's selection value is its loop's rule, and for a
/// `.tag(_:)`-carrying row that rule BUILDS the row to read the tag. The
/// child walk used to ask it of every child as it rendered them, so a frame
/// that wanted only the rows' widths — the measure a `NavigationSplitView`
/// takes of its sidebar every frame — built every tagged row once more for
/// nothing. Asked for here, the answer is found when the list asks for this
/// row's type, and ``FlattenedRowIDs`` keeps it once found.
@MainActor
struct EagerListRow<SelectionValue: Hashable> {
    private enum Kind {
        case known(ListRowType<SelectionValue>)
        case asked(AskedRowID<SelectionValue>)
    }

    private let kind: Kind
    let content: LazyListRowContent

    /// A row whose type is known.
    init(_ row: SelectableListRow<SelectionValue>) {
        kind = .known(row.type)
        content = row.content
    }

    /// A content row of a `Section`, with its id still to be asked where the
    /// section's walk left it so (``ListRow/askedID``).
    init(_ row: ListRow<SelectionValue>) {
        if let askedID = row.askedID {
            kind = .asked(askedID)
        } else {
            kind = .known(row.id.map { .content(id: $0) } ?? .unselectable)
        }
        content = row.content
    }

    /// A flattened child, whose type is its selection value — content when it
    /// has one, unselectable when it has none — once someone asks.
    init(asked id: AskedRowID<SelectionValue>, content: LazyListRowContent) {
        kind = .asked(id)
        self.content = content
    }

    /// `true` for a section header, `false` for a footer, `nil` for any other
    /// row — answered without asking anything: a row still to be asked is a
    /// content row, never chrome.
    var sectionChrome: Bool? {
        guard case .known(let type) = kind else { return nil }
        switch type {
        case .header: return true
        case .footer: return false
        case .content, .unselectable: return nil
        }
    }

    /// Whether ``type`` is answered without asking anything.
    var isKnown: Bool {
        if case .known = kind { return true }
        return false
    }

    /// The row's type, asked for if it has to be.
    var type: ListRowType<SelectionValue> {
        switch kind {
        case .known(let type):
            return type
        case .asked(let id):
            return id.id.map { .content(id: $0) } ?? .unselectable
        }
    }

    /// Whether the row is selectable content, asked for if it has to be.
    var isSelectable: Bool {
        if case .content = type { return true }
        return false
    }
}
