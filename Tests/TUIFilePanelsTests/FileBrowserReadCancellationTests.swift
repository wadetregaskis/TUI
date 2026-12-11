//  🖥️ TUI — A Terminal UI framework for Swift
//  FileBrowserReadCancellationTests.swift
//
//  Verifies FileBrowser cancels in-flight folder reads on navigation and
//  forgetFolders().
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@MainActor
@Suite("FileBrowser read cancellation", .serialized)
struct FileBrowserReadCancellationTests {
    @Test("FileBrowser forgetFolders and keepFolders cancel in-flight folder reads")
    func cancellingInFlightFolderReads() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let subA = fixture.url("Alpha")
        let subB = fixture.url("Beta")
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)

        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        let slowTask = Task<Void, Never> {
            let (stream, _) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
        }
        browser.foldersReading[subB.path] = (browser.generation, slowTask)
        browser.keepFolders(onTheWayTo: subA)
        #expect(browser.foldersReading[subB.path] == nil)
        #expect(slowTask.isCancelled)

        let slowTask2 = Task<Void, Never> {
            let (stream, _) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
        }
        browser.foldersReading[subA.path] = (browser.generation, slowTask2)
        browser.forgetFolders()
        #expect(browser.foldersReading.isEmpty)
        #expect(slowTask2.isCancelled)
    }
}
