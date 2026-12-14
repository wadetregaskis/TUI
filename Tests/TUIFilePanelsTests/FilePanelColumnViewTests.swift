//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelColumnViewTests.swift
//
//  A file panel's column view and the switch between it and the list view:
//  a column per folder on the way, the keys that go along them, and the view
//  kept in the app's storage.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFilePanelImages
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

/// Serialized for the reason ``FileImporterPanelTests`` is.
@MainActor
@Suite("File panel column view", .serialized)
struct FilePanelColumnViewTests {
    /// A panel opening on `start`, its home `fixture`'s root, its view mode
    /// kept in `store`; to save where `saves`.
    private func panel(
        _ fixture: FilePanelFixture, caller: FilePanelCaller, store: MockStorageBackend, start: URL? = nil,
        id: String? = nil, saves: Bool = false
    ) -> some View {
        let presenter = FilePanelPresenter(
            content: Text("Page"), isPresented: caller.binding,
            request: {
                FilePanelRequest(
                    purpose: saves ? .save(contentTypes: [.plainText]) : .open(allowsMultipleSelection: false),
                    rule: FileChoiceRule(), title: "Open",
                    confirmationLabel: "Open", startDirectory: start ?? fixture.root, homeDirectory: fixture.root)
            },
            onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() })
        return Group {
            if let id {
                presenter.fileDialogCustomizationID(id)
            } else {
                presenter
            }
        }
        .defaultAppStorage(store)
    }

    /// A store that keeps the column view.
    ///
    /// Made once a test, before the driver, never in its view builder: a store made
    /// there is a new one at every body, which changes the environment at the root on
    /// every walk and drops the whole render cache (`defaultAppStorage(_:)` asks for "a
    /// store that lives as long as the view does").
    private func columnsStore() -> MockStorageBackend {
        let store = MockStorageBackend()
        store.setValue(FilePanelViewMode.columns.rawValue, forKey: FilePanelViewMode.storageKey(for: nil))
        return store
    }

    @Test("A column for each folder on the way, the folder on the way selected in each")
    func columnsOnTheWay() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store, start: fixture.url("Alpha")) }
        // Each column is read on its own.
        await driver.waitFor("notes.md")
        let shown = await driver.waitFor("inner.txt")
        // ~'s items, then Alpha's, side by side on one row.
        let row = try #require(shown.split(separator: "\n").first { $0.contains("inner.txt") })
        #expect(row.contains("Alpha/"), "\(shown)")
        let alpha = try #require(row.range(of: "Alpha/"))
        let inner = try #require(row.range(of: "inner.txt"))
        #expect(alpha.lowerBound < inner.lowerBound)
        // No table header: Finder's columns have none.
        #expect(!shown.contains("Date Modified"))
    }

    @Test("On a wide terminal a file panel widens past 96 columns so Columns mode fits three folders alongside the preview")
    func wideTerminalFitsThreeColumnsAndPreview() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let nested = fixture.url("Alpha/Sub")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("deep file".utf8).write(to: nested.appendingPathComponent("deep.txt"))
        let caller = FilePanelCaller()
        let store = columnsStore()
        store.setValue(
            FilePanelPreviewVisibility.shown.rawValue, forKey: FilePanelPreviewVisibility.storageKey(for: nil))
        let driver = FilePanelDriver(width: 150, height: 34) {
            panel(fixture, caller: caller, store: store, start: nested)
        }
        await driver.waitFor("notes.md")
        await driver.waitFor("inner.txt")
        await driver.waitFor("deep.txt")
        // Select `deep.txt` so the preview column opens beside the three folder columns (~, Alpha, Sub).
        driver.press(.space)
        var withPreview = ""
        await settle {
            withPreview = driver.screen()
            return withPreview.contains("deep file")
        }
        #expect(
            withPreview.contains("notes.md") && withPreview.contains("inner.txt")
                && withPreview.contains("deep.txt") && withPreview.contains("deep file"),
            "all three folder columns and the preview should fit simultaneously on a 150-column terminal:\n\(withPreview)")
    }

    @Test("Return opens a folder as a new column; ← goes back, its column's cursor where it was, the way back down kept")
    func returnAndLeft() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("notes.md")
        // Alpha/ is the first row: Return opens it as a column, and the keys
        // follow into it — Return there chooses inner.txt.
        driver.press(.enter)
        await driver.waitFor("~ │ Alpha")
        await driver.waitFor("inner.txt")
        driver.press(.left)
        // Back in ~, Alpha/ selected in its column: Alpha's column still shows
        // beside it, as Finder's does.
        await settle { !driver.screen().contains("~ │ Alpha") }
        #expect(driver.screen().contains("inner.txt"), "\(driver.screen())")
        // Its cursor still on Alpha/: Return opens it again, and the keys
        // follow into the column that showed already.
        driver.press(.enter)
        await driver.waitFor("~ │ Alpha")
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
    }

    @Test("→ opens the folder under the cursor, and on a file stays in the columns")
    func rightOpensFolder() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("notes.md")
        driver.press(.right)
        await driver.waitFor("~ │ Alpha")
        await driver.waitFor("inner.txt")
        // On inner.txt, → goes nowhere, and the keys stay in Alpha's column:
        // Return chooses it.
        driver.press(.right)
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
    }

    /// The owner, 2026-10-28: going to `~` from folders down took the columns
    /// down to one.
    @Test("Going up to ~ keeps the columns of the way back down, until another row is chosen there")
    func upKeepsTheWay() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let deep = fixture.url("Alpha/Deep")
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: deep.appendingPathComponent("leaf.txt").path, contents: nil)
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store, start: deep) }
        // Each column read — ~'s too, or going up shows ~ "Loading…" until
        // it is, with no row for the folder come from to be selected in.
        await driver.waitFor("leaf.txt")
        await driver.waitFor("inner.txt")
        await driver.waitFor("notes.md")
        driver.press(.character("~"))
        // At ~, its rows listed and the folder come from selected among them,
        // so the way back down shows beside it — and ~'s column, which has
        // the keys, has its cursor on Alpha/ for the presses below.
        await settle {
            let screen = driver.screen()
            return !screen.contains("~ │ Alpha") && screen.contains("leaf.txt") && screen.contains("inner.txt")
        }
        let shown = driver.screen()
        #expect(shown.contains("leaf.txt") && shown.contains("inner.txt"), "\(shown)")
        // beta.txt chosen in ~'s column — past Alpha/ and linked/ — and the
        // way goes: its preview takes the columns' place.
        driver.press(.down, times: 2)
        driver.press(.space)
        await settle { !driver.screen().contains("leaf.txt") }
        #expect(!driver.screen().contains("inner.txt"))
    }

    /// New Folder reads the panel's folders again: the column of a folder
    /// above, whose task had no reason to run again, drew "Loading…" for good.
    @Test("After New Folder, the columns of the folders above are read again")
    func newFolderRereadsTheColumnsAbove() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver {
            panel(fixture, caller: caller, store: store, start: fixture.url("Alpha"), saves: true)
        }
        await driver.waitFor("notes.md")
        await driver.waitFor("inner.txt")
        #expect(driver.click("New Folder"))
        await driver.waitFor("Name of new folder")
        #expect(driver.click("Create"))
        await settle { FileManager.default.fileExists(atPath: fixture.url("Alpha/untitled folder").path) }
        // Both columns are read again, each in its own time, so the wait is for
        // both: a wait on "notes.md" (~'s) ended before Alpha's column had been
        // read (Linux, Swift 6.4, CI run 100), and one on "inner.txt" (Alpha's)
        // before ~'s had (a loaded gate, 2026-11-09: ~'s column "Loading…").
        // The bug this guards leaves a column "Loading…" for good, which still
        // times out here.
        await settle(
            until: {
                let screen = driver.screen()
                return screen.contains("notes.md") && screen.contains("inner.txt")
            }, timeout: .seconds(30))
        let shown = driver.screen()
        #expect(shown.contains("notes.md") && shown.contains("inner.txt"), "\(shown)")
    }

    /// A folder that cannot be read — gone since it was listed here, as an
    /// unreadable one would be, on any machine and as root — was a column
    /// saying "This folder is empty.", and opened, the folder shown said so too.
    @Test("A folder's column that cannot be read says why, and opened, it still does")
    func unreadableColumn() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let gone = fixture.url("Gone")
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("Gone/")
        try FileManager.default.removeItem(at: gone)
        // Rows: Alpha/, Gone/, …: Space selects Gone, which shows its column.
        driver.press(.down)
        driver.press(.space)
        let peeked = await driver.waitFor("can’t be opened")
        #expect(!peeked.contains("This folder is empty."), "\(peeked)")
        driver.press(.enter)
        await driver.waitFor("~ │ Gone")
        let opened = await driver.waitFor("can’t be opened")
        #expect(!opened.contains("This folder is empty."), "\(opened)")
    }

    #if !canImport(WASILibc) && !os(Windows)  // No mkfifo: wasip1 has no second thread to be its writer, and Windows no named pipe in the file system.
        /// On Linux a file's type is its extension's, so a named pipe called
        /// `x.log` is "text"; opened for its excerpt, it waited for a writer for
        /// good, holding a thread of the cooperative pool.
        @Test("A named pipe of a text file's type is not read for an excerpt")
        func pipeIsNotRead() async throws {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            let pipe = fixture.url("pipe.log")
            try unsafe #require(mkfifo(pipe.path, 0o600) == 0)
            let entry = FileEntry(
                url: pipe, name: "pipe.log", isFolder: false, isHidden: false, isSymbolicLink: false,
                contentType: .plainText, size: nil, modified: nil, sizeText: "", modifiedText: "", kind: "",
                isChoosable: true)
            // A writer comes along, should a reader be waiting, and writes a
            // line: a test that opens the pipe fails rather than hangs. Its open
            // blocks until there is a reader — on a thread of its own, not the
            // pool's — which is waiting for exactly that, where it polled every
            // 100 ms.
            let writerDone = Lock(initialState: false)
            Thread.detachNewThread {
                let descriptor = unsafe open(pipe.path, O_WRONLY)
                if descriptor >= 0 {
                    _ = "piped\n".withCString { unsafe write(descriptor, $0, 6) }
                    close(descriptor)
                }
                writerDone.withLock { $0 = true }
            }
            #expect(await FilePanelPreview.excerpt(of: entry) == nil)
            // No reader came, so the writer still waits: be its reader, and hold
            // the read end until it has written, so its write has somewhere to go.
            let reader = unsafe open(pipe.path, O_RDONLY | O_NONBLOCK)
            await settle { writerDone.withLock { $0 } }
            if reader >= 0 { close(reader) }
        }
    #endif

    @Test("UTF-8 text files without a declared text UTType are previewed, while binary files are not")
    func untypedTextFilesAndBinaryFiles() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        try Data("{\n  \"pins\" : []\n}\n".utf8).write(to: fixture.url("Package.resolved"))
        try Data("* text=auto\n".utf8).write(to: fixture.url(".gitattributes"))
        try Data("{\n  \"version\" : 1\n}\n".utf8).write(to: fixture.url(".swift-format"))
        try Data([0xCF, 0xFA, 0xED, 0xFE, 0x00, 0x01, 0x02, 0x03]).write(to: fixture.url("blob.bin"))
        try Data("header\0binary".utf8).write(to: fixture.url("raw-binary"))
        let listed = try DirectoryListing.read(fixture.root, rule: FileChoiceRule()).get()
        let byName = Dictionary(uniqueKeysWithValues: listed.map { ($0.name, $0) })

        let resolved = try #require(byName["Package.resolved"])
        let gitattributes = try #require(byName[".gitattributes"])
        let swiftFormat = try #require(byName[".swift-format"])
        let blob = try #require(byName["blob.bin"])
        let rawBinary = try #require(byName["raw-binary"])
        let pdf = try #require(byName["gamma.pdf"])

        #expect(await FilePanelPreview.excerpt(of: resolved)?.text.contains("\"pins\"") == true)
        #expect(await FilePanelPreview.excerpt(of: gitattributes)?.text.contains("* text=auto") == true)
        #expect(await FilePanelPreview.excerpt(of: swiftFormat)?.text.contains("\"version\"") == true)
        #expect(await FilePanelPreview.excerpt(of: blob) == nil)
        #expect(await FilePanelPreview.excerpt(of: rawBinary) == nil)
        #expect(await FilePanelPreview.excerpt(of: pdf) == nil)
    }

    /// How many times `text` shows on `screen`.
    private func count(_ text: String, in screen: String) -> Int {
        screen.components(separatedBy: text).count - 1
    }

    /// Selects beta.txt — ↓ moves the cursor to it, past Alpha/ and linked/,
    /// and Space selects it — and returns the screen once it is previewed,
    /// its name shown twice, in its column and in the preview's.
    private func previewingBeta(with driver: FilePanelDriver<some View>) async -> String {
        await driver.waitFor("notes.md")
        driver.press(.down, times: 2)
        driver.press(.space)
        await settle { count("beta.txt", in: driver.screen()) >= 2 }
        return driver.screen()
    }

    @Test("A file selected is previewed in a column after its folder's: its opening lines, then its name")
    func previewColumn() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        var shown = await previewingBeta(with: driver)
        await settle {
            shown = driver.screen()
            return shown.split(separator: "\n").contains { $0.hasSuffix("│ beta") || $0.contains("│ beta ") }
        }
        #expect(count("beta.txt", in: shown) == 2, "\(shown)")
        // The excerpt, `beta`, on a line of its own in the preview column.
        let rows = shown.split(separator: "\n").map(String.init)
        let name = try #require(rows.firstIndex { count("beta.txt", in: $0) == 1 && $0.contains("│ beta.txt") })
        let excerpt = try #require(rows.firstIndex { $0.contains("│ beta ") || $0.hasSuffix("│ beta") })
        #expect(excerpt < name, "the excerpt is above the name: \(shown)")
    }

    @Test("An app's preview takes the excerpt's place")
    func appPreview() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver {
            panel(fixture, caller: caller, store: store)
                .fileDialogPreview { url, _ in url.lastPathComponent == "beta.txt" ? Text("PREVIEWED") : nil }
        }
        _ = await previewingBeta(with: driver)
        await driver.waitFor("PREVIEWED")
    }

    /// An 8 × 8 red PNG.
    private static let redPicture = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEklEQVR4nGP4z8CAFWEXHbQSACj/P8Fu7N9hAAAAAElFTkSuQmCC")!

    @Test("fileDialogPicturePreviews() previews a picture, and leaves a text file its excerpt")
    func picturePreviews() async throws {
        try await ColorDepth.withCurrent(.truecolor) {
            let fixture = try FilePanelFixture()
            defer { fixture.remove() }
            try Self.redPicture.write(to: fixture.url("picture.png"))
            let caller = FilePanelCaller()
            let store = columnsStore()
            let driver = FilePanelDriver {
                panel(fixture, caller: caller, store: store).fileDialogPicturePreviews()
            }
            // A text file keeps TUI's own preview.
            _ = await previewingBeta(with: driver)
            await settle {
                driver.screen().split(separator: "\n").contains { $0.hasSuffix("│ beta") || $0.contains("│ beta ") }
            }
            // ↓ past gamma.pdf and notes.md to picture.png, and Space selects it.
            driver.press(.down, times: 3)
            driver.press(.space)
            await settle { count("picture.png", in: driver.screen()) >= 2 }
            let shown = driver.screen()
            let rows = shown.split(separator: "\n").map(String.init)
            let name = try #require(
                rows.firstIndex { $0.contains("│ picture.png") && count("picture.png", in: $0) == 1 })
            // Above the name, the picture drawn in cells, in its red: a test
            // terminal has no graphics, and a picture all one colour is drawn as
            // cells of that colour, so the stripped screen shows nothing there.
            await settle {
                driver.styledRows()[..<name].contains { $0.contains("2;255;0;0m") }
            }
            let styled = driver.styledRows()
            let red = styled[..<name].contains { $0.contains("2;255;0;0m") }
            #expect(red, "\(shown)")
            #expect(FileDialogPicturePreviews.isPicture(.png) && !FileDialogPicturePreviews.isPicture(.plainText))
        }
    }

    @Test("A click on a folder in an earlier column goes to it")
    func clickInEarlierColumn() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store, start: fixture.url("Alpha")) }
        await driver.waitFor("inner.txt")
        // The column before is read on its own, after the folder shown.
        await driver.waitFor("linked/")
        // linked/ leads to Alpha too: its column lists inner.txt, under the link.
        #expect(driver.click("linked/"))
        await driver.waitFor("~ │ linked")
        #expect(caller.heard.isEmpty)
    }

    @Test("A column shows the folder on the way, however far down its folder it is")
    func columnRevealsTheFolderOnTheWay() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        // Sixty folders before the folder on the way, by name, more rows than
        // a column shows.
        for index in 0..<60 {
            try FileManager.default.createDirectory(at: fixture.url("a\(index)"), withIntermediateDirectories: true)
        }
        let deep = fixture.url("zz")
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: deep.appendingPathComponent("leaf.txt").path, contents: nil)
        let caller = FilePanelCaller()
        // The panel shows ~ and zz; ~'s column has scrolled to zz/.
        let store = columnsStore()
        let driver = FilePanelDriver(height: 20) {
            panel(fixture, caller: caller, store: store, start: deep)
        }
        await driver.waitFor("leaf.txt")
        let shown = await driver.waitFor("zz/")
        #expect(shown.contains("zz/"), "\(shown)")
    }

    /// The column of a folder of 5,000 folders, the one on the way the last
    /// by name: its row was found by standardizing each row's URL until it
    /// matched, for each row drawn (the selection's getter) and once more to
    /// scroll to it, some 6 µs each (release).
    @Test("A column finds the folder on the way without standardizing a URL per row")
    func columnFindsTheFolderOnTheWayCheaply() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        for index in 0..<5000 {
            try FileManager.default.createDirectory(
                at: fixture.url("a\(index)"), withIntermediateDirectories: false)
        }
        let deep = fixture.url("zz")
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        for name in ["leaf.txt", "other.txt"] {
            _ = FileManager.default.createFile(atPath: deep.appendingPathComponent(name).path, contents: nil)
        }
        let caller = FilePanelCaller()
        let store = columnsStore()
        let driver = FilePanelDriver {
            panel(fixture, caller: caller, store: store, start: deep)
        }
        await driver.waitFor("leaf.txt")
        await driver.waitFor("zz/")
        let count = StandardizationCount()
        FolderPath.$standardizing.withValue(TaskLocalReporter { count.add() }) {
            // A frame of the folder shown: its cursor moved one row.
            driver.press(.down)
        }
        // A handful for the columns' paths; it was 5,000 for each row of
        // ~'s column drawn, and as many again.
        #expect(count.value < 500, "\(count.value) standardizations in one frame")
    }

    @Test("The switcher changes the view, and the app's storage keeps it")
    func switcherIsKept() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let store = MockStorageBackend()
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store) }
        let list = await driver.waitFor("notes.md")
        #expect(list.contains("Date Modified"), "the list view by default: \(list)")
        #expect(driver.click("Columns"))
        await settle { !driver.screen().contains("Date Modified") }
        #expect(store.entry(forKey: FilePanelViewMode.storageKey(for: nil), as: String.self).value == "columns")
        // Presented again, it opens in the column view.
        driver.press(.escape)
        caller.isPresented = true
        let again = await driver.waitFor("notes.md")
        #expect(!again.contains("Date Modified"), "\(again)")
    }

    @Test("A customization ID keeps a view of its own")
    func viewKeptPerID() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        // The app's panels use the column view; this one, the list view.
        let store = columnsStore()
        store.setValue(FilePanelViewMode.list.rawValue, forKey: FilePanelViewMode.storageKey(for: "notes"))
        let driver = FilePanelDriver { panel(fixture, caller: caller, store: store, id: "notes") }
        let shown = await driver.waitFor("notes.md")
        #expect(shown.contains("Date Modified"), "\(shown)")
        #expect(FilePanelViewMode.storageKey(for: "notes") == "TUIFilePanels.notes.viewMode")
    }
}

/// How many URLs a frame standardized (`FolderPath.standardizing`).
private final class StandardizationCount: Sendable {
    private let count = Atomic<Int>(0)

    /// The standardizations counted.
    var value: Int { count.load(ordering: .relaxed) }

    /// Counts one.
    func add() {
        count.wrappingAdd(1, ordering: .relaxed)
    }
}
