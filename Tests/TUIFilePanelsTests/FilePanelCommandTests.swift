//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelCommandTests.swift
//
//  A file panel's Finder chords, pressed through the whole input chain as
//  their Control stand-ins arrive under the default `commandKey` (the owner,
//  2026-10-28).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

/// Serialized for the reason ``FileImporterPanelTests`` is.
@MainActor
@Suite("File panel chords", .serialized)
struct FilePanelCommandTests {
    /// A panel opening on `start`, or `fixture`'s root, which is its home; to
    /// save where `saves`; its settings in `store` where one is named, else
    /// the driver's, which keeps the preview closed.
    private func panel(
        _ fixture: FilePanelFixture, caller: FilePanelCaller, start: URL? = nil, saves: Bool = false,
        multiple: Bool = false, store: MockStorageBackend? = nil
    ) -> some View {
        let presenter = FilePanelPresenter(
            content: Text("Page"), isPresented: caller.binding,
            request: {
                FilePanelRequest(
                    purpose: saves ? .save(contentTypes: [.plainText]) : .open(allowsMultipleSelection: multiple),
                    rule: FileChoiceRule(), title: "Open", confirmationLabel: "Open",
                    startDirectory: start ?? fixture.root, homeDirectory: fixture.root)
            },
            onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() })
        return Group {
            if let store {
                presenter.defaultAppStorage(store)
            } else {
                presenter
            }
        }
    }

    /// The key event `command`'s chord arrives as under the default
    /// `commandKey`, Control: ⇧⌘P as ⌃ and a capital P, as the kitty
    /// keyboard protocol reports it.
    private func chord(_ command: FilePanelCommand) -> KeyEvent {
        command.shortcuts[0].keyEvent(commandKey: .control)!
    }

    @Test("⇧⌘P closes and opens the preview, and the app's storage keeps it; ⌃P, its Shift lost, does nothing")
    func togglesPreview() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = MockStorageBackend()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("notes.md")
        await driver.waitFor("No Selection")
        #expect(chord(.togglePreview) == KeyEvent(key: .character("P"), ctrl: true, shift: true))
        driver.press([KeyEvent(key: .character("p"), ctrl: true)])
        #expect(driver.screen().contains("No Selection"))
        driver.press([chord(.togglePreview)])
        await settle { !driver.screen().contains("No Selection") }
        let key = FilePanelPreviewVisibility.storageKey(for: nil)
        #expect(store.entry(forKey: key, as: String.self).value == "hidden")
        driver.press([chord(.togglePreview)])
        await driver.waitFor("No Selection")
        #expect(store.entry(forKey: key, as: String.self).value == "shown")
        #expect(caller.heard.isEmpty)
    }

    @Test("⇧⌘P works from a save panel's name field, which has no use for it")
    func togglesFromNameField() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = MockStorageBackend()
        let driver = FilePanelDriver { panel(fixture, caller: caller, saves: true, store: store) }
        await driver.waitFor("notes.md")
        await driver.waitFor("No Selection")
        driver.press([chord(.togglePreview)])
        await settle { !driver.screen().contains("No Selection") }
        // The field still has the keys: a letter is typed into the name.
        driver.press([KeyEvent(key: .character("x"))])
        await settle {
            driver.screen().split(separator: "\n").contains { $0.contains("Save As:") && $0.contains("▐x ") }
        }
    }

    @Test("⌘3 shows the columns and ⌘2 the list, the keys following into each")
    func switchesViews() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        let list = await driver.waitFor("notes.md")
        #expect(list.contains("Date Modified"), "\(list)")
        driver.press([chord(.columnsView)])
        await settle { !driver.screen().contains("Date Modified") }
        #expect(
            driver.storage.entry(forKey: FilePanelViewMode.storageKey(for: nil), as: String.self).value == "columns")
        // The keys are in the column: Return opens Alpha/, its first row.
        driver.press(.enter)
        await driver.waitFor("~ │ Alpha")
        driver.press([chord(.listView)])
        await driver.waitFor("Date Modified")
        // And in the table: Return opens inner.txt's folder's first row.
        await driver.waitFor("inner.txt")
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
    }

    @Test("⌘↑ goes to the enclosing folder, ⌘↓ opens the folder selected")
    func upAndDown() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, start: fixture.url("Alpha")) }
        await driver.waitFor("inner.txt")
        driver.press([chord(.enclosingFolder)])
        await driver.waitFor("notes.md")
        #expect(!driver.screen().contains("inner.txt"))
        // Alpha/ selected (Space on the first row), ⌘↓ opens it.
        driver.press(.space)
        driver.press([chord(.openSelection)])
        await settle { !driver.screen().contains("notes.md") }
        #expect(driver.screen().contains("inner.txt"))
        #expect(caller.heard.isEmpty)
    }

    @Test("The Go chords go to home and the folders in it, where they exist")
    func goPlaces() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.url("Desktop"), withIntermediateDirectories: true)
        try Data("d".utf8).write(to: fixture.url("Desktop/desk.txt"))
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, start: fixture.url("Alpha")) }
        await driver.waitFor("inner.txt")
        driver.press([chord(.desktop)])
        await driver.waitFor("desk.txt")
        // There is no Documents: the chord does nothing.
        driver.press([chord(.documents)])
        #expect(driver.screen().contains("desk.txt"))
        driver.press([chord(.home)])
        await driver.waitFor("notes.md")
        // ⇧⌘G opens the go-to field, as `/` does.
        driver.press([chord(.goToFolder)])
        await driver.waitFor("Go to:")
        #expect(caller.heard.isEmpty)
    }

    /// A list or table deselects all on ⌃⇧A (HE-LISTESC, 2026-12-05), but in a
    /// panel ⌃⇧A is ⇧⌘A, Go to Applications. The panel's command is heard once
    /// the focused control has let the key go, so the panel unbinds its rows'
    /// `RowAction.deselectAll`: the table lets the chord go, and the command
    /// takes it.
    @Test("⇧⌘A goes to Applications from a table with a row selected, which does not take it")
    func applicationsOverDeselectAll() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver {
            panel(fixture, caller: caller, start: fixture.url("Alpha"), multiple: true)
        }
        await driver.waitFor("inner.txt")
        driver.press(.space)
        // As the kitty keyboard protocol sends it.
        #expect(chord(.applications) == KeyEvent(key: .character("A"), ctrl: true, shift: true))
        driver.press([chord(.applications)])
        if FilePanelCommand.applications.place(home: fixture.root) != nil {
            await settle { !driver.screen().contains("inner.txt") }
            #expect(!driver.screen().contains("inner.txt"), "went to Applications")
        } else {
            // No Applications here (Linux): the chord does nothing, and the row
            // is still selected for Return to choose.
            driver.press(.enter)
            #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
        }
    }

    @Test("⇧⌘. shows and hides the hidden files, however the terminal spells it; ⌘. cancels")
    func hiddenFilesAndCancel() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        let shown = await driver.waitFor("notes.md")
        #expect(!shown.contains(".hidden"))
        // Under the kitty protocol's alternate keys, ⌃>.
        #expect(chord(.toggleHiddenFiles) == KeyEvent(key: .character(">"), ctrl: true))
        driver.press([chord(.toggleHiddenFiles)])
        await driver.waitFor(".hidden")
        // Without them, ⌃. with the Shift bit: not ⌘., which cancels.
        driver.press([KeyEvent(key: .character("."), ctrl: true, shift: true)])
        await settle { !driver.screen().contains(".hidden") }
        #expect(caller.heard.isEmpty)
        driver.press([chord(.cancel)])
        await settle { !caller.heard.isEmpty }
        #expect(caller.heard == ["cancelled (presented: false)"] as [String])
    }

    @Test("The status bar names the preview's and the views' chords only where they can arrive")
    func statusItems() {
        func items(_ commandKey: CommandKeyBinding, _ reporting: KeyboardReporting) -> [String] {
            FilePanel.statusItems(viewMode: .list, createsFolders: false, commandKey: commandKey, reporting: reporting)
                .map(\.shortcut)
        }
        let enhanced = items(.control, KeyboardReporting(flags: .requested))
        #expect(enhanced.contains("⌃⇧P"), "\(enhanced)")
        #expect(enhanced.contains("⌃2|⌃3"), "\(enhanced)")
        #expect(!enhanced.contains("="), "\(enhanced)")
        // Where ⌃⇧P does not arrive, the preview's typed key is named instead.
        let legacy = items(.control, .legacy)
        #expect(!legacy.contains("⌃⇧P") && !legacy.contains("⌃2|⌃3") && legacy.contains("="), "\(legacy)")
        // No stand-in for ⌘, no chords.
        #expect(items(.unavailable, KeyboardReporting(flags: .requested)) == legacy)
        // A chord the terminal keeps for itself is not named either.
        let keepsPreview = items(
            .control,
            KeyboardReporting(
                flags: .requested, keptChords: [KeyboardShortcut("p", modifiers: [.control, .shift]).trigger]))
        #expect(
            !keepsPreview.contains("⌃⇧P") && keepsPreview.contains("=") && keepsPreview.contains("⌃2|⌃3"),
            "\(keepsPreview)")
    }

    @Test("A typed = opens and closes the preview too, but a save panel's name field types it")
    func typedPreviewKey() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = MockStorageBackend()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("notes.md")
        await driver.waitFor("No Selection")
        driver.press([KeyEvent(key: .character("="))])
        await settle { !driver.screen().contains("No Selection") }
        driver.press([KeyEvent(key: .character("="))])
        await driver.waitFor("No Selection")
        #expect(caller.heard.isEmpty)

        let saving = FilePanelDriver { panel(fixture, caller: FilePanelCaller(), saves: true, store: store) }
        await saving.waitFor("notes.md")
        await saving.waitFor("No Selection")
        saving.press([KeyEvent(key: .character("="))])
        await settle {
            saving.screen().split(separator: "\n").contains { $0.contains("Save As:") && $0.contains("▐= ") }
        }
        #expect(saving.screen().contains("No Selection"))
    }
}
