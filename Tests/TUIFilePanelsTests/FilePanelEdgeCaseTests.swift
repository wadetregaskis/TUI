//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelEdgeCaseTests.swift
//
//  Created by Testing
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@MainActor
@Suite("FilePanel urlEnabled current folder and package save destination", .serialized)
struct FilePanelEdgeCaseTests {
    @Test("fileDialogURLEnabled rejecting current folder prevents confirming with empty selection")
    func urlEnabledRefusesCurrentFolderOnEmptySelection() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let caller = FilePanelCaller()
        let refusedPath = fixture.root.path
        let predicate = Predicate<URL> {
            PredicateExpressions.build_NotEqual(
                lhs: PredicateExpressions.build_KeyPath(root: PredicateExpressions.build_Arg($0), keyPath: \.path),
                rhs: PredicateExpressions.build_Arg(refusedPath))
        }
        let driver = FilePanelDriver {
            Text("Page")
                .fileImporter(
                    isPresented: caller.binding, allowedContentTypes: [.folder], allowsMultipleSelection: false,
                    onCompletion: { caller.completed($0) }, onCancellation: { caller.cancelled() }
                )
                .fileDialogDefaultDirectory(fixture.root)
                .fileDialogURLEnabled(predicate)
        }
        await driver.waitFor("notes.md")
        // With nothing selected, pressing Tab to reach the Open button and Enter must not choose the refused folder.
        driver.press(.tab, times: 3)
        driver.press(.enter)
        #expect(caller.heard.isEmpty, "refused current folder must not be chosen: \(caller.heard)")
    }

    @Test("Save panel allows replacing an existing directory when saving a directory-conforming content type")
    func savePanelAllowsReplacingExistingPackageDirectory() async throws {
        let fixture = try FilePanelFixture()
        defer { fixture.remove() }
        let packageDir = fixture.url("Bundle.pkg")
        try FileManager.default.createDirectory(at: packageDir, withIntermediateDirectories: true)

        var chosen: [URL] = []
        var request = FilePanelRequest(
            purpose: .save(contentTypes: [.package]),
            rule: FileChoiceRule(allowedContentTypes: [.package], choosesFiles: true),
            title: "Save",
            confirmationLabel: "Save",
            defaultFilename: "Bundle.pkg",
            startDirectory: fixture.root)
        request.homeDirectory = fixture.root
        let driver = FilePanelDriver {
            FilePanel(request: request) { outcome in
                if case .chose(let urls, _) = outcome { chosen = urls }
            }
        }
        await driver.waitFor("notes.md")
        // Return in the name field should trigger the Replace confirmation alert rather than being blocked.
        driver.press(.enter)
        await driver.waitFor("Replace")
        driver.press(.tab)
        driver.press(.enter)
        #expect(chosen.map(\.path) == [packageDir.path] as [String], "expected package directory to be replaceable")
    }
}
