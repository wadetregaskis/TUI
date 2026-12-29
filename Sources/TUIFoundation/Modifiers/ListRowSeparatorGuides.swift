//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowSeparatorGuides.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The line

// Decisions A47 (where it starts and stops); A-D6L-2 (rule or hairline).
/// One separator line as a row draws it: the rule's ink, where it starts and
/// stops across the row's content, and whether it is a rule of its own or a
/// hairline.
///
/// `@usableFromInline`, with its fields (the module split's tier 2): TUILists
/// makes one for every row that draws a separator, and an `@inlinable` member of
/// a type that is only `package` is not serialised for another module to
/// inline, whatever it says. `Sendable` stated, as it was inferred while the
/// type was not usable from inline code: the compiler infers it only for types
/// that are not.
@usableFromInline
package struct ListRowSeparatorLine: Equatable, Sendable {
    /// The ink, or `nil` for the list's own (``defaultInk(palette:)``).
    @usableFromInline package var tint: Color?
    /// Cells of the row's content before the rule starts: the row's own
    /// ``HorizontalAlignment/listRowSeparatorLeading``, else 0 — the
    /// content's leading edge, as a macOS list insets its hairline to it.
    @usableFromInline package var leading = 0
    /// Where the rule stops, in cells from the content's leading edge: the
    /// row's own ``HorizontalAlignment/listRowSeparatorTrailing``, else `nil`
    /// — the row's trailing edge.
    @usableFromInline package var trailing: Int?
    /// Whether it is drawn as a hairline along the top of the row below
    /// (`ListSeparatorStyle.hairline`), which takes no row, rather than as a
    /// rule on a line of its own below the row (``takesRow``).
    @usableFromInline package var isHairline: Bool

    /// The memberwise initialiser, spelled out because the synthesized one is
    /// internal and TUILists makes these, for its lists.
    @inlinable
    package init(tint: Color? = nil, leading: Int = 0, trailing: Int? = nil, isHairline: Bool = false) {
        self.tint = tint
        self.leading = leading
        self.trailing = trailing
        self.isHairline = isHairline
    }

    /// Whether the row this separates draws it on a line of its own below
    /// itself: the rule does, the hairline does not.
    @inlinable
    package var takesRow: Bool { !isHairline }

    /// The cells of a content `width` cells wide the separator runs across.
    private func columns(width: Int) -> Range<Int> {
        let start = max(0, min(leading, width))
        return start..<max(start, min(trailing ?? width, width))
    }

    /// How much of the border's ink a separator with no tint of its own
    /// keeps, over the page's background.
    package static let defaultInkStrength = 0.5

    // The owner, 2026-10-28: a rule in the border's ink read as heavier than the rows.
    /// A separator's ink where nothing tinted it: the border's, faded half way
    /// into the page. Drawn in the border's ink itself, as a `Divider` is, a
    /// rule between every two rows read as heavier than the rows — as a macOS
    /// list's separator is fainter than its dividers.
    /// `listRowSeparatorTint(_:edges:)` states another.
    package static func defaultInk(palette: any Palette, surface: Color? = nil) -> Color {
        palette.border.opacity(defaultInkStrength, over: surface ?? palette.background)
    }

    /// This separator's ink: its tint, else ``defaultInk(palette:surface:)``.
    private func ink(palette: any Palette, surface: Color? = nil) -> Color {
        (tint ?? Self.defaultInk(palette: palette, surface: surface)).resolve(with: palette).opaqueSpelling
    }

    /// The rule drawn `width` cells wide (the row's content width).
    package func drawn(width: Int, palette: any Palette, surface: Color? = nil) -> String {
        let columns = columns(width: width)
        let ink = ink(palette: palette, surface: surface)
        return String.spaces(columns.lowerBound)
            + ANSIRenderer.colorize(String(repeating: "─", count: columns.count), foreground: ink)
            + String.spaces(width - columns.upperBound)
    }

    /// `line` — the row below's first line — marked for the hairline along its
    /// top (``HairlineMarker``): across the same cells the rule would run
    /// across, `offset` cells into the line, where the row's content starts.
    ///
    /// Unmarked where the ink has no RGB to draw a strip in: a palette slot
    /// the terminal never reported, which a blend cannot use either.
    package func markingHairline(
        on line: String, offset: Int, width: Int, palette: any Palette, surface: Color? = nil
    ) -> String {
        let columns = columns(width: width)
        guard !columns.isEmpty,
            let rgb = ink(palette: palette, surface: surface).rgbComponents
        else { return line }
        return HairlineMarker.marking(
            line, columns: (offset + columns.lowerBound)..<(offset + columns.upperBound),
            red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

// MARK: - Alignment guides

private enum ListRowSeparatorLeadingID: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> Double { 0 }
}

private enum ListRowSeparatorTrailingID: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> Double { Double(context.width) }
}

extension HorizontalAlignment {
    /// Where the rule under a `List` row begins.
    ///
    /// Set it on a view in the row to start the rule in line with that view:
    /// under a name rather than its icon, say. The rule starts where the row's
    /// content puts it — set on the row's view, or carried up by a stack from
    /// one of its children, as any explicit guide is — and at the content's
    /// leading edge where nothing sets it.
    ///
    /// ```swift
    /// List {
    ///     ForEach(favoriteFoods) { food in
    ///         HStack {
    ///             Text(food.emoji)
    ///             Text(food.name)
    ///                 .alignmentGuide(.listRowSeparatorLeading) {
    ///                     $0[.leading]
    ///                 }
    ///         }
    ///     }
    /// }
    /// ```
    public static let listRowSeparatorLeading = Self(ListRowSeparatorLeadingID.self)

    /// Where the rule under a `List` row ends.
    ///
    /// Set it on a view in the row to stop the rule in line with that view.
    /// The rule stops at the row's trailing edge where nothing sets it.
    public static let listRowSeparatorTrailing = Self(ListRowSeparatorTrailingID.self)
}

// MARK: - Reading a row's guides

extension View {
    /// Whether a view of this type may set a separator guide: a custom guide, so
    /// one that holds no guide, or only guides of other kinds, answers from its
    /// type (``GuideKind/mayBeReported(by:)``).
    static var mayReportSeparatorGuides: Bool {
        GuideKind.custom.mayBeReported(by: self)
    }

    /// The separator a row of this view, laid out at `size` in `context`, draws with
    /// its own guides — `nil` where the view sets neither, which every view whose
    /// type cannot hold one answers without being asked
    /// (``View/mayReportSeparatorGuides``).
    func listRowSeparatorGuides(size: (width: Int, height: Int), context: RenderContext) -> (
        leading: Int?, trailing: Int?
    )? {
        guard Self.mayReportSeparatorGuides else { return nil }
        var measuring = context
        measuring.isMeasuring = true
        let dimensions = ViewDimensions(width: size.width, height: size.height)
        let leading = AlignmentGuideQuery.horizontal(.listRowSeparatorLeading).explicitValue(of: self, in: dimensions, context: measuring)
        let trailing = AlignmentGuideQuery.horizontal(.listRowSeparatorTrailing).explicitValue(of: self, in: dimensions, context: measuring)
        guard leading != nil || trailing != nil else { return nil }
        return (leading.map(ListRowSeparatorLine.column), trailing.map(ListRowSeparatorLine.column))
    }
}

extension ListRowSeparatorLine {
    // Hunt 11-20, CONC-2: `Int(_:)` trapped on a guide that was not a number.
    /// A separator guide's value as a column: rounded, and held by `Int(cells:)`.
    ///
    /// The value is whatever the app's closure returned, and `Int(_:)` trapped on
    /// the first walk that reported the row when it was not a
    /// number, an infinity — `d.width / d.height` legitimately is, on a row
    /// squeezed to no height — or past 2^63. Held to ±2^30, not to the row: a guide
    /// outside it keeps its meaning, and the separator is clamped where it is
    /// drawn; NaN is column 0.
    fileprivate static func column(ofGuide guide: Double) -> Int {
        Int(cells: guide.rounded())
    }
}

extension ChildView {
    /// Reports the separator guides this child sets, laid out at `size` in its
    /// container's `context`, against list row `row` — nothing where it sets none,
    /// which a child whose type cannot hold a guide answers with one stored flag,
    /// and one whose type cannot hold a separator guide from its type
    /// (``ChildView/mayHaveExplicitGuide(_:)``).
    package func reportSeparatorGuides(size: (width: Int, height: Int), row: Int, context: RenderContext) {
        guard mayHaveExplicitGuide(.horizontal(.listRowSeparatorLeading)), !context.isMeasuring,
            let reports = context.environment.listRowEditRestrictions
        else { return }
        let dimensions = ViewDimensions(width: size.width, height: size.height)
        let leading = explicitGuide(.horizontal(.listRowSeparatorLeading), at: dimensions, context: context)
        let trailing = explicitGuide(.horizontal(.listRowSeparatorTrailing), at: dimensions, context: context)
        guard leading != nil || trailing != nil else { return }
        reports.reportSeparatorGuides(row: row, (leading.map(ListRowSeparatorLine.column), trailing.map(ListRowSeparatorLine.column)))
    }
}
