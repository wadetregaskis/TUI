//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnSpec.swift
//
//  What `_TableCore` draws a column from, and how it reads the sort order —
//  both with the public types' generic parameters erased.
//
//  Created by Wade Tregaskis
//  License: MIT

// `SortComparator` / `SortOrder` / `KeyPathComparator` are Foundation's.
import Foundation
import TUIFoundation

// MARK: - Column spec

/// One column of a table as the renderer sees it: everything the column's
/// declaration said, with the declaration's own generic parameters erased.
///
/// The renderer is generic over the ROW type only. What a column shows, how it
/// sorts and what it is called are all reduced to values and closures over that
/// row type here, so the renderer never needs to know which public spelling
/// built the column.
struct _TableColumnSpec<Value> {
    /// The column header title.
    var title: String

    /// The horizontal alignment of the column's header and cells.
    var alignment: HorizontalAlignment

    /// Whether ``alignment`` was stated by a modifier, so that one further out
    /// — on a `Group` of columns, say — leaves it be.
    var alignmentIsStated = false

    /// The identifier a ``TableColumnCustomization`` knows this column by, or
    /// `nil` when it has none and cannot be customised.
    var customizationID: String?

    /// Whether the column is shown when no customisation says otherwise;
    /// `nil` when nothing stated it, which is `.automatic`.
    var defaultVisibility: Visibility?

    /// What a user may not do to this column; `nil` when nothing stated it.
    var disabledCustomizationBehavior: TableColumnCustomizationBehavior?

    /// How readily a horizontally compact table keeps this column when it
    /// cannot keep them all (``TableColumnContent/compactPriority(_:)``);
    /// `nil` when nothing stated it, which is 0.
    var compactPriority: Double?

    /// The column's place among the table's columns as built, before any is
    /// hidden or moved. A condition before the column moves it, so what a
    /// table keeps for the column itself — its cells' identity, its `.fit`
    /// width — is keyed by ``place`` instead.
    var declarationIndex = 0

    /// Where the column sits in the table's column closure: the steps that
    /// reach it, one per tuple position, branch of an `if` with an `else`,
    /// and loop element by its identifier — `"/2"` for the third statement,
    /// `"/1/0"` for the first column of an `if` that is the second, `"/3/else"`.
    /// Unlike ``declarationIndex``, which counts the columns built, it does not
    /// move when a condition before the column adds or drops one — so a
    /// cell's identity (its views' `@State`, focus and memos) and a kept
    /// `.fit` width are keyed by it, and stay with the column.
    var place = ""

    /// How this column is sized, as declared.
    var width: _TableColumnWidth

    /// The width a user resized the column to, in cells, from the table's
    /// ``TableColumnCustomization`` — `nil` while it keeps its declared width.
    var resizedWidth: Int?

    // As SwiftUI holds a saved width (measured: `Tools/SwiftUIProbes/Small parity items (1228)/smallbits.out`,
    // "columns"): a fixed column is its declared width, one with bounds is held to them, and one that a user may no
    // longer resize keeps the width it was given.
    /// Lays the column out at `width`, which a user gave it, within what it is
    /// declared to be now: a column of fixed width keeps that, and one with
    /// bounds stays inside them.
    mutating func resize(to width: Int) {
        switch self.width {
        case .fixed:
            resizedWidth = nil
        case .flexible(let minimum, _, let maximum):
            let low = max(1, minimum ?? 1)
            resizedWidth = max(low, min(width, maximum ?? width))
        case .ratio, .fit:
            resizedWidth = width
        }
    }

    /// How the column is laid out: at the width it was resized to, or as
    /// declared.
    var effectiveWidth: _TableColumnWidth { resizedWidth.map(_TableColumnWidth.fixed) ?? width }

    /// The key a table keeps this column's transient width and its keyboard
    /// pick by: its customisation identifier, else its ``place`` in the column
    /// closure — not its index among the columns built, which a condition
    /// before it moves: a width the user gave `Kind` went to `Size` when an
    /// `if showSize { TableColumn("Size") }` before it was turned on.
    var columnKey: String { customizationID ?? "#\(place)" }

    /// Whether a user may `behavior` this column through the table's
    /// customisation — move it, or hide or show it: only a column with an
    /// identifier is recorded there, and its
    /// ``TableColumnContent/disabledCustomizationBehavior(_:)`` takes away
    /// what it names. Resizing asks ``resizeBounds(upTo:)`` instead, which
    /// needs no identifier.
    func allows(_ behavior: TableColumnCustomizationBehavior) -> Bool {
        customizationID != nil && !(disabledCustomizationBehavior?.contains(behavior) ?? false)
    }

    // Decisions B-D4T-7: macOS resizes every column of every table (measured).
    /// The widths a user may resize this column to, from its declaration — or
    /// `nil` for one that cannot be resized: a fixed width, as SwiftUI's
    /// `width(_:)` is (measured: its minimum and maximum are that width), or
    /// one whose `disabledCustomizationBehavior` names resizing. An identifier
    /// is not needed: macOS resizes every column of every table (measured),
    /// and a width no customisation can record is kept by the table
    /// (``ItemListHandler/transientColumnWidths``).
    func resizeBounds(upTo widest: Int) -> ClosedRange<Int>? {
        guard !(disabledCustomizationBehavior?.contains(.resize) ?? false) else { return nil }
        switch width {
        case .fixed:
            return nil
        case .flexible(let minimum, _, let maximum):
            let low = max(1, minimum ?? 1)
            return low...max(low, min(maximum ?? widest, widest))
        case .ratio, .fit:
            return 1...max(1, widest)
        }
    }

    /// Whether a user may resize this column at all, at any width
    /// (``resizeBounds(upTo:)``).
    var isResizable: Bool { resizeBounds(upTo: .max) != nil }

    /// How a cell value is shortened when it is wider than the column.
    var truncationMode: TruncationMode

    /// The maximum number of lines a cell in this column may occupy, never
    /// below 1.
    var lineLimit: Int

    /// Whether the column stated its line limit (`lineLimit(_:)`), which
    /// ``TableRowHeights/automatic`` keeps.
    var lineLimitIsStated = false

    /// What the column draws in each row's cell.
    var cell: _TableCellSource<Value>

    /// Whether type select reads this column's cells: true but where
    /// ``TableColumnContent/typeSelectSkipsCells()`` says otherwise, as a file
    /// panel's columns beside the name do, so that only names are found.
    var answersTypeSelect = true

    /// Whether ``cell`` NAMES a property rather than computing one.
    /// See ``TableColumn/namesAProperty`` — this is the same flag, carried
    /// through, and the row memo's whole soundness argument rests on it.
    var namesAProperty: Bool

    /// The property ``cell`` names, where it names one — see
    /// ``TableColumn/valueKeyPath``.
    var valueKeyPath: AnyKeyPath?

    /// The `FormatStyle` ``cell`` formats ``valueKeyPath`` with, when built by
    /// `TableColumn.init(_:value:format:)`.
    var cellFormat: AnyHashable?

    /// The column's comparator, with its type erased, or `nil` when the column
    /// cannot sort. Only a ``_TableSortModel`` — which knows the table's
    /// comparator type — can read it.
    let sortComparator: Any?

    /// The header's words where they read the clock (``TableColumn/liveTitle``),
    /// or `nil`. The table reads them into ``title`` at each frame it draws or
    /// measures (`withLiveHeadersRead(in:measuring:)`), and a column that has
    /// them keeps no `.fit` width from one frame to the next.
    var liveTitle: LiveWords?

    /// The header's key drawn with its Markdown's styles
    /// (``TableColumn/styledTitle``), or `nil`.
    var styledTitle: Text?

    /// Where ``title`` came from when read from a key or a `Text`
    /// (``TableColumn/titleSource``), or `nil`.
    var titleSource: LocalizedTextSource?

    /// The column's help (``TableColumnContent/help(_:)``), a tooltip on its
    /// title in the header, or `nil`.
    var help: _LocalizedPlainText?

    /// Whether this column's cells arrive already laid out — a view's lines
    /// rather than a string for the table to wrap.
    ///
    /// A `Text` cell counts: a `Text` lays itself out, with the same wrapping
    /// the table would apply, and with whatever styling it carries. A plain
    /// `Text` arrives as its string, read on a single-line column and wrapped
    /// with that same wrapping on any other, without being rendered.
    var laysOutItsOwnLines: Bool {
        switch cell {
        case .string: false
        case .text, .view: true
        }
    }
}

// MARK: - Plain text

@MainActor extension Text {
    /// Whether this text draws nothing but its characters, on one line: no
    /// style or styled runs of its own, and no line break.
    ///
    /// Such a text in a one-line table cell is drawn as the string it holds,
    /// exactly as a `String` key path's value is.
    var drawsAsPlainString: Bool {
        isUnstyled && !content.containsLineFeed
    }
}

extension String {
    /// Whether this string holds a line feed.
    ///
    /// `memchr` over the string's UTF-8 rather than `utf8.contains(_:)`, which
    /// steps the view one index at a time: a table asks this of every plain
    /// `Text` cell on every pass, and its cells are often whole sentences.
    /// A string with no contiguous UTF-8 (a lazily bridged `NSString`) takes
    /// the element scan.
    var containsLineFeed: Bool {
        utf8.withContiguousStorageIfAvailable { bytes in
            guard let base = bytes.baseAddress else { return false }
            return unsafe memchr(base, Int32(UInt8(ascii: "\n")), bytes.count) != nil
        } ?? utf8.contains(UInt8(ascii: "\n"))
    }
}

// MARK: - Cell source

/// What a column draws in a row's cell, by the kind of declaration that built
/// the column.
enum _TableCellSource<Value> {
    /// A string the table lays out itself — a `String` key path's value.
    case string((Value) -> String)

    /// A `Text` from the column's content closure, as it reads under the
    /// context given: a key read again in the language the table's `\.locale`
    /// names (`Text.reading(in:)`), since a plain one is drawn as its string
    /// and never measured or drawn as a `Text`. A plain one is drawn exactly as
    /// a string would be; any other is rendered as the view it is.
    case text((Value, RenderContext) -> Text)

    /// Any other view from the column's content closure, rendered into the
    /// cell's rectangle under the context given.
    case view((Value, RenderContext) -> FrameBuffer)
}

// MARK: - Sort model

/// A table's sort-order binding, with its comparator type erased.
///
/// The renderer asks two questions of the sort order and makes one change to
/// it: is the order's primary comparator this column's, and in which direction;
/// and "apply a click on this column's header". Both are answered by closures
/// built where the comparator type is still known, so the renderer is not
/// generic over it.
struct _TableSortModel<Value> {
    /// The primary comparator's direction, when the primary comparator is the
    /// one a column with this (erased) comparator sorts by; `nil` otherwise.
    let primaryOrder: (Any) -> SortOrder?

    /// Applies a click on the header of a column with this (erased)
    /// comparator: flips the primary sort when it is already this column's,
    /// and otherwise makes this column the primary sort, ascending, keeping
    /// the displaced comparators behind it as tie-breaks.
    let toggle: (Any) -> Void

    /// Wraps `binding`.
    ///
    /// Two comparators name the same column when both are
    /// `KeyPathComparator`s over the same key path, whatever their direction
    /// and inner comparator: the order an app seeds its binding with need not
    /// spell the column's comparator exactly for the header to recognise it.
    /// Any other comparator type is compared whole, with its direction
    /// normalised.
    init<Sort: SortComparator>(_ binding: Binding<[Sort]>) where Sort.Compared == Value {
        primaryOrder = { erased in
            guard let column = erased as? Sort,
                let primary = binding.wrappedValue.first,
                Self.sameColumn(primary, column)
            else { return nil }
            return primary.order
        }
        toggle = { erased in
            guard let column = erased as? Sort else { return }
            var order = binding.wrappedValue
            if let first = order.first, Self.sameColumn(first, column) {
                order[0].order = first.order == .forward ? .reverse : .forward
            } else {
                var promoted = column
                promoted.order = .forward
                order.removeAll { Self.sameColumn($0, column) }
                order.insert(promoted, at: 0)
            }
            binding.wrappedValue = order
        }
    }

    /// Whether `lhs` and `rhs` order the rows by the same column.
    private static func sameColumn<Sort: SortComparator>(_ lhs: Sort, _ rhs: Sort) -> Bool
    where Sort.Compared == Value {
        if let lhs = lhs as? KeyPathComparator<Value>, let rhs = rhs as? KeyPathComparator<Value> {
            // The app's key paths: folded getters read alike, so the columns sort
            // alike (Tools/DedupCheck/manifest.json, `_TableSortModel`).
            // swiftlint:disable:next key_path_identity
            return lhs.keyPath == rhs.keyPath
        }
        var lhs = lhs
        var rhs = rhs
        lhs.order = .forward
        rhs.order = .forward
        return lhs == rhs
    }
}
