//  🖥️ TUI — A Terminal UI framework for Swift
//  Text+Attributed.swift
//
//  `Text(AttributedString)`: an attributed string's runs as a `Text`'s runs,
//  each with the attributes a terminal cell can carry.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

@MainActor extension Text {
    /// Creates a text view that displays styled attributed content — mirrors
    /// SwiftUI's `init(_:)` for an `AttributedString`.
    ///
    /// ```swift
    /// var content = AttributedString("Blue text")
    /// content.foregroundColor = .blue
    /// Text(content)
    /// ```
    ///
    /// Each run of the string becomes a run of this text, drawn with the
    /// attributes of ``AttributeScopes/SwiftUIAttributes``:
    /// foreground and background colour, semantic font (bold from semibold up,
    /// faint from light down, italic), and an underline or strikethrough.
    /// Where Foundation has `inlinePresentationIntent` (on Apple platforms),
    /// its strong emphasis draws bold, its emphasis italic and
    /// its strikethrough struck through, so a string parsed from Markdown there
    /// draws as it does in SwiftUI; its code spans are already monospaced.
    ///
    /// A run carrying Foundation's `link` draws as a link: in the accent colour
    /// (which follows ``View/tint(_:)-(S?)``, as SwiftUI's links do) unless the run
    /// states a colour of its own, underlined as a ``Link`` is (see
    /// ``View/linkUnderline(_:)``), and as a real OSC 8 hyperlink wherever the
    /// terminal honours one (``View/terminalHyperlinks(_:)``). And it is a
    /// control, as a ``Link`` is: a Tab stop that breathes while it holds the
    /// focus, opened by Return, Space or a click through the environment's
    /// ``OpenURLAction`` (or copied, under ``View/linkActivation(_:)``) with its
    /// destination shown in a popover, and ``Link``'s menu on Shift+F10 or a
    /// right-click — unless ``View/linkDisplay(_:)`` writes the destination out,
    /// the text is disabled, or it is in a list's row, where it is none.
    /// A paragraph's `alignment` places each of its lines within the text's
    /// width (its widest line), as ``View/multilineTextAlignment(_:)`` places
    /// a text's lines, and wins over that modifier for its own lines. A
    /// paragraph's `lineHeight` puts blank rows after each of its lines, its
    /// factor rounded to whole rows (`multiple(factor: 2)` one; see
    /// `ParagraphLineRows`), beside any ``View/lineSpacing(_:)``. Every other
    /// attribute is ignored, as SwiftUI ignores them.
    ///
    /// The string's attributes take precedence over the text's modifiers, which
    /// is SwiftUI's rule: in
    ///
    /// ```swift
    /// Text(content).foregroundStyle(.red)
    /// ```
    ///
    /// the runs that state a colour keep it and the rest are red. A modifier
    /// combines with the attributes it does not contradict — `.italic()` on a
    /// bold run makes it bold italic — and cannot take back one the string
    /// states: `.bold(false)` leaves a bold run bold. The result is one text,
    /// as a concatenation is: it wraps, truncates and measures as a whole.
    ///
    /// - Parameter attributedContent: An attributed string to style and
    ///   display, in accordance with its attributes.
    ///
    /// - Note: `@_disfavoredOverload`, as SwiftUI declares it: an
    ///   `AttributedString` is expressible by a string literal too, so without
    ///   it `Text("")` would be ambiguous between this and
    ///   ``init(_:tableName:bundle:comment:)`` — and a literal must stay a key.
    @_disfavoredOverload
    nonisolated public init(_ attributedContent: AttributedString) {
        self.init(verbatim: String(attributedContent.characters))
        runs = Self.styledRuns(of: attributedContent)
    }

    /// The runs a text drawing `string` keeps: ``runs(of:)``, or `nil` for a
    /// string with nothing to say about its one run, which is a plain text and
    /// takes a plain text's path. Shared with a live text whose format's output
    /// is attributed (`FormattedTimeSource`), which reads it off the main actor.
    nonisolated static func styledRuns(of string: AttributedString) -> [Run]? {
        let runs = runs(of: string)
        return runs.count > 1
            || runs.first.map({
                $0.style != TextStyle() || $0.link != nil || $0.alignment != nil || $0.lineRows != nil
            }) == true
            ? runs : nil
    }

    // See Documentation/Windows port.md, "Toolchain".
    /// The runs of `string`, neighbours drawn alike merged into one.
    ///
    /// On Windows, by its characters rather than its runs: a program there that
    /// uses `AttributedString.runs` does not link with Swift 6.3.3. Its `Runs`
    /// holds a `RangeSet` of `BigString.Index`, a type of Foundation's
    /// `_FoundationCollections`, which Foundation's DLL builds in and does not
    /// export, so the metadata the inlined `Runs` needs is a symbol no library
    /// defines. A character's own
    /// substring reads its attributes through Foundation's code, which links,
    /// and the characters drawn alike are gathered into one run. Gathered in a
    /// string of their own and added once: merged into the last run a character
    /// at a time, as ``append(_:to:)`` merges, each character copied the run so
    /// far, and an 80,000-character text took 2 s (measured, `-O`).
    nonisolated static func runs(of string: AttributedString) -> [Run] {
        var result: [Run] = []
        #if os(Windows)
            var gathered = ""
            var gatheredStyle = TextStyle()
            var gatheredLink: URL?
            var gatheredAlignment: TextAlignment?
            var gatheredLineRows: Int?
            var index = string.startIndex
            while index < string.endIndex {
                let next = string.characters.index(after: index)
                let piece = string[index..<next]
                let style = Self.style(of: piece)
                let link = piece.link
                let alignment = piece.drawnParagraphAlignment
                let lineRows = Self.lineRows(of: piece)
                if gathered.isEmpty || style != gatheredStyle || link != gatheredLink
                    || alignment != gatheredAlignment || lineRows != gatheredLineRows
                {
                    if !gathered.isEmpty {
                        result.append(
                            Run(
                                text: gathered, style: gatheredStyle, link: gatheredLink, alignment: gatheredAlignment,
                                lineRows: gatheredLineRows))
                    }
                    gathered = ""
                    gatheredStyle = style
                    gatheredLink = link
                    gatheredAlignment = alignment
                    gatheredLineRows = lineRows
                }
                gathered.append(contentsOf: piece.characters)
                index = next
            }
            if !gathered.isEmpty {
                result.append(
                    Run(
                        text: gathered, style: gatheredStyle, link: gatheredLink, alignment: gatheredAlignment,
                        lineRows: gatheredLineRows))
            }
        #else
            for run in string.runs {
                append(string[run.range], to: &result)
            }
        #endif
        return result
    }

    /// Appends `piece`, a stretch of an attributed string drawn alike, to
    /// `runs`: into the last run where that is drawn alike too.
    nonisolated private static func append(_ piece: AttributedSubstring, to runs: inout [Run]) {
        let text = String(piece.characters)
        guard !text.isEmpty else { return }
        let style = Self.style(of: piece)
        let link = piece.link
        let alignment = piece.drawnParagraphAlignment
        let lineRows = Self.lineRows(of: piece)
        if let last = runs.last, last.style == style, last.link == link, last.live == nil,
            last.alignment == alignment, last.lineRows == lineRows
        {
            runs[runs.count - 1] = Run(
                text: last.text + text, style: style, link: link, alignment: alignment, lineRows: lineRows)
        } else {
            runs.append(Run(text: text, style: style, link: link, alignment: alignment, lineRows: lineRows))
        }
    }

    /// The rows each line of `piece`'s paragraph takes, `nil` for one: one row
    /// a line is no line height at all.
    nonisolated private static func lineRows(of piece: AttributedSubstring) -> Int? {
        let rows = piece.drawnLineRows
        return rows > 1 ? rows : nil
    }

    // G3 L4, A-ATTRED-3.
    /// What `run` draws in its cells as a `Text` of it draws them with nothing
    /// else said: its colours, unresolved; bold, faint and italic from its
    /// font's tier and weight (``Font``: semibold and up bold, light and down
    /// faint) under what it states itself; and its lines. For a `TextEditor`
    /// drawing the same value, so the two agree. `run`
    /// is a stretch drawn alike, as `style(of:)` reads one.
    ///
    /// - Parameter environmentFont: The font a `Font.default` stands for.
    nonisolated package static func cellStyle(
        of run: AttributedSubstring, environmentFont: Font?
    ) -> AttributedRunCellStyle {
        let style = style(of: run)
        let font = style.font.flatMap { $0 }?.resolvingDefault(against: environmentFont)
        let base = font?.defaultAttributes ?? StyleAttributes()
        return AttributedRunCellStyle(
            foreground: style.foregroundColor, background: style.backgroundColor,
            isBold: style.isBold ?? base.bold ?? false, isDim: style.isDim ?? base.dim ?? false,
            isItalic: style.isItalic ?? base.italic ?? false,
            underline: style.underline.flatMap { $0 }, strikethrough: style.strikethrough.flatMap { $0 })
    }

    /// What `run` states, as a run's own style: only what it states, so the
    /// text's modifiers and the environment fill in the rest. `run` is drawn
    /// alike throughout, so each attribute it reads has one value over it.
    nonisolated private static func style(of run: AttributedSubstring) -> TextStyle {
        var style = TextStyle()
        if let color = run.foregroundColor {
            style.foregroundColor = color
        }
        if let color = run.backgroundColor {
            style.backgroundColor = color
        }
        if let font = run.font {
            style.font = .some(font)
        }
        if let line = run.underlineStyle {
            style.underline = .some(line)
        }
        if let line = run.strikethroughStyle {
            style.strikethrough = .some(line)
        }
        // `InlinePresentationIntent` is Darwin Foundation's: swift-foundation
        // has neither it nor the Markdown initializer that sets it (checked on
        // the 6.3.3 static Linux SDK), so on Linux there is nothing to read.
        #if canImport(Darwin)
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.stronglyEmphasized) { style.isBold = true }
                if intent.contains(.emphasized) { style.isItalic = true }
                if intent.contains(.strikethrough) { style.isStrikethrough = true }
            }
        #endif
        return style
    }
}

/// What a run of an `AttributedString` draws in its cells, as a `Text` of it
/// draws them with nothing else said (``Text/cellStyle(of:environmentFont:)``).
package struct AttributedRunCellStyle: Equatable, Sendable {
    /// The run's own ink, unresolved, or `nil` for the drawer's.
    package var foreground: Color?
    /// The run's own field, unresolved, or `nil` for the drawer's.
    package var background: Color?
    package var isBold: Bool
    package var isDim: Bool
    package var isItalic: Bool
    package var underline: Text.LineStyle?
    package var strikethrough: Text.LineStyle?
}
