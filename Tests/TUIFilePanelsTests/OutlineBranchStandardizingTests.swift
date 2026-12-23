//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineBranchStandardizingTests.swift
//
//  Each folder read in a file panel's list attached the outline's branches
//  again, and standardized the URL of every folder listed, twice, to find
//  which had been read.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUIFilePanels
@testable import TUITestSupport

@MainActor
@Suite("Attaching an outline's branches")
struct OutlineBranchStandardizingTests {
    private final class Count: Sendable {
        private let count = Atomic<Int>(0)
        var value: Int { count.load(ordering: .relaxed) }
        func add() { count.wrappingAdd(1, ordering: .relaxed) }
    }

    @Test("Opening one folder doesn't standardize the URL of every other")
    func openingOneFolder() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        for index in 0..<200 {
            try FileManager.default.createDirectory(
                at: fixture.url("a\(index)"), withIntermediateDirectories: false)
        }
        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        await browser.refresh()
        let count = Count()
        await FolderPath.$standardizing.withValue(TaskLocalReporter { count.add() }) {
            await browser.loadFolder(fixture.url("Alpha"))
        }
        #expect(browser.rows.first { $0.name == "Alpha" }?.children?.map(\.name) == ["inner.txt"])
        #expect(count.value < 20, "\(count.value) standardizations to open one folder of 200")
    }

    @Test("A link to a folder opens onto the folder's items")
    func linkedFolder() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        await browser.refresh()
        await browser.loadFolder(fixture.url("linked"))
        #expect(browser.rows.first { $0.name == "linked" }?.children?.map(\.name) == ["inner.txt"])
    }

    @Test("A folder asked for by another spelling finds its branch")
    func anotherSpelling() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        await browser.refresh()
        await browser.loadFolder(fixture.root.appendingPathComponent("linked/../Alpha/."))
        #expect(browser.rows.first { $0.name == "Alpha" }?.children?.map(\.name) == ["inner.txt"])
    }

    #if canImport(Darwin)
        /// Foundation's standardizing takes the `/private` off `/private/tmp`,
        /// so a row there is known by a path other than its own.
        @Test("A folder whose standardized path is not its row's finds its branch")
        func privateFolders() async throws {
            let name = "TUIFilePanels-\(UUID().uuidString)"
            let folder = URL(fileURLWithPath: "/private/tmp/\(name)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let browser = FileBrowser(directory: URL(fileURLWithPath: "/private"), rule: FileChoiceRule())
            await browser.refresh()
            await browser.loadFolder(URL(fileURLWithPath: "/private/tmp"))
            let tmp = browser.rows.first { $0.name == "tmp" }
            #expect(tmp?.children?.contains { $0.name == name } == true, "\(String(describing: tmp?.url))")
        }
    #endif
}
