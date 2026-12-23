//  🖥️ TUI — A Terminal UI framework for Swift
//  FileBrowser.swift
//
//  A small real-filesystem model shared by the List and Table file-browser
//  demos: read a directory into rows (folders first), with a ".." parent entry.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// One row in a file-browser demo — a real filesystem entry, or the synthetic
/// ".." parent that navigates up a level.
struct BrowserEntry: Identifiable, Sendable {
    enum Kind: Sendable, Equatable {
        case parent
        case directory
        case file
    }

    /// The absolute path — unique and stable, so it doubles as the selection id.
    let id: String
    let name: String
    let kind: Kind
    let url: URL
    let size: String
    let modified: String

    var isDirectory: Bool { kind == .directory || kind == .parent }
    var isParent: Bool { kind == .parent }

    /// The leading glyph: an "up and back" arrow for ".." (↰ — navigating to
    /// the parent is not a *back* operation, so no back-arrow emoji), a folder
    /// or a file. Emoji / plain Unicode (not SF Symbols) so it renders on
    /// Linux too, matching the other demos. The arrow is padded to two cells
    /// to align with the double-width emoji on the other rows.
    var icon: String {
        switch kind {
        case .parent: "↰ "
        case .directory: "📁"
        case .file: "📄"
        }
    }

    /// The type a long listing writes, `d` a folder (or the parent) and `f`
    /// a file, as a file panel's icons are where text is spelled in ASCII:
    /// the icon where its emoji has no room (``BrowserEntryIcon``).
    var typeLetter: String { isDirectory ? "d" : "f" }

    /// A short type label for the Table's Type column.
    var typeLabel: String {
        switch kind {
        case .parent: return L("component.fileBrowser.parent")
        case .directory: return L("component.fileBrowser.directory")
        case .file:
            let ext = (name as NSString).pathExtension
            return ext.isEmpty ? L("component.fileBrowser.file") : ext
        }
    }
}

/// A row's icon in a column two cells wide: its emoji, or where that has no
/// room its type letter (``BrowserEntry/typeLetter``).
///
/// Under `TUI_PLAIN_TEXT=transliterate` an emoji is spelled by its name, and
/// `:file_folder:` cut to two cells read `:.`. A file panel draws `d`, `l` and
/// `f` there instead (`FilePanelIcon.letters`); an app asks whether the icon
/// fits, which is the same question in public API: the emoji always fits its
/// two cells, and only its spelled name does not.
struct BrowserEntryIcon: View {
    let entry: BrowserEntry

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(verbatim: entry.icon)
            Text(verbatim: entry.typeLetter)
        }
    }
}

/// Reads directories into ``BrowserEntry`` rows. Every filesystem call is
/// best-effort (`try?`) so a permission-denied or vanished directory simply
/// yields an empty listing rather than crashing the demo.
enum FileBrowser {
    /// Where a browser demo starts — the user's home directory.
    static func seedDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    /// The contents of `url`: a ".." parent row first (unless already at the
    /// filesystem root), then folders, then files — each group sorted
    /// case-insensitively by name.
    static func entries(at url: URL) -> [BrowserEntry] {
        var rows: [BrowserEntry] = []

        let parent = url.deletingLastPathComponent()
        // The parent of "/" is "/..", which is "/" again once standardized.
        if parent.standardizedFileURL.path != url.standardizedFileURL.path {
            rows.append(
                BrowserEntry(
                    id: url.path + "/..", name: "..", kind: .parent,
                    url: parent, size: "", modified: ""))
        }

        // By path, not by URL: only that reads a folder through a link to it.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey,
        ]
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        let mapped: [BrowserEntry] = names.compactMap { name in
            let child = url.appendingPathComponent(name)
            let values = try? child.resourceValues(forKeys: keys)
            guard !name.hasPrefix("."), values?.isHidden != true else { return nil }
            // What is asked of a link is answered about the link itself, so
            // where one leads is asked apart.
            let isLink = values?.isSymbolicLink ?? false
            let isDir = isLink ? leadsToDirectory(child) : values?.isDirectory ?? false
            return BrowserEntry(
                id: child.path,
                name: name,
                kind: isDir ? .directory : .file,
                url: child,
                size: isDir ? "" : formatSize(values?.fileSize),
                modified: values?.contentModificationDate.map(dateFormatter.string(from:)) ?? "")
        }

        rows.append(
            contentsOf: mapped.sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                return lhs.name.lowercased() < rhs.name.lowercased()
            })
        return rows
    }

    /// Whether the link at `url` leads to a folder.
    private static func leadsToDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return unsafe FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private static func formatSize(_ bytes: Int?) -> String {
        guard let bytes else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
