//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelListView.swift
//
//  A file panel's list view: the folder's items in a table, as an outline
//  whose folders open in place.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUITables

/// The folder's items in a ``Table`` — Name, Size, Date Modified and Kind, as
/// many as its width has room for (``FilePanelColumns/shown(inWidth:)``) —
/// drawn as an outline whose folders open in place.
///
/// The selection bindings are the panel's, which refuse a dimmed item; the
/// keys and the primary action the panel puts round it.
struct FilePanelListView: View {
    let browser: FileBrowser

    /// Whether the table takes ``selection`` rather than ``singleSelection``.
    let allowsMultipleSelection: Bool

    /// The items selected, where several may be chosen.
    let selection: Binding<Set<URL>>

    /// The item selected, where one may be chosen.
    let singleSelection: Binding<URL?>

    @Environment(\.stringLanguage) private var stringLanguage

    var body: some View {
        // A reader is greedy: the table has the rest of the sheet's height,
        // however few the rows, and the panel is the same size from one
        // folder to the next.
        GeometryReader { proxy in
            table(width: proxy.size.width)
        }
    }

    // Decisions B-FP2-5.
    /// The table, with one selection binding or the other, `width` cells wide:
    /// an outline, whose folders open in place, however many rows the folder
    /// has — a table's outline costs what the rows it draws cost.
    @ViewBuilder private func table(width: Int) -> some View {
        Group {
            if allowsMultipleSelection {
                Table(browser.rows, children: \.children, selection: selection, sortOrder: sortOrder) {
                    FilePanelColumns.fitting(width, browser: browser)
                }
                .onTableOutlineExpansionChange { handleExpansionChange(url: $0, open: $1) }
            } else {
                Table(browser.rows, children: \.children, selection: singleSelection, sortOrder: sortOrder) {
                    FilePanelColumns.fitting(width, browser: browser)
                }
                .onTableOutlineExpansionChange { handleExpansionChange(url: $0, open: $1) }
            }
        }
        // Inset, not bordered: the panel's box is the table's border.
        .tableStyle(.inset)
        // Regular across, whatever the terminal's width: the table fits its
        // columns to its width itself (`FilePanelColumns.fitting`), and its
        // headers are how the order is chosen. A compact table would draw the
        // names alone and no headers, in a panel with room for Size and Date
        // Modified beside them (a 64-column terminal, say).
        .environment(\.horizontalSizeClass, .regular)
        .tableEmptyPlaceholder(emptyText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Updates open branch state when an outline folder toggles, pruning any
    /// hidden descendant selections when a folder collapses.
    private func handleExpansionChange(url: URL, open: Bool) {
        if open {
            browser.openBranches.insert(url)
            Task { await browser.loadFolder(url) }
            return
        }
        browser.openBranches.remove(url)
        let rawPrefix = FolderPath.withSlash(url.path)
        let stdPrefix = FolderPath.withSlash(url.panelStandardized.path)
        func isDescendant(_ candidate: URL) -> Bool {
            let raw = candidate.path
            if FolderPath.withSlash(raw) != rawPrefix, raw.hasPrefix(rawPrefix) { return true }
            let std = candidate.panelStandardized.path
            return FolderPath.withSlash(std) != stdPrefix && std.hasPrefix(stdPrefix)
        }
        if allowsMultipleSelection {
            let remaining = selection.wrappedValue.filter { !isDescendant($0) }
            if remaining.count != selection.wrappedValue.count {
                selection.wrappedValue = remaining
            }
        } else if let current = singleSelection.wrappedValue, isDescendant(current) {
            singleSelection.wrappedValue = nil
        }
    }

    /// The table's order, which the browser keeps.
    private var sortOrder: Binding<[KeyPathComparator<FileEntry>]> {
        let browser = browser
        return Binding(get: { browser.sortOrder }, set: { browser.sortOrder = $0 })
    }

    /// What the table says when it has no rows (``FileBrowser/emptyText(in:)``).
    private var emptyText: String { browser.emptyText(in: stringLanguage) }
}

extension FileBrowser {
    /// What a view of the folder says when it has no rows: why.
    func emptyText(in language: String? = nil) -> String {
        switch state {
        case .loading:
            showsLoadingPlaceholder
                ? filePanelWord(LocalizationKey.FilePanel.loading, in: language)
                : ""
        case .loaded:
            filePanelWord(LocalizationKey.FilePanel.emptyFolder, in: language)
        case .failed(let failure):
            Self.unreadableText(failure, in: language)
        }
    }

    var emptyText: String { emptyText(in: nil) }

    /// What a view of a folder that could not be read says: which, and why.
    static func unreadableText(_ failure: DirectoryListingFailure, in language: String? = nil) -> String {
        LocalizedStringKey.substituting(
            [failure.folderName],
            into: filePanelWord(LocalizationKey.FilePanel.unreadableFolder, in: language))
            + " " + failure.reason
    }
}
