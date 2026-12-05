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

/// What a row of the app's own says of its type-select text without being
/// drawn: how its drawn first line begins, or all of it — or `nil` where its
/// view is not one this reads, and the row is drawn as a measure to be read,
/// as every such row was.
///
/// Type select asks every row it passes for its text, and a prefix no row
/// starts with passes them all: on a 10,000-row list of `HStack { Text(name);
/// Spacer(); Text(detail) }` rows, drawing each as a measure was about
/// 150 ms of the first key (PROFILE-ROUND-2). The row's line is that of its
/// view drawn at `context`'s width, read as type select reads a drawn row:
/// its first line, without its styling or the spaces around it
/// (`LazyListRowContent.typeSelectText(drawnIn:)`). This reads it off the
/// views it is made of where they say exactly what they draw:
///
/// - a `Text` with no runs, drawn on one line whole (``Text/typeSelectLine(width:context:)``);
/// - a `Spacer`, which draws blanks;
/// - an `HStack` of those, whose children all fit side by side at their
///   ideal widths, so none is cut: each is then drawn whole, one beside the
///   next, in its order;
/// - a view of the app's own with no dynamic property, through its `body`,
///   evaluated as a render evaluates it (`evaluateCompositeBody(of:context:)`).
///
/// Anything else — a modifier, an image, a `Label`, a stack that does not
/// fit — is not read, and the row is drawn. What follows a spacer between
/// words is not known (the spacer's width is the layout's), so such a line
/// is read as its beginning (``TypeSelectReading/beginning(_:)``), which
/// decides every prefix that does not reach past it.
///
/// - Parameter context: The context the row is drawn in, as a measure.
@MainActor
package func typeSelectReading(ofRowValue row: any View, context: RenderContext) -> TypeSelectReading? {
    // The row's pieces, written in order by every view of it read, into one
    // array: a stack's own, appended to its parent's, grew an array a stack.
    var pieces: [TypeSelectLine.Piece] = []
    pieces.reserveCapacity(8)
    guard let extent = typeSelectLine(of: row, context: context, into: &pieces),
        extent.width <= context.availableWidth
    else { return nil }
    return TypeSelectLine.reading(of: pieces)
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
        guard case .words(let words) = piece else { return false }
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

/// `view`'s one drawn line at `context`, its pieces written into `pieces`,
/// or `nil` where it is not a view ``typeSelectReading(ofRowValue:context:)``
/// reads.
@MainActor
func typeSelectLine(
    of view: any View, context: RenderContext, into pieces: inout [TypeSelectLine.Piece]
) -> TypeSelectLine.Extent? {
    func read<V: View>(_ view: V) -> TypeSelectLine.Extent? {
        if let text = view as? Text {
            guard let line = text.typeSelectLine(width: context.availableWidth, context: context) else { return nil }
            pieces.append(.words(line.words))
            return TypeSelectLine.Extent(width: line.width, fills: false)
        }
        if let reading = view as? any TypeSelectLineReading {
            return reading.typeSelectLine(context: context, into: &pieces)
        }
        // A view of the app's own, through its body: only one that holds no
        // dynamic property — no `@State` to bind, no `@Environment` to fill —
        // and so whose body is a function of its stored values alone. One
        // whose properties the render would prepare is drawn instead.
        guard V.Body.self != Never.self, context.stateStorage != nil,
            !(V.self is any ChildViewProvider.Type), !(V.self is any Renderable.Type),
            propertyPlan(for: V.self) == nil, StackGuard.hasHeadroomUncounted()
        else { return nil }
        let body = evaluateCompositeBody(of: view, context: context)
        return typeSelectLine(of: body, context: context.withChildIdentity(type: V.Body.self), into: &pieces)
    }
    return read(view)
}

extension Text {
    /// The words this text draws, and their width, where laid out in `width`
    /// cells it draws them on one line, every character shown — as type
    /// select reads a row made of it (``typeSelectReading(ofRowValue:context:)``).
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
    /// The row's line where every child is a view whose line is known and all
    /// of them fit side by side at their least widths, with the row's gaps:
    /// then the layout gives each at least its ideal width
    /// (`resolvedLayout`), none is cut, and each is drawn whole beside the
    /// last. The gaps are blanks of the layout's own width (the row's
    /// `spacing`, or what each pair asks for).
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        // A negative spacing overlaps neighbours, the later drawn over the
        // earlier.
        guard overflow == .clip, spacing >= 0 else { return nil }
        let children = resolveChildViews(from: content, context: context)
        var widths: [Int] = []
        var fills: [Bool] = []
        widths.reserveCapacity(children.count)
        fills.reserveCapacity(children.count)
        for child in children {
            // A view leaving, drawn where it was, lies over the others.
            guard !child.isDeparting else { return nil }
            if !widths.isEmpty { pieces.append(.blank) }
            if child.isSpacer {
                pieces.append(.blank)
                widths.append(child.spacerLength(along: .horizontal))
                fills.append(true)
                continue
            }
            guard
                let line = TUIFoundation.typeSelectLine(
                    of: child.wrappedView, context: child.renderContext(under: context), into: &pieces)
            else { return nil }
            widths.append(line.width)
            fills.append(line.fills)
        }
        // What the row's ideal-width ask adds up, gaps as the layout charges
        // them (`resolvedLayout(_:gaps:availableWidth:asksIdealWidth:context:)`).
        let gaps = gaps(between: children, context: context)
        var total = 0
        for width in widths { total += width }
        total += max(0, gaps.total(count: widths.count, occupies: { fills[$0] || widths[$0] > 0 }, extent: { widths[$0] }))
        return TypeSelectLine.Extent(width: total, fills: fills.contains(true))
    }
}
