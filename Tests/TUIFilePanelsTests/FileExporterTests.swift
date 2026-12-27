//  🖥️ TUI — A Terminal UI framework for Swift
//  FileExporterTests.swift
//
//  The save panel, through `fileExporter` for `Transferable` items: the name,
//  the write, the replace alert, and saving several items into a folder.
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

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@Suite("Save names")
struct SaveNameTests {
    @Test("A name is given its type's extension unless it has one of the types'")
    func resolve() {
        #expect(SaveName.resolve("notes", contentTypes: [.plainText]) == "notes.txt")
        #expect(SaveName.resolve("notes.txt", contentTypes: [.plainText]) == "notes.txt")
        // Markdown is plain text, so its extension stands.
        #expect(SaveName.resolve("notes.md", contentTypes: [.plainText]) == "notes.md")
        #expect(SaveName.resolve("notes.pdf", contentTypes: [.plainText]) == "notes.pdf.txt")
        #expect(SaveName.resolve("  notes ", contentTypes: []) == "notes")
        #if !os(Windows)
            #expect(SaveName.resolve("notes.", contentTypes: [.plainText]) == "notes.txt")
        #endif
        #expect(SaveName.renamed("notes.", as: .plainText, among: [.plainText]) == "notes.txt")
    }

    @Test("A name no file can have is no name")
    func invalid() {
        for name in ["", "  ", ".", "..", "a/b"] {
            #expect(SaveName.resolve(name, contentTypes: [.plainText]) == nil, "\(name)")
        }
    }

    @Test("The type saved as is the one the name names, else the first")
    func typeForName() {
        #expect(SaveName.type(for: "a.json", among: [.plainText, .json]) == .json)
        #expect(SaveName.type(for: "a.md", among: [.json, .plainText]) == .plainText)
        #expect(SaveName.type(for: "a", among: [.json, .plainText]) == .json)
        #expect(SaveName.type(for: "a", among: []) == nil)
    }

    @Test("Several files are named by their suggestions, else Untitled, numbered past the names taken")
    func exportNames() throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        // The folder has beta.txt; a/b is no file's name; REPORT.txt is
        // report.txt to a Mac's disk; with no type, Untitled has no extension.
        let suggested = ["report", nil, nil, "beta.txt", "REPORT.txt", "a/b", nil]
        let types: [[UTType]] = [[.plainText], [.plainText], [.json], [.plainText], [.plainText], [.plainText], []]
        let names = ExportNames.names(suggested, contentTypes: types, in: fixture.root)
        #expect(
            names == [
                "report.txt", "Untitled.txt", "Untitled.json", "beta 2.txt", "REPORT 2.txt", "Untitled 2.txt",
                "Untitled",
            ] as [String])
    }

    @Test("A link that leads nowhere takes its name from several files saved, as a file does")
    func exportNamesPassDanglingLinks() throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        try FileManager.default.createSymbolicLink(
            atPath: fixture.url("report.txt").path, withDestinationPath: fixture.url("nowhere").path)
        #expect(ExportNames.names(["report"], contentTypes: [[.plainText]], in: fixture.root) == ["report 2.txt"] as [String])
    }
}

/// A save panel, driven through the whole input chain.
@MainActor
@Suite("Save panel", .serialized)
struct SavePanelTests {
    /// `fileExists(atPath:)` follows a link, so a save over a link that leads
    /// nowhere chose it without asking, and the app then replaced the link,
    /// or wrote through it, where it meant to make a file of its own.
    @Test("Saving under the name of a link that leads nowhere asks first, as over a file")
    func danglingLinkAsks() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        try FileManager.default.createSymbolicLink(
            atPath: fixture.url("dangling.txt").path, withDestinationPath: fixture.url("nowhere").path)
        let caller = FilePanelCaller()
        let driver = FilePanelDriver {
            FilePanelPresenter(
                content: Text("Page"), isPresented: caller.binding,
                request: {
                    FilePanelRequest(
                        purpose: .save(contentTypes: [.plainText]), rule: FileChoiceRule(), title: "Save",
                        confirmationLabel: "Save", defaultFilename: "dangling.txt", startDirectory: fixture.root,
                        homeDirectory: fixture.root)
                },
                onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() })
        }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        let asking = driver.screen()
        #expect(asking.contains("“dangling.txt” already exists"), "\(asking)")
        #expect(caller.heard.isEmpty)
    }
}

#if canImport(CoreTransferable)
    import CoreTransferable

    /// A note that exports as plain text and suggests its own name.
    struct ExportedNote: Transferable {
        var text: String

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .plainText) { note in Data(note.text.utf8) }
                .suggestedFileName("note.txt")
        }
    }

    /// A note that exports as plain text and suggests no name.
    struct UnnamedNote: Transferable {
        var text: String

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .plainText) { note in Data(note.text.utf8) }
        }
    }

    /// Serialized for the reason ``FileImporterPanelTests`` is.
    @MainActor
    @Suite("File exporter", .serialized)
    struct FileExporterTests {
        private func exporter(
            _ fixture: FilePanelFixture, caller: FileExporterCaller, item: ExportedNote? = ExportedNote(text: "hello"),
            defaultFilename: String? = nil
        ) -> some View {
            Text("Page")
                .fileExporter(
                    isPresented: caller.binding, item: item, defaultFilename: defaultFilename,
                    onCompletion: { caller.completed($0) }, onCancellation: { caller.cancelled() }
                )
                .fileDialogDefaultDirectory(fixture.root)
        }

        private func contents(_ url: URL) -> String? {
            utf8Contents(at: url)
        }

        @Test("The name field offers the item's suggested name; Return saves it there")
        func savesSuggestedName() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller) }
            let shown = await driver.waitFor("notes.md")
            #expect(shown.contains("Save As:"))
            #expect(shown.contains("note.txt"))
            driver.press(.enter)
            await settle { !caller.heard.isEmpty }
            #expect(caller.heard == ["completed (presented: false)"] as [String])
            #expect(caller.saved.map(\.path) == [fixture.url("note.txt").path] as [String])
            #expect(contents(fixture.url("note.txt")) == "hello")
        }

        @Test("An item that suggests no name is offered Untitled, as a document is")
        func unnamedItemOffersUntitled() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver {
                Text("Page")
                    .fileExporter(
                        isPresented: caller.binding, item: UnnamedNote(text: "unnamed"),
                        onCompletion: { caller.completed($0) }
                    )
                    .fileDialogDefaultDirectory(fixture.root)
            }
            let shown = await driver.waitFor("notes.md")
            #expect(shown.contains("Untitled"), "\(shown)")
            driver.press(.enter)
            await settle(until: { !caller.heard.isEmpty }, timeout: .seconds(10))
            #expect(caller.saved.map(\.path) == [fixture.url("Untitled.txt").path] as [String])
            #expect(contents(fixture.url("Untitled.txt")) == "unnamed")
        }

        @Test("A default name without the type's extension is given it")
        func defaultNameGetsExtension() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller, defaultFilename: "greeting") }
            await driver.waitFor("notes.md")
            driver.press(.enter)
            await settle { !caller.heard.isEmpty }
            #expect(caller.saved.map(\.path) == [fixture.url("greeting.txt").path] as [String])
        }

        @Test("Saving over a file asks first; Replace replaces it")
        func replaceAsks() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller, defaultFilename: "beta.txt") }
            await driver.waitFor("notes.md")
            driver.press(.enter)
            let asking = driver.screen()
            #expect(asking.contains("“beta.txt” already exists"), "\(asking)")
            #expect(caller.heard.isEmpty)
            // The alert's buttons: Cancel, then Replace.
            driver.press(.tab)
            driver.press(.enter)
            await settle { !caller.heard.isEmpty }
            #expect(caller.saved.map(\.path) == [fixture.url("beta.txt").path] as [String])
            #expect(contents(fixture.url("beta.txt")) == "hello")
        }

        @Test("Cancelling the replace keeps the panel and the file")
        func replaceCancelled() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller, defaultFilename: "beta.txt") }
            await driver.waitFor("notes.md")
            driver.press(.enter)
            driver.press(.escape)
            let shown = driver.screen()
            #expect(!shown.contains("already exists"))
            #expect(shown.contains("notes.md"), "the panel is still up")
            #expect(caller.heard.isEmpty)
            #expect(contents(fixture.url("beta.txt")) == "beta")
        }

        @Test("Return on a file of the type puts its name in the field")
        func fileNameFromRow() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller) }
            await driver.waitFor("notes.md")
            // Past the path control, the view switcher and the Preview button
            // to the table, then Alpha/, linked/, beta.txt.
            driver.press(.tab, times: 4)
            driver.press(.down, times: 2)
            driver.press(.enter)
            #expect(caller.heard.isEmpty, "a file is a name, not a save")
            // The focus is back in the field: Return saves, and asks to replace.
            driver.press(.enter)
            #expect(driver.screen().contains("“beta.txt” already exists"))
        }

        @Test("The name field's label is the app's")
        func filenameLabel() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller).fileExporterFilenameLabel("Export As:") }
            let shown = await driver.waitFor("notes.md")
            #expect(shown.contains("Export As:"))
            #expect(!shown.contains("Save As:"))
        }

        @Test("With no item, the panel is not presented")
        func noItem() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let driver = FilePanelDriver { exporter(fixture, caller: caller, item: nil) }
            #expect(!driver.screen().contains("Save"))
        }

        @Test("Several items are saved into the folder chosen, each under its own name")
        func savesSeveral() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let caller = FileExporterCaller()
            let notes = [UnnamedNote(text: "one"), UnnamedNote(text: "two")]
            let driver = FilePanelDriver {
                Text("Page")
                    .fileExporter(
                        isPresented: caller.binding, items: notes, onCompletion: { caller.completedAll($0) })
                    .fileDialogDefaultDirectory(fixture.root)
            }
            await driver.waitFor("notes.md")
            // Into Alpha, then Save (past the switch and Cancel).
            driver.press(.enter)
            await driver.waitFor("inner.txt")
            driver.press(.tab, times: 4)
            driver.press(.enter)
            await settle { !caller.heard.isEmpty }
            #expect(caller.saved.map(\.lastPathComponent) == ["Untitled.txt", "Untitled 2.txt"] as [String])
            #expect(contents(fixture.url("Alpha/Untitled 2.txt")) == "two")
        }
    }
#endif
