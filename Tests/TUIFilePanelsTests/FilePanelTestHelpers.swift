//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelTestHelpers.swift
//
//  Shared test helpers for TUIFilePanelsTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

/// Reads the UTF-8 string contents of `url`, or `nil` if unreadable.
func utf8Contents(at url: URL) -> String? {
    (try? Data(contentsOf: url)).flatMap { String(bytes: $0, encoding: .utf8) }
}

/// Builds a standard single-selection open ``FilePanelPresenter`` rooted at
/// `fixture.root`, backed by `store`.
@MainActor
func makeOpenFilePanel(
    _ fixture: FilePanelFixture, caller: FilePanelCaller, store: MockStorageBackend
) -> some View {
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
