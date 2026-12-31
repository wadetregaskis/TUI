//  🖥️ TUI — A Terminal UI framework for Swift
//  FileBrowserReadCancellationTests.swift
//
//  Verifies FileBrowser cancels in-flight folder reads on navigation and
//  forgetFolders(), and that a cancelled read keeps nothing.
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
        browser.inFlightReads[subB.path] = FileBrowser.InFlightRead(
            generation: browser.generation, number: browser.folderReadsBegun, read: slowTask)
        browser.keepFolders(onTheWayTo: subA)
        #expect(browser.inFlightReads[subB.path] == nil)
        #expect(slowTask.isCancelled)

        let slowTask2 = Task<Void, Never> {
            let (stream, _) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
        }
        browser.inFlightReads[subA.path] = FileBrowser.InFlightRead(
            generation: browser.generation, number: browser.folderReadsBegun, read: slowTask2)
        browser.forgetFolders()
        #expect(browser.inFlightReads.isEmpty)
        #expect(slowTask2.isCancelled)
    }

    /// A folder of `count` empty files, beside the fixture's own.
    private func folder(of count: Int, in fixture: FilePanelFixture) throws -> URL {
        let many = fixture.url("Many")
        try FileManager.default.createDirectory(at: many, withIntermediateDirectories: false)
        for index in 0..<count {
            _ = FileManager.default.createFile(atPath: many.appendingPathComponent("item\(index).txt").path, contents: nil)
        }
        return many
    }

    /// Begins reading `folder` synchronously on the main actor, returning the
    /// in-flight read task once made and recorded in `inFlightReads` (before it
    /// has run, avoiding any polling race against fast folder enumeration).
    private func beginRead(of folder: URL, in browser: FileBrowser) throws -> Task<Void, Never> {
        let path = folder.standardizedFileURL.path
        let read = try #require(
            browser.beginLoadingFolder(folder),
            "beginLoadingFolder returned nil for \(path)"
        )
        #expect(browser.inFlightReads[path] != nil)
        return read
    }

    /// A read stops every few hundred items once cancelled, and gives what it
    /// has. Kept, those few hundred stood for the whole folder, which was
    /// never read again.
    @Test("A folder read cancelled part-way keeps nothing, and is read whole when asked for again")
    func cancelledReadKeepsNothing() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let many = try folder(of: 1_000, in: fixture)
        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        await browser.refresh()
        let path = many.standardizedFileURL.path

        let read = try beginRead(of: many, in: browser)
        // Going into Alpha keeps only the folders on the way there.
        browser.keepFolders(onTheWayTo: fixture.url("Alpha"))
        await read.value
        #expect(browser.cachedFolderBacking[path] == nil)

        await browser.loadFolder(many)
        #expect(browser.cachedFolderBacking[path]?.entries.count == 1_000)
    }

    /// Cancelled, and the folder asked for again in the same generation: the
    /// cancelled read, finishing, cleared the new read's entry and its
    /// loading timer.
    @Test("A cancelled folder read leaves a newer read of the folder alone")
    func cancelledReadLeavesNewerRead() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let browser = FileBrowser(directory: fixture.root, rule: FileChoiceRule())
        await browser.refresh()
        let beta = fixture.url("Beta")
        try FileManager.default.createDirectory(at: beta, withIntermediateDirectories: false)
        let path = beta.standardizedFileURL.path

        let read = try beginRead(of: beta, in: browser)
        browser.keepFolders(onTheWayTo: fixture.url("Alpha"))
        // The newer read, standing in for a second ask: one that never ends.
        let newer = Task<Void, Never> {
            let (stream, _) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
        }
        let newerTimer = Task<Void, Never> {
            let (stream, _) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
        }
        let number = browser.folderReadsBegun
        browser.folderReadsBegun &+= 1
        browser.inFlightReads[path] = FileBrowser.InFlightRead(
            generation: browser.generation, number: number, read: newer, timer: newerTimer)
        await read.value
        #expect(browser.inFlightReads[path]?.number == number)
        #expect(!newerTimer.isCancelled)
        browser.forgetFolders()
    }
}
