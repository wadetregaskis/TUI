//  🖥️ TUI — A Terminal UI framework for Swift
//  FileEntry.swift
//
//  One item of a folder as a file panel lists it: what the file system says
//  about it, read once off the main actor, and the words its row shows.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// What a file panel writes sizes and dates in, for one locale: made once a
/// listing, and shared by the folder's entries.
final class FileEntryFormats: Sendable, Equatable {
    private let sizeStyle: ByteCountFormatStyle
    private let dateStyle: Date.FormatStyle

    init(locale: Locale) {
        sizeStyle = ByteCountFormatStyle(style: .file, locale: locale)
        dateStyle = Date.FormatStyle(date: .numeric, time: .shortened, locale: locale)
    }

    func size(_ bytes: Int64) -> String { sizeStyle.format(bytes) }
    func date(_ date: Date) -> String { dateStyle.format(date) }

    /// The same words for the same item: a folder read again makes another,
    /// and its rows are no different for it.
    static func == (lhs: FileEntryFormats, rhs: FileEntryFormats) -> Bool {
        lhs === rhs || (lhs.sizeStyle == rhs.sizeStyle && lhs.dateStyle == rhs.dateStyle)
    }
}

/// One item of a folder, as a file panel's table shows it.
///
/// Everything a row draws or sorts by is read when the folder is listed
/// (`DirectoryListing`), off the main actor, so that drawing a row costs no
/// file-system call. Its size and date are put in words as it's drawn: a
/// screenful of them, where there may be 10,000 in the folder, and nothing
/// could be shown until all were done.
struct FileEntry: Identifiable, Sendable {
    /// The item's location, as the folder's listing named it: a symbolic link
    /// is its own URL, not its target's.
    let url: URL

    /// The item's name: the URL's last path component.
    let name: String

    /// Whether a panel opens the item as a folder rather than taking it as a
    /// file: a directory, or a symbolic link to one — but not a package
    /// (an `.app`, say) unless the panel enumerates packages, as a macOS panel
    /// shows a package as one file.
    let isFolder: Bool

    /// Whether the file system hides the item: a name that begins with a dot,
    /// or (on macOS) the hidden flag.
    let isHidden: Bool

    /// Whether the item is a symbolic link, which a panel chooses as the item
    /// it leads to unless told not to (`fileDialogImportsUnresolvedAliases(_:)`).
    let isSymbolicLink: Bool

    /// Where the item leads, when it is a shortcut file the platform follows
    /// (a Windows `.lnk`) to a file or folder that exists: what a panel
    /// opens, and chooses unless told not to, in its place, as it does a
    /// symbolic link's target. `nil` for anything else, a symbolic link
    /// included, which the file system follows by itself.
    var shortcutTarget: URL?

    /// The item's content type.
    let contentType: UTType

    /// The item's size in bytes, for a file; `nil` for a folder, or a file whose
    /// size could not be read.
    let size: Int64?

    /// When the item's contents last changed, if that could be read.
    let modified: Date?

    /// What the size and the date are written in: the panel's locale. One for
    /// every item of a folder.
    var formats = FileEntryFormats(locale: .current)

    /// The size as its column shows it: "12 KB", or "--" for a folder.
    var sizeText: String { size.map(formats.size) ?? (isPlaceholder ? "" : "--") }

    /// The modification date as its column shows it, in the panel's locale.
    var modifiedText: String { modified.map(formats.date) ?? "" }

    /// What kind of item it is, in words: the system's own description of the
    /// type where it has one ("PDF document", "Folder").
    let kind: String

    /// Whether the panel lets the user choose the item: its type is one the
    /// caller allows and the caller's URL predicate does not refuse it. A
    /// folder that cannot be chosen can still be opened.
    let isChoosable: Bool

    /// The rows beneath a folder's in the list view's outline: its items once
    /// the folder has been read; none while it is read, and one
    /// ``placeholder(in:)`` row ("Loading…") once that has taken longer than
    /// `FileBrowser.loadingPlaceholderDelay`. `nil` for a file, which has
    /// none, so the outline draws no triangle for it (`Table(_:children:…)`).
    var children: [Self]?

    /// Whether this is the row that stands for a folder's items while they
    /// are read (``placeholder(in:)``).
    var isPlaceholder = false

    /// What kind of item it is, for its icon: worked out as the folder is
    /// listed (``FileKind/of(_:isFolder:isSymbolicLink:)``).
    var fileKind = FileKind.document

    /// The folder a placeholder stands for the items of: its URL without the
    /// fragment.
    var placeholderFolder: URL { URL(fileURLWithPath: url.path, isDirectory: true) }

    var id: URL { url }

    /// The row an unread folder's outline shows while the folder is read:
    /// "Loading…", dimmed, which can be neither chosen nor opened. Its URL is
    /// the folder's with a fragment, which no item's has, so it is never an
    /// item's (a name no file can have would not do: `appendingPathComponent`
    /// drops a NUL, and a `/` is a component of its own).
    static func placeholder(in folder: URL) -> Self {
        var components = URLComponents(url: folder, resolvingAgainstBaseURL: false)
        components?.fragment = "loading"
        return Self(
            url: components?.url ?? folder, name: "", isFolder: false, isHidden: false,
            isSymbolicLink: false, contentType: .data, size: nil, modified: nil,
            kind: "", isChoosable: false, isPlaceholder: true)
    }

    /// Whether the row is drawn dimmed: an item that can be neither chosen
    /// nor opened — a file of a type the panel does not take.
    var isDimmed: Bool { !isChoosable && !isFolder }

    /// The URL a panel hands its caller for the item: a link's target, a
    /// shortcut's or a symbolic link's, when links are resolved, and
    /// otherwise the item's own.
    func chosenURL(resolvingLinks: Bool) -> URL {
        guard resolvingLinks else { return url }
        if let shortcutTarget { return shortcutTarget }
        return isSymbolicLink ? url.resolvingSymlinksInPath() : url
    }

    /// The folder a panel opens for the item: a shortcut's target, else the
    /// item's own URL (a symbolic link's leads where it does by itself).
    var openedURL: URL { shortcutTarget ?? url }

    /// Whether the item's own items show beneath it, in the list view's
    /// outline and the column after it: a folder, but not a shortcut to one,
    /// which opens at its target, as Explorer's tree never expands one in
    /// place.
    var expandsInPlace: Bool { isFolder && shortcutTarget == nil }

    /// The size the Size column sorts by: a folder before every file.
    var sortSize: Int64 { size ?? -1 }

    /// The date the Date Modified column sorts by: an unreadable date first.
    var sortDate: Date { modified ?? .distantPast }

    /// The name the Name column shows: a folder's ends in a slash, as `ls -F`
    /// marks one, so a folder reads as one without a glyph that some terminals
    /// draw at another width.
    var displayName: String { isFolder ? name + "/" : name }
}
