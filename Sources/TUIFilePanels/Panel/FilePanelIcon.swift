//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelIcon.swift
//
//  The icon before an item's name in a file panel: an emoji, or an SF
//  Symbol, of the item's kind — whichever the terminal draws — or none.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The glyphs a file panel draws its icons in, in the terminal it is in.
enum FilePanelIcon: Equatable {
    /// The kinds' emoji (``FileKind/emoji``): where the terminal draws emoji
    /// chrome legibly, as a search field draws its magnifier.
    case emoji
    /// The kinds' SF Symbols (``FileKind/symbolName``): where the terminal's
    /// font has them and emoji are not drawn.
    case symbols
    /// None: a folder's name ends in a slash instead, as `ls -F` marks one,
    /// and the terminal file managers that draw no icons do.
    case none
    /// A letter in a column of its own, as a long listing writes an item's
    /// type: `d` a folder, `l` an alias, `f` anything else
    /// (``FileKind/asciiLetter``). Where text is spelled in ASCII
    /// (`TUI_PLAIN_TEXT`): an emoji's name, `:file_folder:`, was as wide as
    /// its name made it, so the names no longer lined up, and an SF Symbol's
    /// glyph was blank.
    case letters

    /// The icons drawn where text is (or is not) spelled in ASCII, emoji
    /// chrome is (or is not) drawn legibly, and SF Symbols are (or are not)
    /// drawn (``EnvironmentValues/drawsSFSymbols``).
    static func resolve(spellsASCII: Bool, supportsEmojiChrome: Bool, symbolsRender: Bool) -> Self {
        if spellsASCII { return .letters }
        if supportsEmojiChrome { return .emoji }
        return symbolsRender ? .symbols : .none
    }

    /// Whether the SF Symbols draw where ``EnvironmentValues/drawsSFSymbols``
    /// is `drawingSymbols`: symbols drawn there, and every kind's symbol
    /// known (on Apple platforms; never elsewhere).
    static func symbolsRender(drawingSymbols: Bool) -> Bool {
        drawingSymbols && symbolsKnown
    }

    /// Whether the name table knows every kind's symbol. Asked once: the
    /// table is compiled in.
    private static let symbolsKnown = FileKind.allCases.allSatisfy { SFSymbol.glyph(named: $0.symbolName) != nil }
}

extension EnvironmentValues {
    private struct FilePanelIconsKey: EnvironmentKey {
        static let defaultValue: FilePanelIcon? = nil
    }

    /// The icons a file panel draws, where something pins them: `nil`, as
    /// everywhere but in tests, for the terminal's own
    /// (``FilePanelIcon/resolve(spellsASCII:supportsEmojiChrome:symbolsRender:)``).
    /// A test pins the icons rather than draw what its host's font and
    /// terminal happen to give.
    var filePanelIcons: FilePanelIcon? {
        get { self[FilePanelIconsKey.self] }
        set { self[FilePanelIconsKey.self] = newValue }
    }
}

/// An item's name cell: the app's icon for it (`fileDialogIcon(_:)`), else
/// its kind's where the terminal draws one, then its name — bold for a
/// folder, and ending in a slash where no icon says it is one — in the faint
/// tier where the row is dimmed.
struct FilePanelNameCell: View {
    let entry: FileEntry

    @Environment(\.supportsEmojiChrome) private var supportsEmojiChrome

    @Environment(\.textSpelling) private var textSpelling

    @Environment(\.filePanelIcons) private var pinned

    /// Whether SF Symbols are drawn here (``EnvironmentValues/drawsSFSymbols``).
    @Environment(\.drawsSFSymbols) private var drawsSFSymbols

    /// The app's icons, where it supplies them.
    @Environment(\.fileDialogIcon) private var appIcons
    @Environment(\.self) private var environment

    var body: some View {
        if let icon = appIcons?.view(for: entry, in: environment) {
            // In the cells an emoji icon takes, so the names line up whatever
            // the app draws.
            HStack(spacing: 1) {
                icon.frame(width: 2, height: 1)
                FilePanelColumns.cell(entry.name, entry, bold: entry.isFolder)
            }
        } else {
            kindIcon
        }
    }

    /// The kind's icon in the glyphs the terminal draws, then the name.
    @ViewBuilder private var kindIcon: some View {
        let icons =
            pinned
            ?? FilePanelIcon.resolve(
                spellsASCII: textSpelling.isASCII, supportsEmojiChrome: supportsEmojiChrome,
                symbolsRender: FilePanelIcon.symbolsRender(drawingSymbols: drawsSFSymbols))
        switch icons {
        case .emoji:
            HStack(spacing: 1) {
                Text(verbatim: entry.fileKind.emoji)
                FilePanelColumns.cell(entry.name, entry, bold: entry.isFolder)
            }
        case .symbols:
            HStack(spacing: 1) {
                FilePanelColumns.cell(SFSymbol.glyph(named: entry.fileKind.symbolName) ?? "", entry)
                FilePanelColumns.cell(entry.name, entry, bold: entry.isFolder)
            }
        case .letters:
            HStack(spacing: 1) {
                FilePanelColumns.cell(entry.fileKind.asciiLetter, entry)
                FilePanelColumns.cell(entry.name, entry, bold: entry.isFolder)
            }
        case .none:
            FilePanelColumns.cell(entry.displayName, entry, bold: entry.isFolder)
        }
    }
}
