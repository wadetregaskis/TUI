//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanel+Helpers.swift
//
//  A file panel's pure helpers — the room between its parts, the folder on
//  the way down, what its request decides, the keys its status bar names —
//  apart from the panel's state, which `FilePanel.swift` keeps.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// Reads one of TUI's own file-panel or control words in `language` when a
/// subtree's `\.locale` names one, and in the app's language otherwise.
nonisolated func filePanelWord(_ key: some FrameworkLocalizationKey, in language: String?) -> String {
    LocalizationService.shared.frameworkReading(key.rawValue, in: language).text
}

extension FilePanel {
    /// The folder in `folder` on the way to `deeper`, spelled as the folder's
    /// rows spell their URLs (`DirectoryListing`); `nil` where `deeper` is not
    /// inside `folder`.
    static func folder(in folder: URL, toward deeper: URL) -> URL? {
        let base = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        guard deeper.path.hasPrefix(base),
            let component = deeper.path.dropFirst(base.count).split(separator: "/").first
        else { return nil }
        return folder.appendingPathComponent(String(component))
    }

    /// The blank rows between the panel's parts — the message, the name
    /// field, the path and the folder: none at the small control sizes, as
    /// dense as a terminal panel can be; one at `.regular` and `.large`, to
    /// set the parts apart as a macOS panel's margins do; two at
    /// `.extraLarge`. None, whatever the size, where the vertical size class
    /// is compact: a short terminal keeps its rows for the folder.
    static func spacing(controlSize: ControlSize, verticalSizeClass: UserInterfaceSizeClass?) -> Int {
        if verticalSizeClass == .compact { return 0 }
        switch controlSize {
        case .mini, .small: return 0
        case .regular, .large: return 1
        case .extraLarge: return 2
        }
    }

    /// Whether the panel makes folders: a save panel, as a macOS save panel does
    /// by default (`canCreateDirectories`), and one saving several files or moving
    /// them, which picks a folder for it (``FilePanelRequest/opensWithNewFolder``). An open panel doesn't,
    /// as a macOS one doesn't by default, even if it chooses folders.
    var createsFolders: Bool {
        request.saveContentTypes != nil || request.opensWithNewFolder
    }

    /// The one folder of `selected`, when it is one folder that cannot be
    /// chosen: the confirmation button opens it.
    func openableSelection(_ selected: [FileEntry]) -> URL? {
        guard selected.count == 1, let entry = selected.first, entry.isFolder, !entry.isChoosable else { return nil }
        return entry.openedURL
    }

    /// The URL the caller is handed for `entry`.
    func chosenURL(_ entry: FileEntry) -> URL {
        entry.chosenURL(resolvingLinks: request.resolvesSymbolicLinks)
    }

    /// The keys the panel adds to the status bar, beside the sheet's own
    /// Escape item, which presses the Cancel button
    /// (`StatusBarState.keepPresentationItem`): to the enclosing folder in
    /// the view `viewMode` shows, home, the go-to field, and New Folder where
    /// the panel `createsFolders`; the preview's ⇧⌘P where it arrives, and its
    /// typed `=` where it does not; and the views' chords, ⌘ resolved through
    /// `commandKey`, where the terminal `reporting` sends them as themselves
    /// (``FilePanelCommand/shownShortcut(commandKey:reporting:)``).
    @StatusBarItemBuilder
    static func statusItems(
        viewMode: FilePanelViewMode, createsFolders: Bool, commandKey: CommandKeyBinding,
        reporting: KeyboardReporting, language: String? = nil
    ) -> [any StatusBarItemProtocol] {
        StatusBarItem(
            shortcut: viewMode == .list ? Shortcut.backspace : Shortcut.arrowLeft,
            label: filePanelWord(LocalizationKey.FilePanel.statusEnclosingFolder, in: language))
        StatusBarItem(
            shortcut: "~",
            label: filePanelWord(LocalizationKey.FilePanel.statusHome, in: language))
        StatusBarItem(
            shortcut: "/",
            label: filePanelWord(LocalizationKey.FilePanel.statusGoTo, in: language))
        if createsFolders {
            StatusBarItem(
                shortcut: "+",
                label: filePanelWord(LocalizationKey.FilePanel.statusNewFolder, in: language))
        }
        // ⌃⇧P where it arrives, and the typed = everywhere else.
        StatusBarItem(
            shortcut: FilePanelCommand.togglePreview.shownShortcut(commandKey: commandKey, reporting: reporting) ?? "=",
            label: filePanelWord(LocalizationKey.FilePanel.statusPreview, in: language))
        if let list = FilePanelCommand.listView.shownShortcut(commandKey: commandKey, reporting: reporting),
            let columns = FilePanelCommand.columnsView.shownShortcut(commandKey: commandKey, reporting: reporting)
        {
            // Either key, as the bar writes `c|C`.
            StatusBarItem(
                shortcut: list + "|" + columns,
                label: filePanelWord(LocalizationKey.FilePanel.statusView, in: language))
        }
    }
}
