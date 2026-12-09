//  🖥️ TUI — A Terminal UI framework for Swift
//  TableCopy.swift
//
//  What a table's Copy and Copy As put on the clipboard: its rows' text in
//  the shown columns, under a header line, as plain text, tab-separated text,
//  CSV or Markdown; and the menu items that offer them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - Formats

/// A form Copy As can put a table's rows in.
enum _TableCopyFormat: CaseIterable {
    /// The columns lined up with spaces, as the table draws them.
    case plainText

    /// One line a row and a tab between cells: what a spreadsheet pastes.
    case tabSeparated

    /// Comma-separated values, quoted as RFC 4180 says.
    case csv

    /// A Markdown table, as GitHub draws one.
    case markdown

    /// The menu item's title.
    var title: String {
        let key: LocalizationKey.Label =
            switch self {
            case .plainText: .copyAsPlainText
            case .tabSeparated: .copyAsTabSeparated
            case .csv: .copyAsCSV
            case .markdown: .copyAsMarkdown
            }
        return LocalizationService.shared.string(for: key)
    }
}

// MARK: - The text

/// A table's rows as text, cell by cell, in the columns it shows, and the
/// forms Copy and Copy As write them in.
struct _TableCopyText: Equatable {
    /// One column: its title and the alignment its cells are drawn with.
    struct Column: Equatable {
        let title: String
        let alignment: HorizontalAlignment
    }

    let columns: [Column]

    /// Each row's cells, one per column. A cell may hold line breaks.
    let rows: [[String]]

    /// The rows in `format`, under a line of the columns' titles.
    func text(as format: _TableCopyFormat) -> String {
        let lines = [columns.map(\.title)] + rows
        switch format {
        case .plainText:
            return plainText(lines)
        case .tabSeparated:
            return lines.map { $0.map(Self.singleLine).joined(separator: "\t") }.joined(separator: "\n")
        case .csv:
            // RFC 4180 ends each record with CR LF.
            return lines.map { $0.map(Self.csvField).joined(separator: ",") }.joined(separator: "\r\n")
        case .markdown:
            let header = Self.markdownLine(columns.map(\.title))
            let rule = "| " + columns.map { Self.markdownRule($0.alignment) }.joined(separator: " | ") + " |"
            return ([header, rule] + rows.map(Self.markdownLine)).joined(separator: "\n")
        }
    }

    // MARK: Plain text

    /// The columns lined up: each as wide as its widest cell, two spaces
    /// apart, and each cell placed as its column aligns it. A cell's line
    /// breaks and tabs are spaces here, since a line of the text is a row
    /// and a tab has no width of its own.
    private func plainText(_ lines: [[String]]) -> String {
        let flat = lines.map { $0.map(Self.singleLine) }
        let widths = columns.indices.map { column in
            flat.map { $0.indices.contains(column) ? $0[column].strippedLength : 0 }.max() ?? 0
        }
        return flat.map { cells in
            var line = ""
            for (column, cell) in cells.enumerated() where column < widths.count {
                if column > 0 { line += "  " }
                let gap = widths[column] - cell.strippedLength
                let before =
                    switch columns[column].alignment {
                    case .trailing: gap
                    case .center: gap / 2
                    default: 0
                    }
                line += String(repeating: " ", count: before) + cell + String(repeating: " ", count: gap - before)
            }
            while line.last == " " { line.removeLast() }
            return line
        }.joined(separator: "\n")
    }

    // MARK: Tab-separated

    /// `cell` on one line with no tab: each tab and line break a space. What a
    /// tab-separated field must be, since either would end the cell or the
    /// row, and what plain text lines up.
    static func singleLine(_ cell: String) -> String {
        guard cell.contains(where: { $0 == "\t" || $0.isNewline }) else { return cell }
        return String(cell.map { $0 == "\t" || $0.isNewline ? " " : $0 })
    }

    // MARK: CSV

    /// `cell` as an RFC 4180 field: in double quotes when it holds a comma, a
    /// double quote or a line break, with each double quote doubled.
    static func csvField(_ cell: String) -> String {
        guard cell.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Markdown

    /// A row of a Markdown table.
    private static func markdownLine(_ cells: [String]) -> String {
        "| " + cells.map(markdownCell).joined(separator: " | ") + " |"
    }

    /// `cell` as a Markdown table's cell: `|` would end it, so it is escaped,
    /// and a line break would end the row, so it is a `<br>`.
    static func markdownCell(_ cell: String) -> String {
        var escaped = cell.replacingOccurrences(of: "|", with: "\\|")
        if escaped.contains(where: \.isNewline) {
            escaped = escaped.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .joined(separator: "<br>")
        }
        return escaped
    }

    /// The rule under a Markdown table's header, for a column aligned so.
    private static func markdownRule(_ alignment: HorizontalAlignment) -> String {
        switch alignment {
        case .trailing: "---:"
        case .center: ":---:"
        default: "---"
        }
    }
}

// MARK: - The menu items

/// Copy and Copy As, as a table's menus offer them.
///
/// Copy writes the rows the menu acts on as tab-separated text, and is
/// disabled where it acts on none. Copy As offers every form, for the rows the
/// menu acts on, or every row where it acts on none.
struct _TableCopyMenuItems: View {
    /// Copies the rows the menu acts on, or `nil` where it acts on none.
    let copy: (() -> Void)?

    /// Copies the rows the menu acts on, or every row, in a form.
    let copyAs: (_TableCopyFormat) -> Void

    var body: some View {
        let service = LocalizationService.shared
        Button(service.string(for: LocalizationKey.Button.copy)) { copy?() }
            .disabled(copy == nil)
        // The submenu row a `Menu` in a menu draws as: `Menu` itself is
        // TUIMenus', which this module does not build on.
        _MenuSubmenuRow(
            label: Text(verbatim: service.string(for: LocalizationKey.Label.copyAs)),
            items: ForEach(_TableCopyFormat.allCases, id: \.self) { format in
                Button(format.title) { copyAs(format) }
            })
    }
}
