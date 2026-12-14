//  🖥️ TUI — A Terminal UI framework for Swift
//  ListPage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUI

// MARK: - Demo Item

/// A simple item for list demos.
private struct FileItem: Identifiable {
    let id: String
    let name: String
    let size: String
    let icon: String

    static let sampleFiles: [Self] = [
        Self(id: "1", name: "README.md", size: "4.2 KB", icon: "📄"),
        Self(id: "2", name: "Package.swift", size: "1.8 KB", icon: "📦"),
        Self(id: "3", name: "Sources", size: "128 KB", icon: "📁"),
        Self(id: "4", name: "Tests", size: "64 KB", icon: "📁"),
        Self(id: "5", name: ".gitignore", size: "0.5 KB", icon: "📄"),
        Self(id: "6", name: "LICENSE", size: "1.1 KB", icon: "📄"),
        Self(id: "7", name: "docs", size: "256 KB", icon: "📁"),
        Self(id: "8", name: "plans", size: "32 KB", icon: "📁"),
        Self(id: "9", name: ".swiftlint.yml", size: "1.2 KB", icon: "⚙️"),
        Self(id: "10", name: ".github", size: "8 KB", icon: "📁"),
        Self(id: "11", name: "Makefile", size: "0.8 KB", icon: "📄"),
        Self(id: "12", name: ".claude", size: "16 KB", icon: "📁"),
    ]

    /// A longer list for the multi-line follow-margin demo — enough rows that the
    /// viewport overflows substantially, so the difference between the edge,
    /// "2 lines early", and centred follow margins is clearly visible while
    /// paging the selection down through the list.
    static let manyFiles: [Self] = {
        let icons = ["📄", "📦", "📁", "⚙️", "🖼️", "🎬", "🎵", "🗜️"]
        let stems = ["report", "config", "assets", "module", "notes", "draft", "archive", "backup", "index", "manifest"]
        let exts = ["md", "swift", "txt", "json", "png"]
        return (1...40).map { (i: Int) -> Self in
            // Each part in a typed `let`: as one initialiser's arguments, the
            // interpolations' arithmetic was too much for the type checker.
            let name: String = "\(stems[i % stems.count])-\(i).\(exts[i % exts.count])"
            let kilobytes: Int = (i * 37) % 900 + 1
            let size: String = "\(kilobytes).\(i % 10) KB"
            return Self(id: "m\(i)", name: name, size: size, icon: icons[i % icons.count])
        }
    }()
}

// MARK: - List Page

/// List component demo page.
///
/// Shows interactive list features including:
/// - Single selection with binding
/// - Multi-selection with binding
/// - Keyboard navigation (Up/Down/Home/End/PageUp/PageDown)
/// - Mouse-wheel scrolling (independent of selection — wheel
///   scrolls the viewport, arrow keys move the selection)
/// - Unfocused selection visibility (`.automatic` vs `.hidden`)
/// - Scroll indicators
struct ListPage: View {
    /// What the editable list's moves and deletions register their undo with:
    /// SwiftUI leaves a list's undo to the app, and so does TUI.
    @Environment(\.undoManager) private var undoManager
    @State private var singleSelection: String?
    @State private var multiSelection: Set<String> = []
    @State private var transientSelection: String?
    @State private var multiLineSelection: String?
    @State private var treeSelection: String?
    @State private var multiLineByLine = true
    /// Whether the multi-line demo's list has a selection at all — see the
    /// toggle's comment.
    @State private var multiLineSelectable = true
    @State private var multiLineFollowMargin = FollowMarginChoice.none.rawValue
    @State private var browserURL: URL = FileBrowser.seedDirectory()
    // The 6% was measured on 2026-11-08.
    /// `browserURL`'s rows, read when the browser goes there — not in the
    /// body, which runs every frame the page draws: reading the directory
    /// there was 6% of a frame.
    @State private var browserEntries: [BrowserEntry] = []
    @State private var searchQuery = ""
    @State private var editableItems = [
        "🍎 Apple", "🍌 Banana", "🍒 Cherry", "🍇 Grape", "🍑 Peach", "🍋 Lemon",
    ]
    @State private var editableSelection: Set<String> = []
    @State private var reorderFeedback = ReorderFeedbackChoice.live.rawValue
    @State private var borderedStyleSelection: String?
    @State private var surfaceStyleSelection: String?
    @State private var showsSeparators = false

    private static let fruits = [
        "Apple", "Apricot", "Banana", "Blueberry", "Cherry",
        "Grape", "Lemon", "Mango", "Orange", "Peach",
    ]

    /// The editable list's swipe actions, each undoable as the list's own
    /// edits are.
    private func removeEditable(_ item: String) {
        let before = editableItems
        editableItems.removeAll { $0 == item }
        undoManager?.registerRestoring($editableItems, to: before, actionName: L("undo.action.delete"))
    }

    private func moveEditableToTop(_ item: String) {
        guard let index = editableItems.firstIndex(of: item), index > 0 else { return }
        let before = editableItems
        editableItems.move(fromOffsets: [index], toOffset: 0)
        undoManager?.registerRestoring($editableItems, to: before, actionName: L("undo.action.move"))
    }

    /// One of the styles section's sectioned lists, under its style's name:
    /// the sample files, the folders and the rest in a section each.
    private func sectionedList(_ name: String, selection: Binding<String?>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: name).dim()
            List(selection: selection) {
                Section("page.list.styles.folders") {
                    ForEach(FileItem.sampleFiles.filter { $0.icon == "📁" }) { file in
                        Text(file.name)
                    }
                }
                Section("page.list.styles.files") {
                    ForEach(FileItem.sampleFiles.filter { $0.icon != "📁" }) { file in
                        Text(file.name)
                    }
                }
            }
            // On the list, so every row and section takes it.
            .listRowSeparator(showsSeparators ? .visible : .automatic)
            .listSectionSeparator(showsSeparators ? .visible : .automatic)
            .frame(height: 8)
        }
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        // The page is taller than most terminals, so it's wrapped in a
        // ScrollView (greedy on both axes) — scroll the wheel, or Tab through the
        // controls and the viewport follows focus. The two selection lists below
        // are given a fixed height so they don't consume the whole viewport
        // (an unconstrained List fills its available height).
        ScrollView {
            content
        }
        .navigationTitle("menu.item.lists")
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 1) {

            DemoSection("page.list.searchableSection") {
                VStack(alignment: .leading, spacing: 1) {
                    Text("page.list.searchableExplain")
                        .foregroundStyle(.palette.foregroundSecondary)

                    let matches = searchQuery.isEmpty
                        ? Self.fruits
                        : Self.fruits.filter { $0.localizedCaseInsensitiveContains(searchQuery) }
                    Group {
                        if matches.isEmpty {
                            Text("page.list.searchableEmpty").dim()
                        } else {
                            List {
                                ForEach(matches, id: \.self) { Text($0) }
                            }
                            .frame(height: 6)
                        }
                    }
                    // The .searchable field filters `Self.fruits` above (app-driven).
                    .searchable(text: $searchQuery)
                }
            }

            DemoSection("page.list.editableSection") {
                VStack(alignment: .leading, spacing: 1) {
                    Text("page.list.editableInstruction")
                        .foregroundStyle(.palette.foregroundSecondary)
                    Text("page.rows.keyboardMoveHint")
                        .foregroundStyle(.palette.foregroundSecondary)
                    Text("page.list.swipeHint")
                        .foregroundStyle(.palette.foregroundSecondary)
                    Picker("page.list.reorderFeedback", selection: $reorderFeedback) {
                        ForEach(ReorderFeedbackChoice.allCases, id: \.rawValue) { choice in
                            Text(choice.label).tag(choice.rawValue)
                        }
                    }
                    // A SET binding: several rows can be selected, and then
                    // they reorder together — grab any one of them.
                    List(selection: $editableSelection) {
                        ForEach(editableItems, id: \.self) { item in
                            Text(item)
                                // Revealed from the keyboard on the cursor row
                                // (a terminal has no swipe): ⇧← or ⌃T, ⇧→ or ⌃L.
                                .swipeActions {
                                    Button("page.list.swipeDelete", role: .destructive) { removeEditable(item) }
                                }
                                .swipeActions(edge: .leading) {
                                    Button("page.list.swipeToTop") { moveEditableToTop(item) }
                                }
                        }
                            // Each registers its own undo — Ctrl-Z, Edit ▸ Undo
                            // Move — with TUI's `registerRestoring`.
                            .onMove { source, destination in
                                let before = editableItems
                                editableItems.move(fromOffsets: source, toOffset: destination)
                                undoManager?.registerRestoring(
                                    $editableItems, to: before, actionName: L("undo.action.move"))
                            }
                            .onDelete { offsets in
                                let before = editableItems
                                editableItems.remove(atOffsets: offsets)
                                undoManager?.registerRestoring(
                                    $editableItems, to: before, actionName: L("undo.action.delete"))
                            }
                    }
                    .frame(height: 8)
                    // Drag a row and watch the difference: .live reorders under
                    // the cursor, .dimmed shows the row itself, faint, in the slot
                    // it would land in, .cursor leaves that slot empty and carries
                    // the row on the pointer instead.
                    .rowReorderFeedback(
                        ReorderFeedbackChoice(rawValue: reorderFeedback)?.feedback ?? .live)
                }
            }

            // The other way rows move: a value the app defines, dragged to
            // wherever accepts it. Reordering and moving between lists, in one
            // section — see RowTransferDemoSection for why it cannot be the
            // section above with extra modifiers.
            RowTransferDemoSection()

            // Bottom-aligned: the browser column is one line taller (its path
            // caption sits above the list), and both lists are equally tall —
            // aligning bottoms therefore aligns the LIST tops exactly.
            HStack(alignment: .bottom, spacing: 2) {
                // A real file browser: single-click (or Space) selects a row;
                // double-click OR Return/Enter on the focused row activates it
                // (the `primaryAction` of `.contextMenu(forSelectionType:)`) —
                // opening a folder in place; the ".." row (↰) navigates up.
                VStack(alignment: .leading, spacing: 0) {
                    Text(browserURL.path).dim()
                    List("page.list.singleSelection", selection: $singleSelection) {
                        ForEach(browserEntries) { entry in
                            HStack(spacing: 1) {
                                Text(entry.icon)
                                Text(entry.name)
                            }
                        }
                    }
                    // Page Up/Down, Home and End glide the rows (TUI-specific).
                    .scrollKeyboardAnimation()
                    // A primary action and no menu: an empty menu never opens.
                    .contextMenu(forSelectionType: String.self) { _ in
                    } primaryAction: { ids in
                        if let id = ids.first,
                            let entry = browserEntries.first(where: { $0.id == id }), entry.isDirectory
                        {
                            browserURL = entry.url
                        }
                    }
                    .frame(height: 10)
                }
                .frame(maxWidth: .infinity)
                .onChange(of: browserURL, initial: true) {
                    browserEntries = FileBrowser.entries(at: browserURL)
                }

                List(
                    "page.list.multiSelection",
                    selection: $multiSelection
                ) {
                    ForEach(FileItem.sampleFiles) { file in
                        HStack(spacing: 1) {
                            Text(file.icon)
                            Text(file.name)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 10)
            }

            DemoSection("page.list.currentSelections") {
                VStack(alignment: .leading, spacing: 1) {
                    ValueDisplayRow("page.list.single", singleSelection ?? L("page.list.none"))
                    ValueDisplayRow(
                        "page.list.multi",
                        multiSelection.isEmpty
                            ? L("page.list.none")
                            : multiSelection.sorted().joined(separator: ", ")
                    )
                    Text("component.multiSelectHint")
                        .foregroundStyle(.palette.foregroundSecondary)
                }
            }

            DemoSection(
                "page.list.unfocusedSection"
            ) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("page.list.unfocusedBody")
                    .foregroundStyle(.palette.foregroundSecondary)

                    List(
                        "page.list.transientPicker",
                        selection: $transientSelection
                    ) {
                        ForEach(FileItem.sampleFiles) { file in
                            HStack(spacing: 1) {
                                Text(file.icon)
                                Text(file.name)
                            }
                        }
                    }
                    .frame(height: 8)
                    .unfocusedSelectionVisibility(.hidden)

                    ValueDisplayRow(
                        "page.list.boundValue",
                        transientSelection ?? L("page.list.none")
                    )
                }
            }

            DemoSection("page.list.stylesSection") {
                VStack(alignment: .leading, spacing: 1) {
                    Text("page.list.stylesBody")
                    .foregroundStyle(.palette.foregroundSecondary)

                    // Untitled lists so the styles read purely as their box
                    // chrome: `.plain` is borderless (rows flush, no walls),
                    // `.insetGrouped` wraps the rows in a bordered container.
                    // The label is a Text above each.
                    HStack(spacing: 2) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(".plain").dim()
                            List {
                                ForEach(FileItem.sampleFiles.prefix(3)) { file in
                                    HStack(spacing: 1) {
                                        Text(file.icon)
                                        Text(file.name)
                                    }
                                }
                            }
                            .listStyle(.plain)
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .leading, spacing: 0) {
                            Text(".insetGrouped").dim()
                            List {
                                ForEach(FileItem.sampleFiles.prefix(3)) { file in
                                    HStack(spacing: 1) {
                                        Text(file.icon)
                                        Text(file.name)
                                    }
                                }
                            }
                            .listStyle(.insetGrouped)
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // The default look beside TUI's prototype `.surface`
                    // style, which tells a list from the text around it by a
                    // surface of its own instead of a border (decisions A46).
                    // Sectioned, so the headers' stronger tone shows, and taller
                    // than it is tall enough for, so it scrolls.
                    Text("page.list.stylesSurfaceBody")
                        .foregroundStyle(.palette.foregroundSecondary)
                    // Separators as a rule line between rows (decisions A47):
                    // none by default, as a line of height each is dear.
                    Toggle("page.list.styles.separators", isOn: $showsSeparators)
                    HStack(alignment: .top, spacing: 2) {
                        sectionedList(".automatic", selection: $borderedStyleSelection)
                            .listStyle(.automatic)
                        sectionedList(".surface", selection: $surfaceStyleSelection)
                            .listStyle(.surface)
                    }
                }
            }

            // Rows can be any height — a `List` measures each row's rendered
            // height and windows/scrolls by lines, so a two-line cell just works.
            // 12 items in an 8-row frame → it scrolls, with a scrollbar.
            ListRowsDemo()

            // Every badge: counts, texts, the three prominences, and a tab's.
            BadgesDemo()

            DemoSection("page.list.multiLineSection") {
                VStack(alignment: .leading, spacing: 0) {
                    // Line- vs row-centric scrolling, live: with two-line rows,
                    // a wheel tick moves three LINES (the top row can rest
                    // partially clipped) or three whole ROWS.
                    Toggle("demo.scrollGranularity.line", isOn: $multiLineByLine)
                    // Granularity is a property of a SCROLL, not of a
                    // selection: there is no such thing as half a selected row,
                    // so the cursor always moves whole rows whatever this says.
                    // Turning selection off is the only way to see that —
                    // otherwise every wheel tick is followed by the list
                    // scrolling to keep the cursor in view, and the two
                    // behaviours are impossible to tell apart.
                    Toggle("demo.selectionEnabled", isOn: $multiLineSelectable)
                    // How early the list scrolls to follow the moving
                    // selection: at the edge (default), 2 lines early, or
                    // keeping the selection centred.
                    // NOT disabled with the selection off. The follow margin is
                    // about the FOCUS cursor, which every row view has whether or
                    // not it has a selection binding — `moveFocus(by:)` moves it
                    // and `ensureFocusedItemVisible()` scrolls to it, and this is
                    // how early. Only the highlight goes away with the binding.
                    FollowMarginPicker(selection: $multiLineFollowMargin)
                    multiLineList
                }
            }

            // A tree as the list's OWN rows: every visible node is a row, so
            // the cursor walks nodes, the selection binding holds a node's id,
            // and scrolling addresses nodes. The triangle opens a branch; the
            // rest of the row belongs to the list, to select — and the keyboard
            // divides the same way, Space to the selection and Return (or
            // Right / Left) to the disclosure.
            DemoSection("page.list.treeSection") {
                List(outlineDemoTree, children: \.children, selection: $treeSelection) { node in
                    Text(verbatim: node.id)
                }
                .frame(height: 8)
            }

            KeyboardHelpSection(
                "page.list.navigation",
                shortcuts: [
                    "page.list.help.navigate",
                    "page.list.help.jump",
                    "page.list.help.fastScroll",
                    "page.list.help.select",
                    "page.list.help.tree",
                    "page.list.help.switch",
                    "page.list.help.wheel",
                ]
            )
        }
    }

    /// The multi-line cells list — extracted so the granularity toggle can
    /// re-apply `.scrollsByLine` to it without deepening the section body.
    @ViewBuilder private var multiLineList: some View {
        multiLineListBody
            // Five rows of content: 5 × 2 lines, plus the border's two. Four
            // would do to show scrolling, but not to show the follow margin —
            // in a three-row viewport "one row of margin" and "centred" pick
            // the same row, so the picker above looked inert between those two
            // settings.
            .frame(height: 12)
            .scrollIndicators(.visible)
            .scrollsByLine(multiLineByLine)
            .scrollFollowMargin(
                FollowMarginChoice(rawValue: multiLineFollowMargin)?.margin ?? .none)
    }

    /// The list itself, with or without a selection binding — two different
    /// `List` initializers, so this is a branch rather than an optional.
    @ViewBuilder private var multiLineListBody: some View {
        if multiLineSelectable {
            List(selection: $multiLineSelection) { multiLineRows }
        } else {
            List { multiLineRows }
        }
    }

    @ViewBuilder private var multiLineRows: some View {
        ForEach(FileItem.manyFiles) { file in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 1) {
                    Text("\(file.icon) \(file.name)").bold()
                    Spacer()
                    // An animated cell inside a scrolling List row — it must
                    // keep spinning even though the row is memoized (see
                    // SpinnerRowAnimationTests).
                    Spinner(style: .dots)
                }
                Text(file.size).foregroundStyle(.palette.foregroundSecondary)
            }
        }
    }
}
