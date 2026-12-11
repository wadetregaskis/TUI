//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelLiveLocaleAndExportTests.swift
//
//  Verifies live locale updates on an open FilePanelPresenter and
//  subtree-localized Untitled names for multi-file export.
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
@Observable
private final class PresenterLocaleState {
    var locale = Locale(identifier: "en")
}

@MainActor
@Suite("FilePanel live locale and export names", .serialized)
struct FilePanelLiveLocaleAndExportTests {
    @Test("Live locale changes update FilePanelPresenter title and confirmation label while presented")
    func liveLocaleChangeUpdatesPresentedPanel() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let state = PresenterLocaleState()
        let driver = FilePanelDriver(width: 100, height: 24) {
            FilePanelPresenter(
                content: Text("Page"), isPresented: .constant(true),
                request: {
                    FilePanelRequest(
                        purpose: .open(allowsMultipleSelection: false), rule: FileChoiceRule(), title: "Open",
                        defaultTitleKey: LocalizationKey.FilePanel.open.rawValue,
                        confirmationLabel: "Open",
                        defaultConfirmationKey: LocalizationKey.FilePanel.open.rawValue,
                        startDirectory: fixture.root, homeDirectory: fixture.root)
                },
                onChoose: { _ in }, onCancel: {}
            )
            .environment(\.locale, state.locale)
        }
        _ = await driver.waitFor("notes.md")
        state.locale = Locale(identifier: "de")
        let wait: Duration = .milliseconds(50)
        driver.app.advance(by: wait)
        let updated = driver.app.screen.text
        #expect(updated.contains("Öffnen"), "expected German panel chrome after live locale switch:\n\(updated)")
    }

    @Test("Multi-file ExportNames localizes Untitled using subtree stringLanguage")
    func exportNamesFollowStringLanguage() throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let names = ExportNames.names([nil, nil], contentTypes: [[.plainText], [.plainText]], in: fixture.root, language: "de")
        #expect(names == ["Ohne Titel.txt", "Ohne Titel 2.txt"])
    }
}
