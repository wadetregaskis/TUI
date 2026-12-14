//  🖥️ TUI — A Terminal UI framework for Swift
//  FileImporterPanelTests.swift
//
//  The open panel, driven through the whole input chain: the keys a user
//  presses, and what the caller hears, in SwiftUI's order.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Serialized: each test draws frames until a folder read on another thread
/// shows, and nine of them drawing at once on the main actor took 40 s where
/// each alone takes a fifth of one.
/// What a list row's panel accepts, which a test changes between presentations
/// as an app's model does.
@MainActor
@Observable
private final class ChosenTypes {
    var types: [UTType] = [.pdf]
}

/// A list row presenting a panel for the types it reads in its `body`.
private struct TypedPanelRow: View {
    let fixture: FilePanelFixture
    let caller: FilePanelCaller
    let chosenTypes: ChosenTypes

    var body: some View {
        let types = chosenTypes.types
        return FilePanelPresenter(
            content: Text("Page"), isPresented: caller.binding,
            request: {
                FilePanelRequest(
                    purpose: .open(allowsMultipleSelection: false),
                    rule: FileChoiceRule(allowedContentTypes: types), title: "Open", confirmationLabel: "Open",
                    startDirectory: fixture.root, homeDirectory: fixture.root)
            },
            onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() })
    }
}

@MainActor
@Suite("File importer panel", .serialized)
struct FileImporterPanelTests {
    /// A panel presented over a page, opening on `fixture`'s root, which is
    /// also its home.
    private func panel(
        _ fixture: FilePanelFixture, caller: FilePanelCaller, types: [UTType] = [], multiple: Bool = false
    ) -> some View {
        FilePanelPresenter(
            content: Text("Page"), isPresented: caller.binding,
            request: {
                FilePanelRequest(
                    purpose: .open(allowsMultipleSelection: multiple),
                    rule: FileChoiceRule(allowedContentTypes: types), title: "Open", confirmationLabel: "Open",
                    startDirectory: fixture.root, homeDirectory: fixture.root)
            },
            onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() })
    }

    @Test("The panel lists the folder: folders first, with a slash, hidden files left out")
    func listsTheFolder() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        let shown = await driver.waitFor("notes.md")
        let alpha = try #require(shown.range(of: "Alpha/"))
        let beta = try #require(shown.range(of: "beta.txt"))
        #expect(alpha.lowerBound < beta.lowerBound)
        #expect(shown.contains("linked/"))
        #expect(!shown.contains(".hidden"))
        #expect(shown.contains("~"), "the path bar writes the home folder as ~: \(shown)")
    }

    @Test("Return on a file chooses it, after the binding is cleared")
    func returnChoosesFile() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        // Rows: Alpha/, linked/, beta.txt, …: the cursor starts on the first.
        driver.press(.down, times: 2)
        driver.press(.enter)
        #expect(caller.heard == ["chose (presented: false)"] as [String])
        #expect(caller.chosenPaths == [fixture.url("beta.txt").path] as [String])
    }

    @Test("Return on a folder opens it; Backspace goes back up")
    func returnOpensFolder() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        let inside = await driver.waitFor("inner.txt")
        #expect(inside.contains("~ │ Alpha"))
        #expect(!inside.contains("beta.txt"))
        #expect(caller.heard.isEmpty)
        driver.press(.backspace)
        let back = await driver.waitFor("beta.txt")
        #expect(!back.contains("inner.txt"))
        // The cursor starts at the top of the folder: Return opens Alpha again.
        driver.press(.enter)
        await driver.waitFor("inner.txt")
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
    }

    /// Opened again where the last choice was made, once that folder was gone,
    /// the panel opened on "The folder … can't be opened.", where a folder
    /// kept under a customization ID that is gone is passed over already.
    @Test("Presented again after the last choice's folder has gone, the panel opens where it first did")
    func lastFolderGone() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        await driver.waitFor("inner.txt")
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha/inner.txt").path] as [String])
        try FileManager.default.removeItem(at: fixture.url("Alpha"))
        caller.isPresented = true
        let shown = await driver.waitFor("notes.md")
        #expect(!shown.contains("can’t be opened"), "\(shown)")
    }

    @Test("A click on the enclosing-folder button goes up, and leaves the focus where it was")
    func enclosingFolderButton() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        let inside = await driver.waitFor("inner.txt")
        #expect(inside.contains("\(FilePanelPathBar.enclosingFolderSymbol) ▐ ~ │ Alpha ▌"), "\(inside)")
        #expect(driver.click(FilePanelPathBar.enclosingFolderSymbol))
        let back = await driver.waitFor("beta.txt")
        #expect(!back.contains("inner.txt"))
        #expect(caller.heard.isEmpty)
        // The focus stayed in the folder, which the button never takes:
        // Return opens Alpha.
        driver.press(.enter)
        await driver.waitFor("inner.txt")
    }

    @Test("Escape cancels: the binding is cleared and only the cancellation is heard")
    func escapeCancels() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        driver.press(.escape, times: 2)
        #expect(!caller.isPresented)
        #expect(caller.heard == ["cancelled (presented: false)"] as [String])
        #expect(!driver.screen().contains("notes.md"))
    }

    @Test("Escape cancels the panel, not a page's own Escape item outside it")
    func escapeBeatsPageItem() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        var pageWentBack = false
        // The Example's pages carry "⎋ back" outside everything they present.
        let driver = FilePanelDriver {
            panel(fixture, caller: caller)
                .statusBarItems {
                    StatusBarItem(shortcut: Shortcut.escape, label: "back") { pageWentBack = true }
                }
        }
        await driver.waitFor("notes.md")
        driver.press(.escape)
        #expect(!pageWentBack)
        #expect(caller.heard == ["cancelled (presented: false)"] as [String])
    }

    @Test("A file of a type not allowed cannot be chosen or selected; one of an allowed type is chosen")
    func typesFilterChoices() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, types: [.pdf], multiple: true) }
        await driver.waitFor("notes.md")
        // Alpha/, linked/, then beta.txt: dimmed, but the cursor lands on it.
        // Space does not select it, and Return chooses nothing.
        driver.press(.down, times: 2)
        driver.press(.space)
        driver.press(.enter)
        #expect(caller.heard.isEmpty)
        // gamma.pdf is chosen.
        driver.press(.down)
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("gamma.pdf").path] as [String])
    }

    @Test("Several files are chosen by selecting each with Space")
    func multipleSelection() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, multiple: true) }
        await driver.waitFor("notes.md")
        driver.press(.down, times: 2)
        driver.press(.space)
        driver.press(.down)
        driver.press(.space)
        driver.press(.enter)
        #expect(Set(caller.chosenPaths) == [fixture.url("beta.txt").path, fixture.url("gamma.pdf").path] as Set<String>)
    }

    @Test("A folder type lets the folder shown be chosen with the confirmation button")
    func chooseFolderShown() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, types: [.folder]) }
        await driver.waitFor("notes.md")
        // Tab past the table and the hidden-files switch to Cancel and Open.
        driver.press(.tab, times: 3)
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.root.path] as [String])
    }

    @Test("A link chosen is the item it leads to")
    func linkResolves() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller, types: [.folder]) }
        await driver.waitFor("notes.md")
        // Alpha/, then linked/: select it, then Open (past the switch and Cancel).
        driver.press(.down)
        driver.press(.space)
        driver.press(.tab, times: 3)
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("Alpha").path] as [String])
    }

    @Test("Typing a name's first letters finds it, by the name alone")
    func typeSelect() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        // "g" lands on gamma.pdf, past the folders; Return chooses it.
        driver.press(.character("g"))
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("gamma.pdf").path] as [String])
    }

    /// A table finds a row by any of its cells (owner ruling TABLE-ANYCOL (b),
    /// 2026-12-01); a panel's Size, Date Modified and Kind columns are out of
    /// type select, so that an item is found by its name.
    @Test("Typing finds no item by its kind")
    func typeSelectSkipsKinds() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("PDF")
        // "p" starts gamma.pdf's kind, "PDF document", and no name: the cursor
        // stays off it, so Return does not choose it.
        driver.press(.character("p"))
        driver.press(.enter)
        #expect(!caller.chosenPaths.contains(fixture.url("gamma.pdf").path), "\(driver.screen())")
        #expect(!caller.chosenPaths.contains(fixture.url("beta.txt").path), "\(driver.screen())")
    }

    @Test("The hidden-files switch lists the hidden items, takes them away again, and is remembered across panels")
    func hiddenSwitch() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        // Tab to the switch, Space to turn it on.
        driver.press(.tab)
        driver.press(.space)
        let shown = await driver.waitFor(".hidden")
        #expect(shown.contains(".hidden"))
        #expect(driver.storage.entry(forKey: "TUIFilePanels.showsHiddenFiles", as: Bool.self).value == true)
        // Dismiss and re-present: the next panel remembers the setting.
        driver.press(.escape)
        #expect(caller.heard == ["cancelled (presented: false)"] as [String])
        caller.isPresented = true
        let reopened = await driver.waitFor(".hidden")
        #expect(reopened.contains(".hidden"))
        // Tab to the switch, Space to turn it off again.
        driver.press(.tab)
        driver.press(.space)
        await settle { !driver.screen().contains(".hidden") }
        #expect(!driver.screen().contains(".hidden"))
        #expect(driver.storage.entry(forKey: "TUIFilePanels.showsHiddenFiles", as: Bool.self).value == false)
    }

    @Test("A panel presented again is a new panel, even from a list row, which keeps its rows' state")
    func presentedAgainFromListRow() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        // A `List` keeps the state of everything in its rows, the sheet's
        // content included: a panel whose folder was its own `@State` came
        // back in the folder it was cancelled in.
        let driver = FilePanelDriver {
            List {
                panel(fixture, caller: caller)
            }
        }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        await driver.waitFor("inner.txt")
        driver.press(.escape)
        #expect(caller.heard == ["cancelled (presented: false)"] as [String])
        driver.screen()
        caller.isPresented = true
        let shown = await driver.waitFor("notes.md", timeout: .seconds(10))
        #expect(!shown.contains("inner.txt"), "\(shown)")
    }

    @Test("A panel presented again from a list row takes the types its modifier names now")
    func presentedAgainReadsNewTypes() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let chosenTypes = ChosenTypes()
        let driver = FilePanelDriver {
            List {
                TypedPanelRow(fixture: fixture, caller: caller, chosenTypes: chosenTypes)
            }
        }
        await driver.waitFor("notes.md")
        driver.press(.escape)
        // Plain text now: beta.txt, the third row, is chosen. A frame between,
        // so the row has drawn with the new types before the panel asks it.
        chosenTypes.types = [.plainText]
        driver.screen()
        caller.isPresented = true
        await driver.waitFor("notes.md")
        driver.press(.down, times: 2)
        driver.press(.enter)
        #expect(caller.chosenPaths == [fixture.url("beta.txt").path] as [String])
    }

    @Test("~ goes to the home folder")
    func tildeGoesHome() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        driver.press(.enter)
        await driver.waitFor("inner.txt")
        driver.press(.character("~"))
        let home = await driver.waitFor("beta.txt")
        #expect(!home.contains("inner.txt"))
    }

    @Test("Dragging the bottom-right corner resizes the open dialog")
    func resizeFileImporterPanel() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver(width: 120, height: 40) { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")

        let screenBefore = driver.screen()
        guard screenBefore.contains("╝") else {
            Issue.record("Expected corner grip '╝' on presented sheet")
            return
        }
        let lines = screenBefore.split(separator: "\n", omittingEmptySubsequences: false)
        var cornerX = 0
        var cornerY = 0
        for (y, line) in lines.enumerated() {
            if let col = line.firstIndex(of: "╝") {
                cornerX = line.distance(from: line.startIndex, to: col)
                cornerY = y
                break
            }
        }
        #expect(cornerX > 0 && cornerY > 0)

        // Drag the corner up and left by 10 columns and 5 rows
        driver.app.drag(from: CellPoint(x: cornerX, y: cornerY), to: CellPoint(x: cornerX - 10, y: cornerY - 5))

        let screenAfter = driver.screen()
        let linesAfter = screenAfter.split(separator: "\n", omittingEmptySubsequences: false)
        var newCornerX = 0
        var newCornerY = 0
        for (y, line) in linesAfter.enumerated() {
            if let col = line.firstIndex(of: "╝") {
                newCornerX = line.distance(from: line.startIndex, to: col)
                newCornerY = y
                break
            }
        }
        #expect(newCornerX == cornerX - 10)
        #expect(newCornerY == cornerY - 5)
    }

    @Test("Resized from the keyboard, the panel saves only the axis the user set; Home forgets its size")
    func keyboardResizeSavesAndResets() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver(width: 120, height: 40) { panel(fixture, caller: caller) }
        await driver.waitFor("notes.md")
        for _ in 0..<40 where driver.app.focusedID?.hasPrefix("sheet-resize") != true {
            driver.press(.tab)
        }
        #expect(driver.app.focusedID?.hasPrefix("sheet-resize") == true, "the Resize stop, after the panel's controls")
        let keys = FilePanelRequest.sizeStorageKeys(for: nil, isSave: false)
        func stored(_ key: String) -> Int? { driver.storage.entry(forKey: key, as: Int.self).value }
        driver.press(.left)
        #expect(stored(keys.width) != nil)
        #expect(stored(keys.height) == nil, "the height was never set: it keeps following the terminal")
        driver.press(.up)
        #expect(stored(keys.height) != nil)
        driver.press(.home)
        #expect(stored(keys.width) == nil && stored(keys.height) == nil)
    }

    @Test("A saved size bigger than the terminal is clamped to it on opening and on resizing, and kept")
    func savedSizeIsClampedToTheTerminal() async throws {
        // The size stays in cells (owner, 2026-11-08): it decides how much is
        // visible, and the terminal's size is the only thing that limits it.
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        // Regular size classes: under 24 rows the vertical class is compact,
        // and the panel a full-screen cover, which has no size of its own to
        // clamp (`savedSizeIsKeptUnderACover` below). This is the sheet's.
        let driver = FilePanelDriver(width: 80, height: 24) { panel(fixture, caller: caller).inRegularSizeClasses() }
        let keys = FilePanelRequest.sizeStorageKeys(for: nil, isSave: false)
        driver.storage.setValue(300, forKey: keys.width)
        driver.storage.setValue(100, forKey: keys.height)
        func drawnSize() -> (width: Int, height: Int)? { Self.drawnSize(driver.screen(), corner: "╝") }

        await driver.waitFor("notes.md")
        let opened = try #require(drawnSize(), "the whole panel is on the screen")
        #expect(opened.width <= 80 && opened.height <= 24)

        driver.app.resize(width: 60, height: 20)
        let shrunk = try #require(drawnSize(), "the whole panel is still on the screen")
        #expect(shrunk.width <= 60 && shrunk.height <= 20)

        #expect(driver.storage.entry(forKey: keys.width, as: Int.self).value == 300, "clamping is not saving")
        #expect(driver.storage.entry(forKey: keys.height, as: Int.self).value == 100)
        driver.app.resize(width: 320, height: 110)
        let grown = try #require(drawnSize())
        #expect(grown.width == 300 && grown.height == 100, "the saved size comes back where it fits")
    }

    @Test("In a short terminal the panel covers it, and a saved size comes back in a taller one")
    func savedSizeIsKeptUnderACover() async throws {
        // Under 24 rows the vertical size class is compact, from the terminal's
        // size, and a sheet a full-screen cover, as on an iPhone on its side:
        // the panel takes the whole terminal, with no resize grip, and the size
        // the user gave it waits for a terminal tall enough for a sheet.
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let driver = FilePanelDriver(width: 80, height: 24) { panel(fixture, caller: caller) }
        let keys = FilePanelRequest.sizeStorageKeys(for: nil, isSave: false)
        driver.storage.setValue(300, forKey: keys.width)
        driver.storage.setValue(100, forKey: keys.height)
        await driver.waitFor("notes.md")
        #expect(Self.drawnSize(driver.screen(), corner: "╝") != nil, "a sheet at 80 × 24, with its grip")

        driver.app.resize(width: 60, height: 20)
        let screen = driver.screen()
        #expect(Self.drawnSize(screen, corner: "╝") == nil, "a cover has no resize grip:\n\(screen)")
        let covered = try #require(Self.drawnSize(screen, corner: "╯"), "the cover is on the screen:\n\(screen)")
        #expect(covered.width == 60 && covered.height == 20, "the cover takes the whole terminal:\n\(screen)")
        #expect(driver.storage.entry(forKey: keys.width, as: Int.self).value == 300, "covering is not saving")
        #expect(driver.storage.entry(forKey: keys.height, as: Int.self).value == 100)

        driver.app.resize(width: 320, height: 110)
        let grown = try #require(Self.drawnSize(driver.screen(), corner: "╝"))
        #expect(grown.width == 300 && grown.height == 100, "the saved size comes back in a sheet")
    }

    /// The panel's width and height as drawn in `screen`, from its bottom
    /// corners (the right one `corner`: the resize grip, `╝`, on a sheet, and
    /// a plain `╯` on a cover) and its top-left one, or `nil` where a corner is
    /// off the screen.
    private static func drawnSize(_ screen: String, corner: Character) -> (width: Int, height: Int)? {
        let rows = screen.split(separator: "\n", omittingEmptySubsequences: false).map(Array.init)
        guard let top = rows.firstIndex(where: { $0.contains("╭") }),
            let bottom = rows.lastIndex(where: { $0.contains(corner) }),
            let left = rows[bottom].firstIndex(of: "╰"), let right = rows[bottom].firstIndex(of: corner)
        else { return nil }
        return (right - left + 1, bottom - top + 1)
    }
}
