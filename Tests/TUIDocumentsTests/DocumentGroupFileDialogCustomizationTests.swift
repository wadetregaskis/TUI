//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentGroupFileDialogCustomizationTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUIApp
import TUICore
import TUIDocuments
import TUIFilePanels
import TUIFoundation
import TUITesting

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

private struct DualFormatDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText, .json] }
    static var writableContentTypes: [UTType] { [.plainText, .json] }

    var text = "hello"

    init() {}

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct ViewCustomizedDocApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: DualFormatDoc()) { file in
            Text(file.document.text)
                .fileDialogContentTypePicker(.hidden)
                .fileDialogMessage("Choose a destination")
                .fileDialogConfirmationLabel("Write File")
        }
    }
}

private struct SceneCustomizedDocApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: DualFormatDoc()) { file in
            Text(file.document.text)
        }
        .fileDialogContentTypePicker(.hidden)
        .fileDialogMessage("Scene save message")
        .fileDialogConfirmationLabel("Store")
    }
}

@MainActor
@Suite("DocumentGroup file-dialog customization")
struct DocumentGroupFileDialogCustomizationTests {
    @Test("fileDialog* modifiers on DocumentGroup's editor view configure its Save panel")
    func viewModifiersReachDocumentSavePanel() {
        let app = TestApp(ViewCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        // Trigger Save (untitled document opens the Save panel).
        app.press(.character("s"), modifiers: .control)
        let screen = app.screen.text
        #expect(screen.contains("Choose a destination"), "\(screen)")
        #expect(screen.contains("Write File"), "\(screen)")
        #expect(!screen.contains("Format:"), "contentTypePicker(.hidden) should hide Format pop-up:\n\(screen)")
    }

    @Test("fileDialog* modifiers on DocumentGroup Scene configure its Save panel")
    func sceneModifiersReachDocumentSavePanel() {
        let app = TestApp(SceneCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        app.press(.character("s"), modifiers: .control)
        let screen = app.screen.text
        #expect(screen.contains("Scene save message"), "\(screen)")
        #expect(screen.contains("Store"), "\(screen)")
        #expect(!screen.contains("Format:"), "contentTypePicker(.hidden) should hide Format pop-up:\n\(screen)")
    }
}
