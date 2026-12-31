//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelPathBar.swift
//
//  The path bar above a file panel's folder: a button to the folder above,
//  and the folder's path as a segmented control, a segment per folder on the
//  way, as a macOS path control has one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIChrome
import TUIFoundation
import TUIPickers

/// The path of the folder a panel shows, after a button to the folder above,
/// and before the view switcher and the Preview button.
///
/// The path is a path control, as macOS draws one (`NSPathControl`): a
/// segment per folder from the root — or from the home folder, written `~`,
/// as a shell prompt writes it — to the folder shown, each its own target
/// under the pointer, and a click on one goes there. It is a segmented
/// ``Picker`` whose selection is the folder shown, so the keys are a segmented
/// control's (one Tab stop; ← and → move among the segments, Space or Return
/// goes to the one under the cursor) and the folder shown is the segment
/// drawn as chosen.
///
/// Too narrow for every segment, the path keeps its first and as many of its
/// last as fit, with a `…` segment between them for the folders left out,
/// which goes to the deepest of them; narrower still, the `…` and the folder
/// shown; and then the folder's name is shortened in the middle
/// (``FilePanelPathSegment/fitting(_:width:controlSize:)``).
struct FilePanelPathBar: View {
    let browser: FileBrowser

    /// The folder the path abbreviates as `~`.
    let home: URL

    /// How the panel shows the folder, which the view switcher at the bar's
    /// end chooses.
    let viewMode: Binding<FilePanelViewMode>

    /// Whether the preview shows, which the Show Preview / Hide Preview button
    /// after the view switcher opens and closes (``FilePanelPreviewToggle``).
    let showsPreview: Binding<Bool>

    /// The size the path control is drawn at, which decides what its
    /// segments' chrome costs.
    @Environment(\.controlSize) private var controlSize

    /// How words are spelled here: the segments are measured to choose which
    /// fit, so they are spelled first, as their `Text`s will spell them.
    @Environment(\.textSpelling) private var textSpelling
    @Environment(\.stringLanguage) private var stringLanguage

    /// The enclosing-folder button's glyph: ↰ (U+21B0), an arrow up and to
    /// the leading side, as a macOS panel's toolbar would show "enclosing
    /// folder". Neutral East Asian width, so one cell everywhere; a new
    /// chrome glyph, so a width-corpus row (`chrome_enclosing_folder`).
    static let enclosingFolderSymbol = "\u{21B0}"

    /// The fewest cells the path keeps beside the view switcher and the
    /// Preview button before they go to a row of their own: room for a `…`
    /// segment and a short folder name.
    static let minimumPathWidth = 16

    /// One row where the path keeps ``minimumPathWidth`` cells beside the
    /// switcher and the button; else the path on a row of its own, above the
    /// two at the row's end; else each on a row of its own. A narrow
    /// terminal (40 columns) had the switcher clipped and the button's label
    /// wrapped onto two rows, squeezed by the path.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) {
                pathRow(minimumWidth: Self.minimumPathWidth)
                FilePanelViewModePicker(mode: viewMode)
                FilePanelPreviewToggle(isOn: showsPreview)
            }
            VStack(spacing: 0) {
                pathRow(minimumWidth: 0)
                HStack(spacing: 1) {
                    FilePanelViewModePicker(mode: viewMode)
                    FilePanelPreviewToggle(isOn: showsPreview)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: 0) {
                pathRow(minimumWidth: 0)
                FilePanelViewModePicker(mode: viewMode)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                FilePanelPreviewToggle(isOn: showsPreview)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// The button to the folder above and the path, which takes the rest of
    /// the row and asks for `minimumWidth` cells of it.
    private func pathRow(minimumWidth: Int) -> some View {
        HStack(spacing: 1) {
            enclosingFolderButton
            // A reader for the width the path has, one row tall: the
            // segments that fit are chosen for it.
            GeometryReader { proxy in
                pathControl(width: proxy.size.width)
            }
            .frame(height: 1)
            .frame(minWidth: minimumWidth, idealWidth: minimumWidth)
        }
    }

    /// The path control, `width` cells wide at most.
    private func pathControl(width: Int) -> some View {
        let browser = browser
        let segments = FilePanelPathSegment.fitting(
            FilePanelPathSegment.all(of: browser.directory, home: home, spelling: textSpelling), width: width,
            controlSize: controlSize, spelling: textSpelling)
        // No label: an empty one reserves nothing, and the segments say
        // what the control is.
        return Picker(
            "",
            selection: Binding(
                get: { browser.directory.path },
                set: { browser.open(URL(fileURLWithPath: $0, isDirectory: true)) })
        ) {
            ForEach(segments, id: \.path) { segment in
                Text(verbatim: segment.label).tag(segment.path)
            }
        }
        .pickerStyle(.segmented)
    }

    /// The button to the folder above: in the link style, so the glyph in the
    /// accent and in its own cell, with no cells kept for a focus marker it
    /// never shows; lifted under the pointer, and dimmed at the root, which
    /// has no folder above it. Not a Tab stop, as a macOS panel's toolbar buttons
    /// are not in its key view loop: its keys are Backspace in the
    /// folder's rows, and macOS's ⌘↑ through the app's `commandKey`
    /// anywhere in the panel (``FilePanelCommand``).
    private var enclosingFolderButton: some View {
        let browser = browser
        return Button {
            browser.goUp()
        } label: {
            Text(verbatim: Self.enclosingFolderSymbol)
        }
        .buttonStyle(.link)
        .focusable(false)
        .disabled(browser.isAtRoot)
        .help(LocalizationKey.FilePanel.enclosingFolder.word(in: stringLanguage))
    }

    /// `folder`'s path as a shell prompt writes it: the home folder as `~`.
    nonisolated static func displayPath(of folder: URL, home: URL) -> String {
        let path = folder.panelStandardized.path
        let homePath = home.panelStandardized.path
        guard homePath.count > 1 else { return path }
        if FolderPath.equals(path, homePath) { return "~" }
        if let suffix = FolderPath.relativeSuffix(of: path, inside: homePath) { return "~/" + suffix }
        return path
    }
}

/// One segment of a file panel's path control: a folder on the way to the one
/// shown, or the `…` that stands for several.
struct FilePanelPathSegment: Equatable {
    /// What the segment shows: the folder's name, `~` for the home folder, `/`
    /// for the root, or `…`.
    let label: String

    /// The `…` segment's label, as a truncated text marks what it leaves out.
    static let ellipsis = "\u{2026}"

    /// The folder a click on the segment goes to: its own, or for a `…` the
    /// deepest of the folders it stands for. A path, not a URL, so that the
    /// segment of the folder shown is the picker's selection however a URL
    /// spells the folder (with a trailing slash or none).
    let path: String

    /// The segments of `folder`'s path, from the root, or from `home`, which
    /// is written `~`, when the folder is in it.
    static func all(of folder: URL, home: URL, spelling: TextSpelling = .asWritten) -> [Self] {
        let path = folder.panelStandardized.path
        let homePath = home.panelStandardized.path
        var segments: [Self]
        var rest: Substring
        if homePath.count > 1, FolderPath.equals(path, homePath) || FolderPath.isInside(path, folder: homePath) {
            segments = [Self(label: "~", path: homePath)]
            rest = FolderPath.relativeSuffix(of: path, inside: homePath) ?? ""
        } else {
            #if os(Windows)
                // A drive's root first, `C:`, as Windows writes a drive.
                let root = FolderPath.driveRoot(of: path) ?? "/"
                segments = [Self(label: root == "/" ? root : String(root.dropLast()), path: root)]
                rest = path.dropFirst(root == "/" ? 0 : root.count)
            #else
                segments = [Self(label: "/", path: "/")]
                rest = Substring(path)
            #endif
        }
        var walked = segments[0].path == "/" ? "" : segments[0].path
        for name in rest.split(separator: "/") {
            walked = (walked.isEmpty ? "/" : FolderPath.withSlash(walked)) + name
            segments.append(Self(label: TextTransliteration.spelled(String(name), as: spelling), path: walked))
        }
        return segments
    }

    /// The cells a segmented control of `segments` takes at `controlSize`:
    /// its end caps, each label with its padding either side, and a rule
    /// between each two — the segmented picker's own sums
    /// (`_PickerSegmentsCore`).
    static func width(of segments: [Self], controlSize: ControlSize) -> Int {
        let padding = controlSize.padding(regular: 1)
        let caps = controlSize.drawsEndCaps ? 2 : 0
        let labels = segments.reduce(0) { $0 + $1.label.strippedLength + 2 * padding }
        return caps + labels + max(0, segments.count - 1)
    }

    /// As much of `segments` as fits in `width` cells: all of them; else the
    /// first, a `…` for the folders left out and as many of the last as fit;
    /// else the `…` and the last, with the last's name shortened in the
    /// middle if it must be. A `…` goes to the deepest folder it stands for.
    /// A path of two segments keeps both, the last shortened, since a `…`
    /// would stand for the first alone.
    static func fitting(
        _ segments: [Self], width: Int, controlSize: ControlSize, spelling: TextSpelling = .asWritten
    ) -> [Self] {
        guard let last = segments.last else { return [] }
        let ellipsis = TextTransliteration.spelled(Self.ellipsis, as: spelling)
        if Self.width(of: segments, controlSize: controlSize) <= width { return segments }
        let count = segments.count
        // Keep the first and the last `kept`; `…` stands for the ones between.
        if count > 2 {
            for kept in stride(from: count - 2, through: 1, by: -1) {
                let hidden = segments[count - kept - 1]
                let candidate =
                    [segments[0], Self(label: ellipsis, path: hidden.path)]
                    + segments.suffix(kept)
                if Self.width(of: candidate, controlSize: controlSize) <= width { return candidate }
            }
        }
        // The `…`, or the first itself where it is the only one left out.
        var tail = [last]
        if count == 2 {
            tail.insert(segments[0], at: 0)
        } else if count > 2 {
            tail.insert(Self(label: ellipsis, path: segments[count - 2].path), at: 0)
        }
        let chrome = Self.width(of: tail, controlSize: controlSize) - last.label.strippedLength
        let shortened = last.label.truncatedToWidth(max(1, width - chrome), mode: .middle)
        tail[tail.count - 1] = Self(label: shortened, path: last.path)
        return tail
    }
}

// FILEPANEL-MEMO, 2026-11-29.
/// Memoized as an app's own view is (``_PlainMemoizedFrameworkView``): it is written as an app would write it, from
/// public views, and draws from what the memo watches: its fields (the browser, by identity, and the home folder;
/// its bindings passed over where nothing above it wrote), the control size and spelling it reads by stamp, and what
/// it reads of the browser (the folder, whether it is the root), observed at its identity. Its controls keep their
/// own hover and focus, as they do in an app's view. Drawn afresh on every frame, its `ViewThatFits` measured three
/// candidate rows, and a still panel spent most of a frame there. It sits beside the focused folder view, whose
/// ancestors draw on every frame the focus breathes; served, a still panel's frame draws that path and little else.
extension FilePanelPathBar: _PlainMemoizedFrameworkView {}
