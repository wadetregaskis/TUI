//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+RichClipboard.swift
//
//  Styled `TextEditor` copy/cut HTML export over OSC 5522 (`text/html`):
//  serialises `AttributedString` runs, links and syntax-highlighter runs over
//  the copied span or rectangular block, spelled as a screen selection's copy is
//  (`RichTextHTML`, in `ScreenSelection+RichText.swift`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIStyling

extension TextEditorHandler {
    /// Rich clipboard representations (`text/html`) for the linear selection
    /// `span`, or `[]` when the editor is unstyled, secure, or the span is
    /// empty, and where the clipboard would take the text alone: on most
    /// terminals, where a copy wrote all of a selection as HTML to drop it.
    func selectedRepresentations(_ span: SelectionSpan) -> [ClipboardRepresentation] {
        guard !isSecure, drawsLineStyles, clipboard.takesRepresentations() else { return [] }
        let lines = readLines()
        let (start, end) = clamped(span, in: lines)
        let (lo, hi) = (end.line, end.column) < (start.line, start.column) ? (end, start) : (start, end)
        let segments: [(line: Int, characters: Range<Int>)]
        if lo.line == hi.line {
            segments = [(lo.line, lo.column..<hi.column)]
        } else {
            var parts: [(line: Int, characters: Range<Int>)] = [(lo.line, lo.column..<lines[lo.line].count)]
            for line in (lo.line + 1)..<hi.line {
                parts.append((line, 0..<lines[line].count))
            }
            parts.append((hi.line, 0..<hi.column))
            segments = parts
        }
        return richRepresentations(for: segments, in: lines)
    }

    /// Rich clipboard representations (`text/html`) for a rectangular block
    /// selection, or `[]` when the editor is unstyled, secure, or the block has
    /// no characters, and where the clipboard would take the text alone.
    func blockRepresentations(_ block: TextEditorBlock) -> [ClipboardRepresentation] {
        guard !isSecure, drawsLineStyles, clipboard.takesRepresentations() else { return [] }
        let lines = readLines()
        return richRepresentations(for: blockSpans(block), in: lines)
    }

    /// Encodes `segments` into `[ClipboardRepresentation(type: "text/html", ...)]`
    /// when non-empty.
    private func richRepresentations(
        for segments: [(line: Int, characters: Range<Int>)],
        in lines: EditorLines
    ) -> [ClipboardRepresentation] {
        guard !segments.isEmpty, segments.contains(where: { !$0.characters.isEmpty }) else { return [] }

        var styledCache: [Int: [EditorStyledRun]] = [:]
        var linksCache: [Int: [(columns: Range<Int>, url: URL)]] = [:]
        let editorLayout = attributedSource != nil ? layout() : nil

        func styledRuns(ofLine line: Int) -> [EditorStyledRun] {
            if let cached = styledCache[line] { return cached }
            let runs: [EditorStyledRun]
            if let layer = highlightLayer {
                runs = highlightedStyles(ofLine: line, in: layer)
            } else if let styler = lineStyler {
                runs = lineStyleCache.runs(ofLine: line, reading: styler)
            } else {
                runs = []
            }
            styledCache[line] = runs
            return runs
        }

        func linkRuns(ofLine line: Int) -> [(columns: Range<Int>, url: URL)] {
            if let cached = linksCache[line] { return cached }
            guard let source = attributedSource, let editorLayout, line < editorLayout.lines.count else {
                linksCache[line] = []
                return []
            }
            let value = source.value
            let lower = value.characters.index(value.startIndex, offsetBy: editorLayout.characterStarts[line])
            let upper = value.characters.index(lower, offsetBy: editorLayout.lines[line].count)
            var found: [(columns: Range<Int>, url: URL)] = []
            var cursor = lower
            var column = 0
            for run in value[lower..<upper].runs {
                let start = column
                while cursor < run.range.upperBound {
                    cursor = value.characters.index(after: cursor)
                    column += 1
                }
                if let url = run.link, column > start {
                    found.append((start..<column, url))
                }
            }
            linksCache[line] = found
            return found
        }

        let rows = segments.map { segment in
            Self.htmlRow(
                line: lines[segment.line],
                characters: segment.characters,
                styledRuns: styledRuns(ofLine: segment.line),
                linkRuns: linkRuns(ofLine: segment.line))
        }
        return [ClipboardRepresentation(type: "text/html", text: RichTextHTML.document(rows: rows))]
    }

    /// Formats one line slice into HTML `<span>` / `<a>` runs (`RichTextHTML`).
    ///
    /// A stretch of characters in one style at a time, from the edges of
    /// `styledRuns` and `linkRuns`, both ascending and apart: asked of every
    /// character, its style and its string were most of a large copy's time.
    static func htmlRow(
        line: TextCharacters,
        characters range: Range<Int>,
        styledRuns: [EditorStyledRun],
        linkRuns: [(columns: Range<Int>, url: URL)]
    ) -> String {
        guard !range.isEmpty else { return "" }
        struct RunStyle: Equatable {
            var foreground: Color?
            var background: Color?
            var decoration: CellDecoration
            var link: URL?
        }

        var styleCursor = 0
        var linkCursor = 0
        func style(at column: Int) -> RunStyle {
            let styled = EditorStyledRun.run(at: column, in: styledRuns, cursor: &styleCursor)
            while linkCursor < linkRuns.count, linkRuns[linkCursor].columns.upperBound <= column {
                linkCursor += 1
            }
            let link: URL? =
                linkCursor < linkRuns.count && linkRuns[linkCursor].columns.lowerBound <= column
                ? linkRuns[linkCursor].url
                : nil
            return RunStyle(
                foreground: styled?.foreground,
                background: styled?.background,
                decoration: styled?.decoration ?? CellDecoration(),
                link: link)
        }

        // Where the style at `column`, just asked for, may next change.
        func edge(after column: Int) -> Int {
            var next = range.upperBound
            if styleCursor < styledRuns.count {
                let columns = styledRuns[styleCursor].columns
                next = min(next, columns.lowerBound > column ? columns.lowerBound : columns.upperBound)
            }
            if linkCursor < linkRuns.count {
                let columns = linkRuns[linkCursor].columns
                next = min(next, columns.lowerBound > column ? columns.lowerBound : columns.upperBound)
            }
            return next
        }

        var out = ""
        var column = range.lowerBound
        while column < range.upperBound {
            let start = column
            let currentStyle = style(at: column)
            column = edge(after: column)
            // Two runs side by side in one style are one stretch.
            while column < range.upperBound, style(at: column) == currentStyle { column = edge(after: column) }
            let text = escaped(line, in: start..<column)
            let decoration = currentStyle.decoration
            let css = RichTextHTML.css(
                foreground: currentStyle.foreground.flatMap(\.rgbComponents).map(RichTextHTML.hex),
                background: currentStyle.background.flatMap(\.rgbComponents).map(RichTextHTML.hex),
                isBold: decoration.isBold, isDim: decoration.isDim, isItalic: decoration.isItalic,
                isUnderlined: decoration.underline != nil, isStruckThrough: decoration.strikethrough != nil)
            if let url = currentStyle.link {
                let href = RichTextHTML.attributeEscaped(url.absoluteString)
                let styleAttr = css.isEmpty ? "" : " style=\"\(css)\""
                out += "<a href=\"\(href)\"\(styleAttr)>\(text)</a>"
            } else if !css.isEmpty {
                out += "<span style=\"\(css)\">\(text)</span>"
            } else {
                out += text
            }
        }
        return out
    }

    /// `line`'s characters in `range` safe inside HTML text, each as
    /// `RichTextHTML.escaped(_:)` has it: what needs an escape is one byte, so
    /// a `<` with a combining mark on it, another character, needs none.
    private static func escaped(_ line: TextCharacters, in range: Range<Int>) -> String {
        func needsEscape(_ byte: UInt8) -> Bool { byte == 0x3C || byte == 0x3E || byte == 0x26 }
        let text = line.string(in: range)
        guard text.utf8.contains(where: needsEscape) else { return text }
        var out = ""
        var start = range.lowerBound
        for column in range {
            guard let byte = line.asciiByte(at: column), needsEscape(byte) else { continue }
            out += line.string(in: start..<column)
            out += RichTextHTML.escaped(TextCharacters.character(ascii: byte))
            start = column + 1
        }
        return out + line.string(in: start..<range.upperBound)
    }
}
