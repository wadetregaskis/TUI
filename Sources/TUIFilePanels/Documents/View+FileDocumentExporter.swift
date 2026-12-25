//  🖥️ TUI — A Terminal UI framework for Swift
//  View+FileDocumentExporter.swift
//
//  SwiftUI's `fileExporter` forms that write a `FileDocument`: TUI's save
//  panel, and the document's file wrapper written where it says.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension View {
    /// Shows a save panel, so the user can write a `FileDocument` to a file.
    ///
    /// The panel shows while `isPresented` is `true` and `document` is not
    /// `nil`. Once the user saves, `isPresented` turns `false`, and then
    /// `onCompletion` is called. If the user cancels, `isPresented` turns
    /// `false` and `onCancellation` is called instead.
    ///
    /// The panel is TUI's save panel, drawn as a sheet, as for
    /// `fileExporter(isPresented:item:…)`: a name field offering
    /// `defaultFilename`, or Untitled, above the folder browser; a name
    /// without one of the types' extensions is given the first type's, and
    /// saving over a file asks first. The document's
    /// ``FileDocument/fileWrapper(configuration:)`` is called off the main
    /// actor, for the type the name's extension names, and its wrapper
    /// written there atomically.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - document: The document to save; while it is `nil`, no panel shows.
    ///   - contentTypes: The types the user may save as. Empty, the default,
    ///     means `FileDocument.writableContentTypes`.
    ///   - defaultFilename: The name the panel's name field starts with,
    ///     which the user can change; `nil` starts with Untitled.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    ///   - onCancellation: Called if the panel closes without saving.
    @MainActor public func fileExporter<D: FileDocument>(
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

    /// Shows a save panel, so the user can write a `FileDocument` to a file
    /// of one type.
    ///
    /// The same as `fileExporter(isPresented:document:contentTypes:defaultFilename:onCompletion:onCancellation:)`
    /// with `[contentType]`, without a cancellation callback.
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
    @MainActor public func fileExporter<D: FileDocument>(
        isPresented: Binding<Bool>, document: D?, contentType: UTType, defaultFilename: String? = nil,
        onCompletion: @escaping (Result<URL, any Error>) -> Void
    ) -> some View {
        fileExporter(
            isPresented: isPresented, document: document, contentTypes: [contentType],
            defaultFilename: defaultFilename, onCompletion: onCompletion, onCancellation: {})
    }

    /// Shows a panel where the user chooses a folder to save several
    /// `FileDocument`s into.
    ///
    /// The panel shows while `isPresented` is `true` and `documents` is not
    /// empty. Once the user chooses, `isPresented` turns `false`, and then
    /// `onCompletion` is called. If the user cancels, `isPresented` turns
    /// `false` and `onCancellation` is called instead.
    ///
    /// The panel is TUI's folder chooser, drawn as a sheet and titled Save; the
    /// documents are written into it in order, as Untitled, Untitled 2, …
    /// with the first type's extension, numbered past the names the folder
    /// has already, so nothing is replaced; the first that cannot be
    /// written ends the operation with its error.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - documents: The documents to save; while there are none, no panel
    ///     shows.
    ///   - contentTypes: The types the user may save as. Empty, the default,
    ///     means `FileDocument.writableContentTypes`.
    ///   - onCompletion: Called after the user saves, with where the file
    ///     went or the error that stopped it.
    ///   - onCancellation: Called if the panel closes without saving.
    @MainActor public func fileExporter<C: Collection>(
        isPresented: Binding<Bool>, documents: C, contentTypes: [UTType] = [],
        onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void = {}
    ) -> some View where C.Element: FileDocument {
        let types = contentTypes.isEmpty ? C.Element.writableContentTypes : contentTypes
        let all = Array(documents)
        return exportMultipleDocuments(
            isPresented: isPresented, count: all.count, contentTypes: types,
            write: { names, folder in
                await FileDocumentWrite.write(all, named: names, as: types, into: folder)
            },
            onCompletion: onCompletion, onCancellation: onCancellation)
    }

    /// Shows a panel where the user chooses a folder to save several
    /// `FileDocument`s into, all of one type.
    ///
    /// The same as `fileExporter(isPresented:documents:contentTypes:onCompletion:onCancellation:)`
    /// with `[contentType]`, without a cancellation callback.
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
    ) -> some View where C.Element: FileDocument {
        fileExporter(
            isPresented: isPresented, documents: documents, contentTypes: [contentType],
            onCompletion: onCompletion, onCancellation: {})
    }

    @MainActor func exportSingleDocument(
        isPresented: Binding<Bool>, hasDocument: Bool, contentTypes: [UTType], defaultFilename: String?,
        write: @escaping @MainActor (UTType, URL) async -> Result<URL, any Error>?,
        onCompletion: @escaping (Result<URL, any Error>) -> Void, onCancellation: @escaping () -> Void
    ) -> some View {
        let shown = Binding<Bool>(
            get: { isPresented.wrappedValue && hasDocument },
            set: { isPresented.wrappedValue = $0 })
        return FilePanelPresenter(
            content: self, isPresented: shown,
            request: { .save(contentTypes: contentTypes, defaultFilename: defaultFilename) },
            onChoose: { urls in
                guard let url = urls.first else { return }
                let type = SaveName.type(for: url.lastPathComponent, among: contentTypes) ?? .data
                Task { @MainActor in
                    if let result = await write(type, url) { onCompletion(result) }
                }
            },
            onCancel: onCancellation)
    }

    @MainActor func exportMultipleDocuments(
        isPresented: Binding<Bool>, count: Int, contentTypes: [UTType],
        write: @escaping @MainActor ([String], URL) async -> Result<[URL], any Error>,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void
    ) -> some View {
        let shown = Binding<Bool>(
            get: { isPresented.wrappedValue && count > 0 },
            set: { isPresented.wrappedValue = $0 })
        return FilePanelPresenter(
            content: self, isPresented: shown, request: { .saveInto() },
            onChooseWithLanguage: { folders, language in
                guard let folder = folders.first else { return }
                let names = ExportNames.names(
                    Array(repeating: nil, count: count), contentTypes: Array(repeating: contentTypes, count: count),
                    in: folder, language: language)
                Task { @MainActor in
                    onCompletion(await write(names, folder))
                }
            },
            onCancel: onCancellation)
    }
}
