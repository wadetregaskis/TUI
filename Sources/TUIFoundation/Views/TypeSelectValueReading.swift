//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectValueReading.swift
//
//  A list row's type-select text read off its view, without drawing the row
//  (TYPESELECT-FAST).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIView

extension TypeSelectReading {
    // PROFILE-ROUND-2. The last list item is TYPESELECT-REST, in TypeSelectValueReading+Views.swift.
    /// What a row of the app's own says of its type-select text without being
    /// drawn: how its drawn first line begins, or all of it — or `nil` where its
    /// view is not one this reads, and the row is drawn as a measure to be read,
    /// as every such row was.
    ///
    /// Type select asks every row it passes for its text, and a prefix no row
    /// starts with passes them all: on a 10,000-row list of `HStack { Text(name);
    /// Spacer(); Text(detail) }` rows, drawing each as a measure was about
    /// 150 ms of the first key. The row's line is that of its
    /// view drawn at `context`'s width, read as type select reads a drawn row:
    /// its first line, without its styling or the spaces around it
    /// (`LazyListRowContent.typeSelectText(drawnIn:)`). This reads it off the
    /// views it is made of where they say exactly what they draw:
    ///
    /// - a `Text` with no runs, drawn on one line whole (``Text/typeSelectLine(width:context:)``);
    /// - a `Spacer`, which draws blanks;
    /// - an `HStack` of those, whose children all fit side by side at their
    ///   ideal widths, so none is cut: each is then drawn whole, one beside the
    ///   next, in its order, with the gaps the layout charges between them;
    /// - a view of the app's own with no dynamic property, through its `body`,
    ///   evaluated as a render evaluates it (`RenderWalk.evaluateCompositeBody(of:context:)`);
    /// - and a `Label` of a
    ///   `Text` and a symbol in TUI's own label styles, a symbol
    ///   (`Image(systemName:)`), a `VStack` of one-line views, whose first line
    ///   is its first view's, and a `.badge` or `.swipeActions` row, whose words
    ///   are its content's.
    ///
    /// Anything else — another modifier, a picture, a stack that does not fit —
    /// is not read, and the row is drawn. What follows a spacer between
    /// words is not known (the spacer's width is the layout's), so such a line
    /// is read as its beginning (``TypeSelectReading/beginning(_:)``), which
    /// decides every prefix that does not reach past it.
    ///
    /// - Parameter context: The context the row is drawn in, as a measure.
    @MainActor
    package static func reading(ofRowValue row: any View, context: RenderContext) -> TypeSelectReading? {
        // The row's pieces, written in order by every view of it read, into one
        // array: a stack's own, appended to its parent's, grew an array a stack.
        var pieces: [TypeSelectLine.Piece] = []
        pieces.reserveCapacity(8)
        guard let extent = TypeSelectLine.extent(of: row, context: context, into: &pieces),
            extent.width <= context.availableWidth
        else { return nil }
        return TypeSelectLine.reading(of: pieces)
    }
}

/// A view's one drawn line, as type select reads it: its words and blanks in
/// order (``Piece``), and the fewest cells it is drawn in (``Extent``).
enum TypeSelectLine {
    /// A run of the line.
    enum Piece {
        /// Characters drawn as they are written.
        case words(String)
        /// Blank cells, as many as the layout gives: a spacer's, or a gap.
        case blank
    }

    /// How much of a row a view's line takes.
    struct Extent {
        /// The fewest cells the line is drawn in: its words', its spacers'
        /// least and its gaps'.
        var width: Int
        /// Whether the line takes more width than ``width`` when offered it
        /// (it holds a spacer), as a stack's child that fills.
        var fills: Bool
        /// Whether the line is a column's first (`_VStackCore`), whose width
        /// is its widest line's: ``width`` is this line's alone, so a row of
        /// such a column is drawn, not read.
        var isColumn = false
    }

    /// The line of `pieces`, left to right, as type select reads it drawn:
    /// trimmed of the blanks around it — all of it where no words follow a
    /// blank inside it, and otherwise its words up to the first such blank,
    /// which the line begins with.
    static func reading(of pieces: [Piece]) -> TypeSelectReading? {
        var head = ""
        var index = pieces.startIndex
        // The blanks before the first words are trimmed away, as are words
        // that are only spaces.
        while index < pieces.endIndex, !Self.hasWords(pieces[index]) { index += 1 }
        guard index < pieces.endIndex else { return nil }
        while index < pieces.endIndex, case .words(let words) = pieces[index] {
            head += words
            index += 1
        }
        let trimmed = head.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // Words after a blank: the blank's width is the layout's, so what the
        // line holds from there is not known.
        if pieces[index...].contains(where: Self.hasWords) { return .beginning(trimmed) }
        return .whole(trimmed)
    }

    /// Whether `piece` draws anything but blanks.
    private static func hasWords(_ piece: Piece) -> Bool {
        // A gap of no cells is empty words, before nearly every row's first
        // view: answered here, not by Foundation's trimming.
        guard case .words(let words) = piece, !words.isEmpty else { return false }
        // An ASCII byte other than a space or a tab is a character no
        // trimming of whitespace takes, found without asking Foundation.
        if words.utf8.contains(where: { $0 < 0x80 && $0 != 0x20 && $0 != 0x09 }) { return true }
        return !words.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// A view that knows the one line it draws, as type select reads it
/// (``TypeSelectLine``): its pieces written into `pieces`, and its extent —
/// `nil` where it does not draw one line it can say.
@MainActor
protocol TypeSelectLineReading {
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent?
}

extension TypeSelectLine {
    /// `view`'s one drawn line at `context`, its pieces written into `pieces`,
    /// or `nil` where it is not a view ``TypeSelectReading/reading(ofRowValue:context:)``
    /// reads.
    @MainActor
    static func extent(
        of view: any View, context: RenderContext, into pieces: inout [TypeSelectLine.Piece]
    ) -> TypeSelectLine.Extent? {
        func read<V: View>(_ view: V) -> TypeSelectLine.Extent? {
            if let text = view as? Text { return text.typeSelectLine(context: context, into: &pieces) }
            if let reading = view as? any TypeSelectLineReading {
                return reading.typeSelectLine(context: context, into: &pieces)
            }
            // A view of the app's own, through its body: only one that holds no
            // dynamic property — no `@State` to bind, no `@Environment` to fill —
            // and so whose body is a function of its stored values alone. One
            // whose properties the render would prepare is drawn instead.
            guard V.Body.self != Never.self, context.stateStorage != nil,
                !(V.self is any ChildViewProvider.Type), !(V.self is any Renderable.Type),
                SlotPlan.propertyPlan(for: V.self) == nil, StackGuard.hasHeadroomUncounted()
            else { return nil }
            let body = RenderWalk.evaluateCompositeBody(of: view, context: context)
            return extent(of: body, context: context.withChildIdentity(type: V.Body.self), into: &pieces)
        }
        return read(view)
    }
}

@MainActor extension Text: TypeSelectLineReading {
    /// The one line this text draws at `context`'s width
    /// (``typeSelectLine(width:context:)``), as a piece of a row's line.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        guard let line = typeSelectLine(width: context.availableWidth, context: context) else { return nil }
        pieces.append(.words(line.words))
        return TypeSelectLine.Extent(width: line.width, fills: false)
    }
}

// Not in the `@MainActor` extension above: there `isControl` would be
// main-actor isolated too, and the predicate made of it checks the executor
// at every scalar it is asked of (`swift_task_isCurrentExecutor`), which
// cost the first scan of 10,000 plain rows (Stress `list-typeselect` at
// scale 10) 66 → 75 ms.
extension Text {
    /// The words this text draws, and their width, where laid out in `width`
    /// cells it draws them on one line, every character shown — as type
    /// select reads a row made of it (``TypeSelectReading/reading(ofRowValue:context:)``).
    /// `nil` for a text of runs (an attributed or concatenated text, a link),
    /// one that wraps, and one holding a control character, which its
    /// drawing would not show as written.
    ///
    /// Its words as ``fitsWhole(width:height:context:)`` lays them out: in
    /// the context's language, cased and redacted as drawn, wrapped at `width`.
    @MainActor
    func typeSelectLine(width: Int, context: RenderContext) -> (words: String, width: Int)? {
        guard width > 0 else { return nil }
        if localization != nil, let read = relocalized(in: context) {
            return read.typeSelectLine(width: width, context: context)
        }
        guard runs == nil else { return nil }
        let font = resolvedFont(stating: style.font, context: context)
        let textCase = cascadedAttributes(context: context, font: font).effectiveTextCase
        let shown = shownWords(in: context.environment)
        let displayed = Self.displayString(
            shown.content, textCase: textCase, redaction: context.environment.effectiveRedactionReasons,
            context: context)
        let wrapped = TextWrapping.wrapMeasured(displayed, width: width)
        guard wrapped.lines.count == 1, !wrapped.brokeAWord, let lineWidth = wrapped.widths.first, lineWidth <= width
        else { return nil }
        let words = wrapped.lines[0]
        guard !words.unicodeScalars.contains(where: Self.isControl) else { return nil }
        return (words, lineWidth)
    }

    /// Whether `scalar` is a C0 or C1 control or DEL: drawn as something
    /// other than itself, or not at all.
    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value)
    }
}

@MainActor extension _HStackCore: TypeSelectLineReading {
    // TYPESELECT-REST.
    /// The row's line where every child is a view whose line is known and all
    /// of them fit side by side at their least widths, with the row's gaps:
    /// then the layout gives each at least its ideal width
    /// (`resolvedLayout`), none is cut, and each is drawn whole beside the
    /// last.
    ///
    /// The gaps are the layout's (the row's `spacing`, or what each pair asks
    /// for), charged as the drawing charges them (`StackGapWalk`): before a
    /// child that draws cells, from the last before it that drew any. So a gap
    /// is as many spaces as that says where every child between the two is
    /// known to draw none — `HStack { Text("▸"); Text(title) }` reads as the
    /// whole `▸ title`. Beside a spacer, what is drawn is
    /// the layout's, and the gap is a blank of unknown width: a line with
    /// words after one is read as its beginning. A child that fills but is no
    /// spacer shares the row with its neighbours and may cut them, so a row
    /// holding one is drawn.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        // A negative spacing overlaps neighbours, the later drawn over the
        // earlier.
        guard overflow == .clip, spacing >= 0 else { return nil }
        let children = resolveChildViews(from: content, context: context)
        let gaps = gaps(between: children, context: context)
        var widths: [Int] = []
        var fills: [Bool] = []
        widths.reserveCapacity(children.count)
        fills.reserveCapacity(children.count)
        // The last child that drew cells, and whether every child after it
        // is known to draw none.
        var lastDrawing: Int?
        var settled = true
        for (index, child) in children.enumerated() {
            // A view leaving, drawn where it was, lies over the others.
            guard !child.isDeparting else { return nil }
            // The gap before the child, written once its width is known.
            let gap = pieces.count
            pieces.append(.blank)
            if child.isSpacer {
                pieces.append(.blank)
                widths.append(child.spacerLength(along: .horizontal))
                fills.append(true)
                settled = false
                continue
            }
            guard
                let line = TypeSelectLine.extent(
                    of: child.wrappedView, context: child.renderContext(under: context), into: &pieces),
                !line.isColumn
            else { return nil }
            // A child that fills but is no spacer (a stack holding one) is
            // dealt an equal share of the row with the others, not set aside
            // as a spacer is (`LinearSpace.distribute`), so a text beside it
            // may be cut with cells to spare: the corpus's "a filling stack
            // between" drew `İstanbu` in 24 cells. Drawn, not read.
            guard !line.fills else { return nil }
            widths.append(line.width)
            fills.append(false)
            guard line.width > 0 else {
                // No cells, so no gap before it.
                pieces[gap] = .words("")
                continue
            }
            if settled {
                // `StackGapWalk.gap(before:extent:)`: none before the first
                // child that draws.
                var width = 0
                if let lastDrawing { width = gaps.between(lastDrawing, index) }
                guard width >= 0 else { return nil }
                pieces[gap] = .words(String.spaces(width))
            }
            lastDrawing = index
            settled = true
        }
        // What the row's ideal-width ask adds up, gaps as the layout charges
        // them (`resolvedLayout(_:gaps:availableWidth:asksIdealWidth:context:)`).
        var total = 0
        for width in widths { total += width }
        total += max(0, gaps.total(count: widths.count, occupies: { fills[$0] || widths[$0] > 0 }, extent: { widths[$0] }))
        return TypeSelectLine.Extent(width: total, fills: fills.contains(true))
    }
}
