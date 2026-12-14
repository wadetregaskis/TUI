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
@testable import TUIAppTestSupport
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

    /// The locale changed while the panel was open replaced the browser's
    /// whole rule with the request's, which forgot the type pop-up's choice,
    /// and read nothing again, so the rows kept the old locale's dates.
    @Test("A live locale change writes the rows' dates anew and keeps the type pop-up's choice")
    func liveLocaleChangeKeepsTypeChoice() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let state = PresenterLocaleState()
        state.locale = Locale(identifier: "en_US")
        let caller = FilePanelCaller()
        let driver = FilePanelDriver(width: 100, height: 24) {
            FilePanelPresenter(
                content: Text("Page"), isPresented: caller.binding,
                request: {
                    var request = FilePanelRequest(
                        purpose: .open(allowsMultipleSelection: false),
                        rule: FileChoiceRule(allowedContentTypes: [.pdf, .json]), title: "Open",
                        confirmationLabel: "Open", startDirectory: fixture.root, homeDirectory: fixture.root)
                    request.contentTypePicker = .automatic
                    return request
                },
                onChoose: { caller.chose($0) }, onCancel: { caller.cancelled() }
            )
            .environment(\.locale, state.locale)
        }
        _ = await driver.waitFor("notes.md")
        // Rows: Alpha/, linked/, beta.txt. Then the pop-up, and All Files, its last.
        driver.press(.down, times: 2)
        driver.press(.tab)
        driver.press(.enter)
        driver.press(.end)
        driver.press(.enter)
        await settle { capless(driver.screen()).contains("Show: All Files   ") }

        state.locale = Locale(identifier: "de_DE")
        let modified = try #require(
            try fixture.url("beta.txt").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let germanDate = Date.FormatStyle(date: .numeric, time: .omitted, locale: Locale(identifier: "de_DE"))
            .format(modified)
        await settle(until: { driver.screen().contains(germanDate) }, timeout: .seconds(10))
        #expect(driver.screen().contains(germanDate), "expected the rows' dates in German:\n\(driver.screen())")

        // Back to the folder: beta.txt, of a type All Files takes, is chosen.
        driver.press([KeyEvent(key: .tab, shift: true)])
        await settle(until: { driver.press(.enter); return !caller.heard.isEmpty }, timeout: .seconds(10))
        #expect(caller.chosenPaths == [fixture.url("beta.txt").path] as [String])
    }

    @Test("Multi-file ExportNames localizes Untitled using subtree stringLanguage")
    func exportNamesFollowStringLanguage() throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let names = ExportNames.names([nil, nil], contentTypes: [[.plainText], [.plainText]], in: fixture.root, language: "de")
        #expect(names == ["Ohne Titel.txt", "Ohne Titel 2.txt"] as [String])
    }
}
