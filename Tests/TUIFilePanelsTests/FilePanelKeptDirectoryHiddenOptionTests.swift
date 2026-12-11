//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelKeptDirectoryHiddenOptionTests.swift
//
//  Verifies a persisted customization directory without stored
//  showsHiddenFiles keeps .includeHiddenFiles enabled.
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
@Suite("FilePanel kept directory hidden-files option", .serialized)
struct FilePanelKeptDirectoryHiddenOptionTests {
    @Test("A persisted customization directory without showsHiddenFiles keeps .includeHiddenFiles enabled")
    func keptDirectoryPreservesIncludeHiddenFiles() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let store = MockStorageBackend()
        let keys = FilePanelPresenter<EmptyView>.storageKeys("kept-dir-hidden")
        store.setValue(fixture.root.path, forKey: keys.directory)

        let driver = FilePanelDriver(width: 100, height: 24) {
            Text("Page")
                .fileImporter(isPresented: .constant(true), allowedContentTypes: [.item]) { _ in }
                .fileDialogCustomizationID("kept-dir-hidden")
                .fileDialogBrowserOptions(.includeHiddenFiles)
                .defaultAppStorage(store)
        }
        let shown = await driver.waitFor("notes.md")
        #expect(shown.contains(".hidden"), ".includeHiddenFiles was clobbered:\n\(shown)")
    }
}
