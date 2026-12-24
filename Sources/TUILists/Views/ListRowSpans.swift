//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowSpans.swift
//
//  The rows of a `List` whose content is not one loop: runs of rows made as
//  the content was read, and runs of a section's loop whose rows are made as
//  the list asks for them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A list's rows in order, as spans: rows made as the content was read
/// (``EagerListRow``), and the rows of a section's loop, made when they are
/// asked for (``WindowedListRows``). A list of three sections of ten thousand
/// rows is six spans, and a frame of it makes the rows it draws.
@MainActor
struct ListRowSpans<SelectionValue: Hashable> {
    /// One span: where it starts among the rows, and what it is of.
    private struct Span {
        enum Rows {
            /// The rows of ``eagerRows`` from this place on, up to the next
            /// span. In one array for every span, so appending a row copies
            /// none.
            case eager(from: Int)
            case windowed(WindowedListRows<SelectionValue>)
        }

        let first: Int
        let rows: Rows
    }

    private var spans: [Span] = []
    private var eagerRows: [EagerListRow<SelectionValue>] = []

    /// The number of rows.
    private(set) var count = 0

    /// The section headers and footers among the rows, by index, in order;
    /// `isHeader` false for a footer. A windowed span holds none.
    private(set) var sectionChrome: [(index: Int, isHeader: Bool)] = []

    init() {}

    init(_ rows: [EagerListRow<SelectionValue>]) {
        eagerRows.reserveCapacity(rows.count)
        for row in rows { append(row) }
    }

    /// Adds a row already made.
    mutating func append(_ row: EagerListRow<SelectionValue>) {
        if case .eager? = spans.last?.rows {} else { spans.append(Span(first: count, rows: .eager(from: eagerRows.count))) }
        if let isHeader = row.sectionChrome { sectionChrome.append((count, isHeader)) }
        eagerRows.append(row)
        count += 1
    }

    /// Adds a loop's rows, each made when it is asked for.
    mutating func append(windowed rows: WindowedListRows<SelectionValue>) {
        guard rows.count > 0 else { return }  // swiftlint:disable:this empty_count
        spans.append(Span(first: count, rows: .windowed(rows)))
        count += rows.count
    }

    /// Adds every row of `other` after these.
    mutating func append(contentsOf other: Self) {
        for (place, span) in other.spans.enumerated() {
            switch span.rows {
            case .windowed(let rows):
                append(windowed: rows)
            case .eager(let from):
                let end = place + 1 < other.spans.count ? other.spans[place + 1].first : other.count
                for row in other.eagerRows[from..<(from + end - span.first)] { append(row) }
            }
        }
    }

    /// Whether every row is selectable content, or `nil` where a row's type is
    /// still to be asked. A windowed span's rows all are
    /// (``SectionContentRows/loop``).
    var allContent: Bool? {
        guard eagerRows.allSatisfy(\.isKnown) else { return nil }
        return eagerRows.allSatisfy(\.isSelectable)
    }

    /// The type of the row at `index`, asked for if it has to be.
    func type(at index: Int) -> ListRowType<SelectionValue> {
        let span = span(holding: index)
        switch span.rows {
        case .eager(let from): return eagerRows[from + index - span.first].type
        case .windowed(let rows): return rows.rowID(index - span.first).map { .content(id: $0) } ?? .unselectable
        }
    }

    /// The box of the row at `index`: the one already made, or a new one.
    func content(at index: Int) -> LazyListRowContent {
        let span = span(holding: index)
        switch span.rows {
        case .eager(let from): return eagerRows[from + index - span.first].content
        case .windowed(let rows): return rows.make(index - span.first)
        }
    }

    /// The span the row at `index` is in: the last that starts at or above
    /// it.
    private func span(holding index: Int) -> Span {
        var low = 0
        var high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].first <= index { low = middle + 1 } else { high = middle }
        }
        return spans[low - 1]
    }
}
