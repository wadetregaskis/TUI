//  🖥️ TUI — A Terminal UI framework for Swift
//  View+ReferenceFileDocumentExporter.swift
//
//  SwiftUI's `fileExporter` forms that write a `ReferenceFileDocument`, and the
//  save panel a document scene asks for where it should write.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension View {
    /// Shows a save panel, so the user can write a `ReferenceFileDocument` to
    /// a file.
    ///
    /// As `fileExporter(isPresented:document:contentTypes:defaultFilename:onCompletion:onCancellation:)`
    /// for a `FileDocument`; what is written is the document's snapshot, taken
    /// on the main actor once a place has been chosen.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - document: The document to save; while it is `nil`, no panel shows.
    ///   - contentTypes: The types the user may save as. Empty, the default,
    ///     means `ReferenceFileDocument.writableContentTypes`.
    ///   - defaultFilename: The name the panel's name field starts with,
    ///     which the user can change; `nil` starts with Untitled.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    ///   - onCancellation: Called if the panel closes without saving.
    @MainActor public func fileExporter<D: ReferenceFileDocument>(
        isPresented: Binding<Bool>, document: D?, contentTypes: [UTType] = [], defaultFilename: String? = nil,
        onCompletion: @escaping (Result<URL, any Error>) -> Void, onCancellation: @escaping () -> Void = {}
    ) -> some View {
        exportSingleDocument(
            isPresented: isPresented, hasDocument: document != nil,
            contentTypes: contentTypes.isEmpty ? D.writableContentTypes : contentTypes,
            defaultFilename: defaultFilename,
            write: { type, url in
                guard let document else { return nil }
                return await FileDocumentWrite.write(document, as: type, to: url)
            },
            onCompletion: onCompletion, onCancellation: onCancellation)
    }

    /// Shows a save panel, so the user can write a `ReferenceFileDocument` to
    /// a file of one type.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - document: The document to save; while it is `nil`, no panel shows.
    ///   - contentType: The type to save the document as.
    ///   - defaultFilename: The name the panel's name field starts with;
    ///     `nil` starts with Untitled.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    @MainActor public func fileExporter<D: ReferenceFileDocument>(
        isPresented: Binding<Bool>, document: D?, contentType: UTType, defaultFilename: String? = nil,
        onCompletion: @escaping (Result<URL, any Error>) -> Void
    ) -> some View {
        fileExporter(
            isPresented: isPresented, document: document, contentTypes: [contentType],
            defaultFilename: defaultFilename, onCompletion: onCompletion, onCancellation: {})
    }

    /// Shows a panel where the user chooses a folder to save several
    /// `ReferenceFileDocument`s into.
    ///
    /// As `fileExporter(isPresented:documents:contentTypes:onCompletion:onCancellation:)`
    /// for `FileDocument`s.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - documents: The documents to save; while there are none, no panel
    ///     shows.
    ///   - contentTypes: The types the user may save as. Empty, the default,
    ///     means `ReferenceFileDocument.writableContentTypes`.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    ///   - onCancellation: Called if the panel closes without saving.
    @MainActor public func fileExporter<C: Collection>(
        isPresented: Binding<Bool>, documents: C, contentTypes: [UTType] = [],
        onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void = {}
    ) -> some View where C.Element: ReferenceFileDocument {
        let types = contentTypes.isEmpty ? C.Element.writableContentTypes : contentTypes
        let all = Array(documents)
        return exportMultipleDocuments(
            isPresented: isPresented, count: all.count, contentTypes: types,
            write: { names, folder in
                await FileDocumentWrite.write(all, named: names, as: types, into: folder) { document, type, url in
                    await FileDocumentWrite.write(document, as: type, to: url)
                }
            },
            onCompletion: onCompletion, onCancellation: onCancellation)
    }

    /// Shows a panel where the user chooses a folder to save several
    /// `ReferenceFileDocument`s into, all of one type.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - documents: The documents to save; while there are none, no panel
    ///     shows.
    ///   - contentType: The type to save each document as.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    @MainActor public func fileExporter<C: Collection>(
        isPresented: Binding<Bool>, documents: C, contentType: UTType,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void
    ) -> some View where C.Element: ReferenceFileDocument {
        fileExporter(
            isPresented: isPresented, documents: documents, contentTypes: [contentType],
            onCompletion: onCompletion, onCancellation: {})
    }

    /// Presents the save panel a document scene writes through, which only asks
    /// where: `onChoose` writes, so it decides what the write means for the
    /// document it belongs to.
    ///
    /// - Parameters:
    ///   - isPresented: A binding to whether the panel should be shown.
    ///   - contentTypes: The types it may be saved as.
    ///   - defaultFilename: The name offered.
    ///   - onChoose: Called with the URL chosen; `isPresented` is already false.
    ///   - onCancel: Called when the panel goes without a choice.
    @MainActor package func documentSavePanel(
        isPresented: Binding<Bool>, contentTypes: [UTType], defaultFilename: String?,
        onChoose: @escaping (URL) -> Void, onCancel: @escaping () -> Void
    ) -> some View {
        FilePanelPresenter(
            content: self, isPresented: isPresented,
            request: { .save(contentTypes: contentTypes, defaultFilename: defaultFilename) },
            onChoose: { urls in if let url = urls.first { onChoose(url) } },
            onCancel: onCancel)
    }

    /// Has the panels here open on `folder`, where there is one; otherwise on
    /// what the views around them say.
    nonisolated package func documentPanelFolder(_ folder: URL?) -> some View {
        transformEnvironment(\.fileDialogCustomization) { customization in
            if let folder { customization.defaultDirectory = folder }
        }
    }
}
