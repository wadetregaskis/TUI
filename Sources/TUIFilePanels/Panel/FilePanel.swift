//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanel.swift
//
//  The open and save panel TUI draws for `fileImporter`, `fileMover` and
//  `fileExporter`: a folder's items in a table, the folder's path above it,
//  a name field to save, and the buttons that end it below — SwiftUI's
//  system panels, adapted to a terminal.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIPresentation
import TUITables

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// The panel a file panel modifier presents in a sheet.
///
/// Composed of TUI's own controls, as ``ColorPickerPanel`` stands in for
/// the system's colour panel: a dialog's box titled for what is being chosen,
/// the folder's path as a segmented path control (``FilePanelPathBar``) and
/// a switcher between two views of the folder (``FilePanelViewMode``) — its
/// items in a ``Table`` (Name, Size, Date Modified, Kind; sortable by any,
/// folders always first; the last three giving way in a narrow panel,
/// ``FilePanelColumns``), or a column for each folder on the way to it
/// (``FilePanelColumnView``) — with a preview of the item selected after
/// them, behind a splitter in the list view, while it shows
/// (``FilePanelPreviewVisibility``); and below them the hidden-files switch
/// and the Cancel and confirmation buttons.
///
/// The keys are a terminal file browser's:
/// - ↑ and ↓ move through the folder, and typing a name's first letters
///   finds it (the table's type-select);
/// - Return on a folder opens it; on a file, chooses it — or the whole
///   selection, when the cursor is in it;
/// - Space selects the item under the cursor, adding it to the selection
///   where several may be chosen;
/// - → opens a folder in place, in the outline the table is, and ← closes
///   it, or goes from an item to its folder's row (the outline's keys);
/// - Backspace goes to the enclosing folder (← too, in the column view),
///   and `~` to the home folder;
/// - `/` turns the path bar into a field to type a path in, which Tab
///   completes and Return goes to, as at a shell prompt;
/// - Escape cancels (or closes that field);
/// - and Finder's chords, ⌘ through the app's `commandKey` (⌃ by default):
///   ⌘2 and ⌘3 the views, ⇧⌘P (or a typed `=`) the preview, ⌘↑ and ⌘↓, the Go menu's ⇧⌘G,
///   ⇧⌘H, ⇧⌘D, ⌥⌘L, ⇧⌘O and ⇧⌘A, ⇧⌘N, ⇧⌘. hidden files and ⌘. cancel
///   (``FilePanelCommand``, which says where a terminal cannot send them).
/// Every one of them is also a click: a double-click opens or chooses, the
/// ↰ button before the path goes up, a segment of the path goes to its
/// folder, and the buttons are buttons. The focus starts in the folder's
/// rows, or to save in the name field.
///
/// To save, a name field sits above the folder and takes the focus first;
/// Return in it saves. A file of a type the panel saves as is not dimmed, and
/// Return on it puts its name in the field. Saving over an existing file asks
/// first; a name that is an existing folder cannot be saved under.
struct FilePanel: View {
    let request: FilePanelRequest

    /// Called once, when the panel ends.
    let finish: (FilePanelOutcome) -> Void

    /// The folder shown and what it holds: one per presentation.
    @State private var browser: FileBrowser

    /// The items selected, where several may be chosen.
    @State private var selection: Set<URL> = []

    /// The item selected, where one may be chosen.
    @State private var singleSelection: URL?

    /// The name typed in a save panel's field.
    @State private var name: String

    /// The file a save would replace, while the panel asks whether to.
    @State private var replacing: URL?

    /// Whether the New Folder alert is up (``FilePanelNewFolderPrompt``).
    @State private var askingNewFolder = false

    /// The path typed in the go-to field, while it is open (`/` opens it).
    @State private var typedPath: String?

    /// What an open panel's type pop-up has chosen (``FileTypeChoice``).
    @State private var typeChoice: FileTypeChoice

    /// Which of the panel's fields holds the focus, where the panel moves it:
    /// to the name field when Return puts a file's name there, to the go-to
    /// field when `/` opens it, back to the folder when it closes, and in the
    /// column view to the column of the folder shown as it changes.
    @FocusState private var focus: FilePanelField?

    /// How the folder is shown, kept in the app's storage
    /// (``FilePanelViewMode``).
    @AppStorage private var viewMode: FilePanelViewMode

    /// Whether the preview shows, kept in the app's storage beside the view
    /// mode (``FilePanelPreviewVisibility``).
    @AppStorage private var previewVisibility: FilePanelPreviewVisibility

    /// Whether hidden files are listed, kept in the app's storage beside the
    /// view mode and preview (``FilePanelRequest/showsHiddenFilesStorageKey(for:)``).
    @AppStorage private var showsHiddenFiles: Bool

    /// The control size in force, which decides how much room the panel's
    /// parts have between them (``spacing(controlSize:verticalSizeClass:)``).
    @Environment(\.controlSize) private var controlSize

    /// Whether the terminal is short of rows, where the panel stays dense.
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// The key that stands in for ⌘, which the status bar names the panel's
    /// chords with (``FilePanelCommand``).
    @Environment(\.commandKey) private var commandKey

    /// Whether the terminal speaks the kitty keyboard protocol, without which
    /// the status bar names none of the chords: their Control stand-ins
    /// cannot arrive as themselves (``FilePanelCommand``).
    @Environment(\.keyboardReporting) private var keyboardReporting
    /// The app's row chords, which the folder's rows take but for
    /// ``RowAction/deselectAll``: see ``rows(showsPreview:width:)``.
    @Environment(\.rowShortcuts) private var rowShortcuts

    /// The machine the notice above the path names, where the panel browses
    /// one the user is not at: judged as the panel opens, off the main actor
    /// (``FilePanelSession``), so it shows a moment later.
    @State private var remoteHost: String?

    /// A session pinned in place of this process's (tests, the Example).
    @Environment(\.filePanelSession) private var pinnedSession
    @Environment(\.stringLanguage) private var stringLanguage

    init(request: FilePanelRequest, finish: @escaping (FilePanelOutcome) -> Void) {
        self.request = request
        self.finish = finish
        _browser = State(
            initialValue: FileBrowser(
                directory: request.startDirectory, rule: request.rule, showsHiddenFiles: request.showsHiddenFiles))
        _name = State(initialValue: request.defaultFilename ?? "")
        _typeChoice = State(initialValue: request.initialTypeChoice)
        _viewMode = AppStorage(wrappedValue: .list, request.viewModeKey)
        _previewVisibility = AppStorage(wrappedValue: .automatic, request.previewKey)
        _showsHiddenFiles = AppStorage(wrappedValue: request.showsHiddenFiles, request.showsHiddenFilesKey)
    }

    var body: some View {
        // A reader for the panel's width, which decides whether the preview
        // shows until the user says (``FilePanelPreviewVisibility``). The box
        // takes the sheet's size whatever it holds — the folder's views are
        // greedy — so the reader changes nothing of it.
        GeometryReader { proxy in
            box(folderWidth: proxy.size.width - Self.boxChrome)
        }
        .onChange(of: showsHiddenFiles, initial: true) { _, hidden in
            if browser.showsHiddenFiles != hidden {
                browser.showsHiddenFiles = hidden
            }
        }
        .onChange(of: request.rule.locale) { _, locale in
            browser.localize(locale: locale, stringLanguage: request.rule.stringLanguage)
        }
        .onChange(of: request.rule.stringLanguage) { _, language in
            browser.localize(locale: request.rule.locale, stringLanguage: language)
        }
        .task(id: browser.refreshKey) { await browser.refresh() }
        .task(id: pinnedSession) {
            remoteHost = await FilePanelSession.noticeHost(pinned: pinnedSession, visibility: request.remoteNotice)
        }
    }

    /// The cells the box takes beside what it holds: a border and a cell of
    /// padding at each side.
    private static let boxChrome = 4

    /// A dialog's box, as ``Dialog`` draws one, but with a body that does not
    /// scroll: the table is the part that scrolls, and it takes the sheet's
    /// whole height, where a dialog's body is as tall as its content and
    /// scrolls past the sheet's. What it holds is `folderWidth` cells wide.
    private func box(folderWidth: Int) -> some View {
        let showsPreview = previewVisibility.isShown(inWidth: folderWidth)
        return makeContainer(
            title: request.title,
            config: ContainerConfig(
                titleColor: .palette.accent, padding: EdgeInsets(horizontal: 1, vertical: 0),
                footerAlignment: .trailing),
            content: FilePanelNewFolderPrompt(
                content: replaceAlert(on: panelContent(showsPreview: showsPreview, width: folderWidth)),
                isPresented: $askingNewFolder, browser: browser),
            footer: footer
        )
        // On the box, so they are heard wherever the focus is in the panel,
        // its buttons too.
        .filePanelCommands { perform($0, showsPreview: showsPreview) }
    }

    /// What the box holds, `width` cells wide: the message (sharing its top line
    /// with the remote-machine notice when both are shown, or the centred
    /// notice alone at the top when there is no message), a save panel's name
    /// field, the path and the folder's items — with the preview, where it
    /// `showsPreview` — with the room between them the control size gives
    /// (``spacing(controlSize:verticalSizeClass:)``).
    private func panelContent(showsPreview: Bool, width: Int) -> some View {
        let spacing = Self.spacing(controlSize: controlSize, verticalSizeClass: verticalSizeClass)
        return VStack(alignment: .leading, spacing: spacing) {
            if let message = request.message {
                if let remoteHost {
                    HStack(alignment: .top, spacing: 2) {
                        Text(message).foregroundStyle(.palette.foregroundSecondary)
                        Spacer(minLength: 0)
                        FilePanelRemoteNotice(hostName: remoteHost, alignment: .trailing)
                    }
                } else {
                    Text(message).foregroundStyle(.palette.foregroundSecondary)
                }
            } else if let remoteHost {
                FilePanelRemoteNotice(hostName: remoteHost, alignment: .center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            if request.saveContentTypes != nil {
                FilePanelNameField(
                    label: request.filenameLabel
                        ?? filePanelWord(LocalizationKey.FilePanel.saveAs, in: stringLanguage),
                    name: $name
                )
                .focused($focus, equals: .name)
                .onSubmit { confirm() }
            }
            pathRow(showsPreview: showsPreview)
            rows(showsPreview: showsPreview, width: width)
            if let choices = request.typeChoices {
                let saves = request.saveContentTypes != nil
                let selection = saves ? formatChoice : filterChoice
                // With what the name says now, where that is a type it can't
                // be given: `README` is data.
                let named = selection.wrappedValue
                FilePanelTypePopUp(
                    choices: choices.contains(named) ? choices : choices + [named], selection: selection, saves: saves)
            }
        }
        // The focus starts in the name field to save and in the folder to
        // open, as a macOS panel's does: not on the path control, the first
        // control in reading order.
        .defaultFocus($focus, request.saveContentTypes != nil ? .name : folderField)
        // In the column view, going up selects the folder come from in the
        // folder above, so the way back down still shows beside it, as
        // Finder's does (`FilePanelColumnView`). And the keys, where they were
        // in a column, go to the folder shown's: one above, which shows
        // already (←, Backspace, the ↰ button, ~), or one below that showed
        // already beside the folder selected; a column that opens takes them
        // itself as well.
        .onChange(of: browser.directory) { old, new in
            guard viewMode == .columns else { return }
            if let child = Self.folder(in: new, toward: old) {
                if request.allowsMultipleSelection { selection = [child] } else { singleSelection = child }
            }
            if case .column = focus { focus = .column(new.path) }
        }
    }

    /// The path bar, or the go-to field in its place while `/` has it open.
    /// The bar's Preview button shows whether the preview `showsPreview`, and
    /// opening or closing it is the user's choice from then on.
    @ViewBuilder private func pathRow(showsPreview: Bool) -> some View {
        if typedPath != nil {
            FilePanelGoToField(path: Binding(get: { typedPath ?? "" }, set: { typedPath = $0 }))
                .focused($focus, equals: .path)
                .onSubmit { goToTypedPath() }
                .onKeyPress(.tab) {
                    completeTypedPath()
                    return .handled
                }
                .onKeyPress(.escape) {
                    closeGoToField()
                    return .handled
                }
        } else {
            FilePanelPathBar(
                browser: browser, home: request.homeDirectory, viewMode: $viewMode,
                showsPreview: Binding(
                    get: { showsPreview }, set: { previewVisibility = $0 ? .shown : .hidden }))
        }
    }

    /// The field the folder's view holds the focus in: the list view's table,
    /// or the column view's column of the folder shown.
    private var folderField: FilePanelField {
        viewMode == .list ? .rows : .column(browser.directory.path)
    }

    /// The alert a save asks before replacing a file, on `content`: inside
    /// the box, not on it, since the box takes the sheet's size and clears it
    /// for what it holds, and an alert presented where the sheet's size is
    /// still in the environment took that size too.
    private func replaceAlert(on content: some View) -> some View {
        content.alert(
            replaceTitle, isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } })
        ) {
            Button(localized: LocalizationKey.Button.cancel, role: .cancel) {}
            Button(localized: LocalizationKey.Button.replace, role: .destructive) {
                if let replacing { finish(.chose([replacing], ending)) }
            }
        } message: {
            Text(
                LocalizedStringKey.substituting(
                    [DirectoryListing.displayName(of: browser.directory)],
                    into: filePanelWord(LocalizationKey.FilePanel.replaceMessage, in: stringLanguage)))
        }
    }

    /// The replace alert's title, naming the file.
    private var replaceTitle: String {
        LocalizedStringKey.substituting(
            [replacing?.lastPathComponent ?? ""],
            into: filePanelWord(LocalizationKey.FilePanel.replaceTitle, in: stringLanguage))
    }

    // MARK: - The folder's items

    /// The folder's items in the view chosen (``FilePanelFolderView``), with
    /// the preview where it `showsPreview`, `width` cells wide, and the keys
    /// and the primary action the panel gives them.
    @ViewBuilder private func rows(showsPreview: Bool, width: Int) -> some View {
        FilePanelFolderView(
            browser: browser, viewMode: viewMode, home: request.homeDirectory,
            allowsMultipleSelection: request.allowsMultipleSelection, selection: selectable,
            singleSelection: selectableSingle, focus: $focus, showsPreview: showsPreview, width: width)
            // ⌃⇧A is ⇧⌘A here, Go to Applications (``FilePanelCommand``), which
            // is heard once the focused control has let the key go: a list's
            // deselect-all, on the same chord, would take it first. So the rows
            // leave it unbound, and keep ⌃A, which deselects a folder whose
            // every row is selected (HE-LISTESC, 2026-12-05).
            .environment(
                \.rowShortcuts, RowShortcuts(rowShortcuts.overrides.merging([.deselectAll: .unbound]) { $1 }))
            .contextMenu(forSelectionType: URL.self) { _ in
            } primaryAction: { urls in
                activate(urls)
            }
            // Backspace, and in the column view ←: the list view's outline
            // has ← for itself, to close a branch or go to the row a branch
            // is under, as an outline view's does.
            .onKeyPress(keys: enclosingFolderKeys, phases: [.down, .repeat]) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                browser.goUp()
                return .handled
            }
            // Typed, not chords: a ⌘ chord the kitty keyboard protocol lets
            // through reaches `onKeyPress` too, and ⌘/ is not "/".
            .onKeyPress(keys: ["~"]) { press in
                guard !press.modifiers.contains(.command) else { return .ignored }
                browser.open(request.homeDirectory)
                return .handled
            }
            .onKeyPress(keys: ["/"]) { press in
                guard !press.modifiers.contains(.command) else { return .ignored }
                openGoToField()
                return .handled
            }
            // Beside the Mac's ⇧⌘N, whose Control stand-in a legacy encoding
            // sends without its Shift (`FilePanelCommand`): typed, as `/` is.
            .onKeyPress(keys: ["+"]) { press in
                guard createsFolders, !press.modifiers.contains(.command) else { return .ignored }
                askingNewFolder = true
                return .handled
            }
            // Beside ⇧⌘P, which arrives only under the kitty keyboard protocol,
            // and not in Windows Terminal, which keeps ⌃⇧P (the owner,
            // 2026-11-19). Unmodified, so a chord on = stays the app's.
            .onKeyPress(keys: ["="]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                previewVisibility = showsPreview ? .hidden : .shown
                return .handled
            }
            // Added to the sheet's own Escape item, which presses the Cancel
            // button (`StatusBarState.keepPresentationItem`).
            .statusBarItems(
                Self.statusItems(
                    viewMode: viewMode, createsFolders: createsFolders, commandKey: commandKey,
                    reporting: keyboardReporting, language: stringLanguage))
    }

    /// The keys to the enclosing folder in the view shown.
    private var enclosingFolderKeys: Set<KeyEquivalent> {
        viewMode == .list ? [.delete] : [.delete, .leftArrow]
    }

    /// The selection, through a binding that refuses an item that can be
    /// neither chosen nor opened (``FileEntry/isDimmed``): the cursor still
    /// lands on one, as on a macOS panel, but Space does not select it.
    ///
    /// Not `.selectionDisabled()` on the rows, which would also take the
    /// cursor past them: that needs the table's row builder, which builds
    /// every row's traits on every frame — 195 ms a frame for a folder of
    /// 20,000 items in a debug build, where the data form takes 22.
    ///
    /// Each URL offered is looked up (``FileBrowser/entry(for:)``): a URL the
    /// folder does not list is kept, as the selection keeps what was chosen
    /// in another folder, and only a dimmed row is refused.
    private var selectable: Binding<Set<URL>> {
        Binding(
            get: { selection },
            set: { urls in selection = urls.filter { browser.entry(for: $0)?.isDimmed != true } })
    }

    /// ``selectable``, for a single selection.
    private var selectableSingle: Binding<URL?> {
        Binding(
            get: { singleSelection },
            set: { url in singleSelection = url.flatMap { browser.entry(for: $0)?.isDimmed == true ? nil : $0 } })
    }

    /// An open panel's type pop-up's choice, which narrows or widens the
    /// files the browser lets the user choose.
    private var filterChoice: Binding<FileTypeChoice> {
        Binding(
            get: { typeChoice },
            set: { choice in
                typeChoice = choice
                browser.filterFiles(by: choice.fileTypes)
            })
    }

    /// A save panel's Format pop-up's choice: the type the name's extension
    /// names, and a choice gives the name the chosen type's extension
    /// (``SaveName/renamed(_:as:among:)``) — one truth, the name, as macOS's
    /// pop-up rewrites the name.
    private var formatChoice: Binding<FileTypeChoice> {
        let types = request.saveContentTypes ?? []
        return Binding(
            get: { SaveName.type(for: name, among: types).map(FileTypeChoice.type) ?? .supported },
            set: { choice in
                if case .type(let type) = choice { name = SaveName.renamed(name, as: type, among: types) }
            })
    }

    // MARK: - The buttons

    @ViewBuilder private var footer: some View {
        HStack(spacing: 2) {
            if createsFolders {
                Button(localized: LocalizationKey.FilePanel.newFolder) {
                    askingNewFolder = true
                }
            }
            Toggle(
                isOn: Binding(
                    get: { browser.showsHiddenFiles },
                    set: {
                        showsHiddenFiles = $0
                        browser.showsHiddenFiles = $0
                    })
            ) {
                Text(localized: LocalizationKey.FilePanel.showHiddenFiles)
            }
            Spacer()
            Button(localized: LocalizationKey.Button.cancel) {
                finish(.cancelled(ending))
            }
            .keyboardShortcut(.cancelAction)
            Button(request.confirmationLabel) {
                confirm()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(!canConfirm)
        }
    }

    // MARK: - Choosing

    /// The items of the folder shown that are selected now, in the rows'
    /// order: looked up, so that it costs the selection's size, not the
    /// folder's, on every body.
    private var selectedEntries: [FileEntry] {
        if request.allowsMultipleSelection { return browser.entries(for: selection) }
        return browser.entries(for: singleSelection.map { [$0] } ?? [])
    }

    /// Whether the folder currently shown can be chosen when nothing inside it
    /// is selected, honouring `fileDialogURLEnabled(_:)`.
    private var canChooseCurrentFolder: Bool {
        guard request.rule.choosesFolders else { return false }
        guard let predicate = request.rule.urlEnabled else { return true }
        return (try? predicate.evaluate(browser.directory)) ?? false
    }

    /// What the confirmation button chooses now, of `selected`: its
    /// choosable items, or else the folder shown when a folder may be chosen.
    private func confirmable(_ selected: [FileEntry]) -> [URL] {
        let chosen = selected.filter(\.isChoosable).map(chosenURL)
        if !chosen.isEmpty { return chosen }
        return canChooseCurrentFolder && selected.isEmpty ? [browser.directory] : []
    }

    /// Whether the confirmation button does anything: it chooses, or it opens
    /// the one folder selected, as a macOS panel's Open opens a folder that
    /// cannot be chosen.
    ///
    /// Whether ``confirmable(_:)`` chooses anything is asked without the URLs
    /// it would choose: a link's is resolved where links are
    /// (`resolvingSymlinksInPath()`, a file-system call for each link
    /// selected), which is the confirmation's to do, not each body's.
    private var canConfirm: Bool {
        if request.saveContentTypes != nil { return saveDestination(checkingDisk: false) != nil }
        let selected = selectedEntries
        let choosesAny = selected.contains(where: \.isChoosable) || (canChooseCurrentFolder && selected.isEmpty)
        return choosesAny || openableSelection(selected) != nil
    }

    /// Where a save panel saves now: the folder shown and the name resolved
    /// (``SaveName/resolve(_:contentTypes:)``); `nil` for a name no file can
    /// have, or one that is a folder's in the folder shown (unless a save type
    /// itself conforms to `.directory`, as a package does).
    ///
    /// Pass `checkingDisk: false` during `body` evaluation so typing never
    /// performs a synchronous main-actor `stat`; `save()` passes `true` so
    /// confirmation always checks the live file system.
    private func saveDestination(checkingDisk: Bool) -> URL? {
        guard let types = request.saveContentTypes, let resolved = SaveName.resolve(name, contentTypes: types)
        else { return nil }
        let destination = browser.directory.appendingPathComponent(resolved)
        let allowsDirectory = types.contains { $0.conforms(to: .directory) }
        if !allowsDirectory {
            if checkingDisk {
                var isDirectory: ObjCBool = false
                if unsafe FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory),
                    isDirectory.boolValue
                {
                    return nil
                }
            } else if browser.hasFolder(named: resolved) {
                return nil
            }
        }
        return destination
    }

    /// Where the panel is now, for the presenter to keep.
    private var ending: FilePanelEnding {
        FilePanelEnding(directory: browser.directory, showsHiddenFiles: browser.showsHiddenFiles)
    }

    /// The confirmation button.
    private func confirm() {
        if request.saveContentTypes != nil {
            save()
            return
        }
        let selected = selectedEntries
        if let folder = openableSelection(selected) {
            browser.open(folder)
            return
        }
        let urls = confirmable(selected)
        guard !urls.isEmpty else { return }
        finish(.chose(urls, ending))
    }

    /// Return or a double-click on `urls`: the rows under the cursor, or the
    /// selection when the cursor is in it. One folder opens; otherwise the
    /// items that can be chosen are.
    private func activate(_ urls: Set<URL>) {
        let entries = browser.entries(for: urls)
        if entries.count == 1, let entry = entries.first, entry.isFolder {
            browser.open(entry.openedURL)
            return
        }
        // To save, a file is a name to save under, not a choice.
        if request.saveContentTypes != nil {
            if let entry = entries.first(where: \.isChoosable) {
                name = entry.name
                focus = .name
            }
            return
        }
        let chosen = entries.filter(\.isChoosable).map(chosenURL)
        guard !chosen.isEmpty, request.allowsMultipleSelection || chosen.count == 1 else { return }
        finish(.chose(chosen, ending))
    }

    /// Saves under the name typed, in the folder shown — once the user says
    /// to replace the file already there, if there is one.
    private func save() {
        guard let destination = saveDestination(checkingDisk: true) else { return }
        if FileManager.default.itemExists(atPath: destination.path) {
            replacing = destination
            return
        }
        finish(.chose([destination], ending))
    }

    // MARK: - The chords

    /// Carries out one of the panel's chords (``FilePanelCommand``), where
    /// the preview `showsPreview` now, and answers whether it took the key: a
    /// chord that has nothing to do (no item selected for ⌘↓, a place that
    /// does not exist, New Folder where the panel makes none) goes on.
    private func perform(_ command: FilePanelCommand, showsPreview: Bool) -> Bool {
        // The go-to field keeps the keys while it is open, but for ⌘., which
        // closes it as Escape does.
        guard typedPath == nil || command == .cancel else { return false }
        switch command {
        case .listView, .columnsView:
            let mode: FilePanelViewMode = command == .listView ? .list : .columns
            // The keys follow into the new view where they were in the old.
            let wasInFolder = focus == folderField
            viewMode = mode
            if wasInFolder { focus = mode == .list ? .rows : .column(browser.directory.path) }
        case .togglePreview:
            previewVisibility = showsPreview ? .hidden : .shown
        case .enclosingFolder:
            browser.goUp()
        case .openSelection:
            let selected = selectedEntries
            guard !selected.isEmpty else { return false }
            activate(Set(selected.map(\.url)))
        case .goToFolder:
            openGoToField()
        case .home, .desktop, .downloads, .documents, .applications:
            guard let place = command.place(home: request.homeDirectory) else { return false }
            browser.open(place)
        case .newFolder:
            guard createsFolders else { return false }
            askingNewFolder = true
        case .toggleHiddenFiles:
            let hidden = !browser.showsHiddenFiles
            showsHiddenFiles = hidden
            browser.showsHiddenFiles = hidden
        case .cancel:
            if typedPath != nil { closeGoToField() } else { finish(.cancelled(ending)) }
        }
        return true
    }

    // MARK: - Going to a typed path

    /// Opens the go-to field on the folder shown, written as the path bar
    /// writes it, and moves the focus there.
    private func openGoToField() {
        let shown = FilePanelPathBar.displayPath(of: browser.directory, home: request.homeDirectory)
        typedPath = shown.hasSuffix("/") ? shown : shown + "/"
        focus = .path
    }

    /// Closes the go-to field and gives the folder the focus again.
    private func closeGoToField() {
        typedPath = nil
        focus = folderField
    }

    /// Return in the go-to field: a folder opens; a file opens the folder it
    /// is in, and to save gives its name to the name field; a path to
    /// nothing leaves the field open to be mended.
    private func goToTypedPath() {
        guard let typed = typedPath else { return }
        let url = PathCompletion.resolve(typed, relativeTo: browser.directory, home: request.homeDirectory)
        var isDirectory: ObjCBool = false
        guard unsafe FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            browser.open(url)
        } else {
            browser.open(url.deletingLastPathComponent())
            if request.saveContentTypes != nil { name = url.lastPathComponent }
        }
        closeGoToField()
    }

    /// Tab in the go-to field: the path's last part completed, as a shell
    /// completes it.
    private func completeTypedPath() {
        guard let typed = typedPath else { return }
        typedPath = PathCompletion.complete(typed, relativeTo: browser.directory, home: request.homeDirectory)
    }
}
