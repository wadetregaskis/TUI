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

/// A document whose content dresses a panel of its own: an importer, with the
/// modifiers outside it, as they must be to reach it.
private struct ContentCustomizedDocApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: DualFormatDoc()) { file in
            ImportingEditor(text: file.document.text)
        }
    }
}

private struct ImportingEditor: View {
    let text: String
    @State private var importing = false
    @State private var dressed = true

    var body: some View {
        VStack {
            Text(text)
            Button("Insert") { importing = true }
            Button("Undress") { dressed = false }
            if dressed {
                Text("dressed")
                    .fileDialogDefaultDirectory(URL(fileURLWithPath: "/"))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { _ in }
        .fileDialogContentTypePicker(.hidden)
        .fileDialogMessage("Choose a picture to insert")
        .fileDialogConfirmationLabel("Insert File")
    }
}

/// A scene's message, and a content's importer with a message of its own.
private struct SceneAndContentCustomizedDocApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: DualFormatDoc()) { file in
            ImportingEditor(text: file.document.text)
        }
        .fileDialogMessage("Scene save message")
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
    // SwiftUI's content modifiers do not reach a DocumentGroup's own panels
    // (Tools/SwiftUIProbes/File dialog modifiers and document panels).
    @Test("fileDialog* modifiers in a document's content leave the group's Save panel alone")
    func contentModifiersDoNotReachDocumentSavePanel() {
        let app = TestApp(ContentCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        // Save: an untitled document opens the Save panel.
        app.press(.character("s"), modifiers: .control)
        let screen = app.screen.text
        #expect(screen.contains("Format:"), "the Save panel is up, with its Format pop-up:\n\(screen)")
        #expect(!screen.contains("Choose a picture to insert"), "\(screen)")
        #expect(!screen.contains("Insert File"), "\(screen)")
    }

    @Test("fileDialog* modifiers in a document's content reach the content's own importer")
    func contentModifiersReachTheContentsImporter() throws {
        let app = TestApp(ContentCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        try app.click("Insert")
        let screen = app.screen.text
        #expect(screen.contains("Choose a picture to insert"), "\(screen)")
        #expect(screen.contains("Insert File"), "\(screen)")
    }

    @Test("A content modifier whose view has gone leaves nothing in the group's Save panel")
    func contentModifiersDoNotPersist() throws {
        let app = TestApp(ContentCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        try app.click("Undress")
        #expect(!app.screen.text.contains("dressed"))
        app.press(.character("s"), modifiers: .control)
        let screen = app.screen.text
        #expect(screen.contains("Format:"), "\(screen)")
        #expect(!screen.contains("Choose a picture to insert"), "\(screen)")
    }

    @Test("A content modifier does not replace the scene's customisation of the group's Save panel")
    func sceneModifiersSurviveContentModifiers() {
        let app = TestApp(SceneAndContentCustomizedDocApp(), width: 80, height: 24)
        _ = app.screen

        app.press(.character("s"), modifiers: .control)
        let screen = app.screen.text
        #expect(screen.contains("Scene save message"), "\(screen)")
        #expect(!screen.contains("Choose a picture to insert"), "\(screen)")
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
