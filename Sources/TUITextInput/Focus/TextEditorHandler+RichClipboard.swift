//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+RichClipboard.swift
//
//  Styled `TextEditor` copy/cut HTML export over OSC 5522 (`text/html`):
//  serialises `AttributedString` runs, links and syntax-highlighter runs over
//  the copied span or rectangular block using the same inline CSS conventions as
//  `ScreenSelection+RichText`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIStyling

extension TextEditorHandler {
    /// Rich clipboard representations (`text/html`) for the linear selection
    /// `span`, or `[]` when the editor is unstyled, secure, or the span is empty.
    func selectedRepresentations(_ span: SelectionSpan) -> [ClipboardRepresentation] {
        guard !isSecure, drawsLineStyles else { return [] }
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
    /// no characters.
    func blockRepresentations(_ block: TextEditorBlock) -> [ClipboardRepresentation] {
        guard !isSecure, drawsLineStyles else { return [] }
        let lines = readLines()
        return richRepresentations(for: blockSpans(block), in: lines)
    }

    /// Encodes `segments` into `[ClipboardRepresentation(type: "text/html", ...)]`
    /// when non-empty.
    private func richRepresentations(
        for segments: [(line: Int, characters: Range<Int>)],
        in lines: [TextCharacters]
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
            htmlRow(
                line: lines[segment.line],
                characters: segment.characters,
                styledRuns: styledRuns(ofLine: segment.line),
                linkRuns: linkRuns(ofLine: segment.line))
        }
        let html = "<pre style=\"font-family: ui-monospace, Menlo, monospace\">" + rows.joined(separator: "\n") + "</pre>"
        return [ClipboardRepresentation(type: "text/html", text: html)]
    }

    /// Formats one line slice into HTML `<span>` / `<a>` runs matching
    /// `ScreenSelection+RichText`'s CSS conventions.
    private func htmlRow(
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

        var out = ""
        var column = range.lowerBound
        while column < range.upperBound {
            let currentStyle = style(at: column)
            var text = Self.htmlEscaped(line[column])
            column += 1
            while column < range.upperBound, style(at: column) == currentStyle {
                text += Self.htmlEscaped(line[column])
                column += 1
            }
            let css = Self.css(
                foreground: currentStyle.foreground,
                background: currentStyle.background,
                decoration: currentStyle.decoration)
            if let url = currentStyle.link {
                let href = Self.htmlAttributeEscaped(url.absoluteString)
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

    /// Formats inline CSS declarations for an editor run, matching
    /// `ScreenSelection+RichText`.
    private static func css(foreground: Color?, background: Color?, decoration: CellDecoration) -> String {
        var declarations: [String] = []
        if let hex = foreground.flatMap(hex) { declarations.append("color: \(hex)") }
        if let hex = background.flatMap(hex) { declarations.append("background-color: \(hex)") }
        if decoration.isBold { declarations.append("font-weight: bold") }
        if decoration.isDim { declarations.append("opacity: 0.6") }
        if decoration.isItalic { declarations.append("font-style: italic") }
        let lines = [
            decoration.underline != nil ? "underline" : nil,
            decoration.strikethrough != nil ? "line-through" : nil,
        ].compactMap { $0 }
        if !lines.isEmpty { declarations.append("text-decoration: " + lines.joined(separator: " ")) }
        return declarations.joined(separator: "; ")
    }

    private static func hex(_ colour: Color) -> String? {
        colour.rgbComponents.map { rgb in
            "#" + [rgb.red, rgb.green, rgb.blue].map { $0.digits(width: 2, radix: 16, uppercase: false) }.joined()
        }
    }

    private static func htmlEscaped(_ character: Character) -> String {
        switch character {
        case "<": "&lt;"
        case ">": "&gt;"
        case "&": "&amp;"
        default: String(character)
        }
    }

    private static func htmlAttributeEscaped(_ string: String) -> String {
        var out = ""
        out.reserveCapacity(string.count)
        for character in string {
            switch character {
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }
}
