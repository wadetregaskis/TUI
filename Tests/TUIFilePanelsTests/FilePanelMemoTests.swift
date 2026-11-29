//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelMemoTests.swift
//
//  A still file panel is served from the render cache: its path bar and its
//  preview pane are memoized as an app's own views are, so a frame in which
//  nothing changed but the focus's breath draws the path down to the focused
//  table and little else (FILEPANEL-MEMO, 2026-11-29).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

/// Serialized for the reason ``FileImporterPanelTests`` is.
@MainActor
@Suite("File panel memo", .serialized)
struct FilePanelMemoTests {
    private func panel(_ fixture: FilePanelFixture, caller: FilePanelCaller, store: MockStorageBackend) -> some View {
        FilePanelPresenter(
            content: Text("Page"), isPresented: caller.binding,
            request: {
                FilePanelRequest(
                    purpose: .open(allowsMultipleSelection: false), rule: FileChoiceRule(), title: "Open",
                    confirmationLabel: "Open", startDirectory: fixture.root, homeDirectory: fixture.root)
            },
            onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() }
        )
        .defaultAppStorage(store)
    }

    /// The bodies a still frame ran, in the list view with the preview shown
    /// and in the column view: 164 and 166 with every composite of the panel
    /// drawn afresh, 42 and 46 with the path bar and the preview pane served.
    /// The bound sits between, so it says which, not how many to the body.
    @Test("A still panel's path bar and preview are served", arguments: [FilePanelViewMode.list, .columns])
    func stillPanelIsServed(mode: FilePanelViewMode) async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        // Made once, not in the builder: a store made there is a new one at every body.
        let store = MockStorageBackend()
        store.setValue(FilePanelPreviewVisibility.shown.rawValue, forKey: FilePanelPreviewVisibility.storageKey(for: nil))
        store.setValue(mode.rawValue, forKey: FilePanelViewMode.storageKey(for: nil))
        let driver = FilePanelDriver(width: 110, height: 34) { panel(fixture, caller: caller, store: store) }
        await driver.waitFor("notes.md")
        // Settled: the folders' reads and the preview's excerpt have landed.
        for _ in 0..<5 {
            driver.app.advance(by: .milliseconds(50))
            await yieldToSpawnedWork()
        }
        let before = driver.app.renderCache.rowWork
        driver.app.advance(by: .milliseconds(50))
        let still = driver.app.renderCache.rowWork.delta(since: before)
        #expect(still.bodies < 120, "a still frame ran \(still.bodies) bodies")
        #expect(still.served > 0, "a still frame served nothing")
    }
}
