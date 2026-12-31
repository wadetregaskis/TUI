//  🖥️ TUI — A Terminal UI framework for Swift
//  FileDocument.swift
//
//  SwiftUI's `FileDocument`, and the configurations it reads and writes
//  through: what `DocumentGroup` opens and saves and `fileExporter(document:)`
//  writes. Everywhere: a document is a `FileWrapper`, which is Foundation's on
//  Apple platforms and TUI's elsewhere (FileWrapper+Portable.swift).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// A document that is a value, and that knows how to read itself from a file
/// and write itself to one.
///
/// SwiftUI's protocol: a value that `DocumentGroup` reads from, and writes to,
/// a `FileWrapper`, for one of its ``readableContentTypes`` or
/// ``writableContentTypes``, and that `fileExporter(isPresented:document:…)`
/// writes.
///
/// ```swift
/// struct TextFile: FileDocument {
///     static var readableContentTypes: [UTType] { [.plainText] }
///     var text = ""
///
///     init(text: String = "") { self.text = text }
///
///     init(configuration: ReadConfiguration) throws {
///         guard let data = configuration.file.regularFileContents else {
///             throw CocoaError(.fileReadCorruptFile)
///         }
///         text = String(decoding: data, as: UTF8.self)
///     }
///
///     func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
///         FileWrapper(regularFileWithContents: Data(text.utf8))
///     }
/// }
/// ```
///
/// That compiles on Linux and Windows unchanged, where `UTType` and `FileWrapper` are TUI's;
/// only `import UniformTypeIdentifiers`, if the file says so, wants
/// `#if canImport(UniformTypeIdentifiers)`.
@preconcurrency
public protocol FileDocument: Sendable {
    /// The types of file the document can be opened from.
    static var readableContentTypes: [UTType] { get }

    /// The types of file the document can be saved or exported as.
    ///
    /// By default, the ``readableContentTypes``.
    static var writableContentTypes: [UTType] { get }

    /// Makes a document from what a file holds.
    ///
    /// TUI calls it off the main actor, as SwiftUI calls it on a background
    /// thread.
    ///
    /// - Parameter configuration: The file to read, and the type to read it
    ///   as.
    init(configuration: ReadConfiguration) throws

    /// What a document is given to read itself from.
    typealias ReadConfiguration = FileDocumentReadConfiguration

    /// Turns the document into a file wrapper, ready to be written to disk.
    ///
    /// TUI calls it off the main actor, as SwiftUI calls it on a background
    /// thread.
    ///
    /// - Parameter configuration: The type to write, and the document's
    ///   current file, if it has one.
    /// - Returns: The document's contents, as a file wrapper.
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper

    /// What a document is given to write itself with.
    typealias WriteConfiguration = FileDocumentWriteConfiguration
}

extension FileDocument {
    /// The types of file the document can be saved or exported as: by
    /// default, the types it reads.
    public static var writableContentTypes: [UTType] { readableContentTypes }
}

/// What a document reads itself from: a file, and the type to read it as.
public struct FileDocumentReadConfiguration {
    /// The type the file is to be read as.
    public let contentType: UTType

    /// The file, with the document's contents in it.
    public let file: FileWrapper

    /// Package-made, as SwiftUI's has no public initialiser.
    package init(contentType: UTType, file: FileWrapper) {
        self.contentType = contentType
        self.file = file
    }
}

/// What a document writes itself with: the type to write, and the file
/// being replaced, if any.
public struct FileDocumentWriteConfiguration {
    /// The type the document is to be written as.
    public let contentType: UTType

    /// The document's file as it stands on disk: the file a
    /// save in place is about to replace. `nil` if the document is unsaved,
    /// or is being written somewhere new, as a Save As and an export are.
    public let existingFile: FileWrapper?

    /// Package-made, as SwiftUI's has no public initialiser.
    package init(contentType: UTType, existingFile: FileWrapper?) {
        self.contentType = contentType
        self.existingFile = existingFile
    }
}

/// Reading a document from where a panel, or an app, says it is.
package enum FileDocumentRead {
    /// The document at `url`, read as `type`, off the main actor, as SwiftUI
    /// calls ``FileDocument/init(configuration:)`` on a background thread.
    @concurrent
    package static func read<D: FileDocument>(_: D.Type = D.self, from url: URL, as type: UTType) async throws -> D {
        try D(configuration: FileDocumentReadConfiguration(contentType: type, file: FileWrapper(url: url, options: .immediate)))
    }

    /// The type to read the file at `url` as: of `types`, the one its name
    /// says, else the first; plain data where there are none.
    package static func contentType(of url: URL, among types: [UTType]) -> UTType {
        SaveName.type(for: url.lastPathComponent, among: types) ?? .data
    }

    /// The file to read a document of `types` from, for `url`, and to keep as
    /// its file: a symbolic link's target, not the link; and never a folder,
    /// unless one of `types` is a folder's, as a package's is.
    ///
    /// `FileWrapper(url:)` reads a link as a link and a folder as a folder, and
    /// a document's `init(configuration:)` usually reads `regularFileContents`,
    /// which Foundation's answers, for either, with an Objective-C exception
    /// that ends the process (`NSInternalInconsistencyException`, measured on
    /// macOS 15.8); TUI's answers `nil`, and the document throws for a good
    /// file. A folder is read whole, every file under it, before that. And the
    /// link's target, not the link, is what a save then replaces: a save to the
    /// link's own path would put a file where the link was, and leave what it
    /// led to as it was.
    ///
    /// A panel's choice is a link's target already (`FileEntry.chosenURL`);
    /// this is for a URL an app hands `openDocument(at:)`, from its command
    /// line, say.
    ///
    /// - Throws: `CocoaError(.fileReadNoSuchFile)` for a link that leads
    ///   nowhere, or round a loop; `CocoaError(.fileReadCorruptFile)` for a
    ///   folder none of `types` is a folder's.
    package static func fileToRead(at url: URL, among types: [UTType]) throws -> URL {
        var file = url
        if itemType(at: file) == .typeSymbolicLink {
            file = file.resolvingSymlinksInPath()
            // On WASI `resolvingSymlinksInPath()` answers the link's own path
            // (DirectoryListing.swift), so follow it a link at a time. Not
            // instead everywhere: a relative destination is joined to the
            // link's folder by name here, where the system goes by the folder
            // itself, which differs below a linked folder, past a `..`. Thirty-
            // two links, as many as macOS follows before ELOOP.
            var links = 0
            while itemType(at: file) == .typeSymbolicLink, links < 32,
                let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)
            {
                file = URL(fileURLWithPath: destination, relativeTo: file.deletingLastPathComponent()).absoluteURL
                links += 1
            }
            guard itemType(at: file) != .typeSymbolicLink else {
                throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        if itemType(at: file) == .typeDirectory, !types.contains(where: { $0.conforms(to: .directory) }) {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        return file
    }

    /// What the item at `url` is, itself, not what a link leads to (it is
    /// `lstat`): `nil` for nothing there.
    private static func itemType(at url: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }
}

/// Writing a document where a panel chose a place for it, or over the file it
/// was read from.
package enum FileDocumentWrite {
    /// `document` serialised as `type` and written to `url`, off the main
    /// actor (as SwiftUI calls ``FileDocument/fileWrapper(configuration:)``
    /// on a background thread), atomically, replacing what is there: the
    /// panel asked before handing over a URL that exists.
    ///
    /// - Parameter existing: Where the document's current file is, for its
    ///   ``FileDocumentWriteConfiguration/existingFile``: `nil` for a file
    ///   being made somewhere new.
    @concurrent
    package static func write<D: FileDocument>(
        _ document: D, as type: UTType, to url: URL, existing: URL? = nil
    ) async -> Result<URL, any Error> {
        do {
            let wrapper = try document.fileWrapper(
                configuration: FileDocumentWriteConfiguration(
                    contentType: type, existingFile: try existingWrapper(at: existing)))
            try write(wrapper, to: url, existing: existing)
            return .success(url)
        } catch {
            return .failure(error)
        }
    }

    /// Reads the existing file wrapper at `url`, treating only a missing file
    /// (deleted externally before save) as `nil` and propagating all other
    /// read errors so a save never silently discards an unreadable package.
    static func existingWrapper(at url: URL?) throws -> FileWrapper? {
        guard let url else { return nil }
        do {
            return try FileWrapper(url: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        } catch let error as POSIXError where error.code == .ENOENT {
            return nil
        }
    }

    /// Writes `wrapper` to `url`, atomically, a file over a file keeping that
    /// file's permissions unless the wrapper states its own.
    ///
    /// A document makes its wrapper from bytes, which states none, and the
    /// file that takes the old one's place is a new file: left to the
    /// default, a script saved was no longer executable, and a private file
    /// was readable by everyone, with Foundation's wrapper and with TUI's.
    /// The wrapper is given them for the write, which makes the new file with
    /// them, and is then as the document made it.
    static func write(_ wrapper: FileWrapper, to url: URL, existing: URL?) throws {
        let stated = wrapper.fileAttributes
        let kept = permissionsToKeep(writing: wrapper, over: url)
        if let kept {
            var attributes = stated
            attributes[FileAttributeKey.posixPermissions.rawValue] = NSNumber(value: kept)
            wrapper.fileAttributes = attributes
        }
        defer { if kept != nil { wrapper.fileAttributes = stated } }
        try wrapper.write(to: url, options: .atomic, originalContentsURL: existing)
    }

    /// The permissions of the file at `url`, where `wrapper` is a file's and
    /// states none of its own; `nil` otherwise, and with no file there.
    ///
    /// Foundation's wrapper, made from bytes, states the default (read and
    /// write for everyone, which the umask then narrows), so that counts as
    /// none; TUI's states nothing at all.
    static func permissionsToKeep(writing wrapper: FileWrapper, over url: URL) -> Int? {
        guard wrapper.isRegularFile else { return nil }
        let stated = (wrapper.fileAttributes[FileAttributeKey.posixPermissions.rawValue] as? NSNumber)?.intValue
        guard stated == nil || stated == 0o666,
            let replaced = try? FileManager.default.attributesOfItem(atPath: url.path),
            replaced[.type] as? FileAttributeType == .typeRegular
        else { return nil }
        return (replaced[.posixPermissions] as? NSNumber)?.intValue
    }

    /// Writes `documents` into `folder`, each under its name, in order;
    /// the first failure ends the operation — an item of the name made
    /// since the names were chosen (``ExportNames``) one, never replaced.
    @MainActor
    static func write<D: FileDocument>(
        _ documents: [D], named names: [String], as types: [UTType], into folder: URL
    ) async -> Result<[URL], any Error> {
        await write(documents, named: names, as: types, into: folder) { document, type, url in
            await write(document, as: type, to: url)
        }
    }

    /// Writes `documents` into `folder` with `writeOne`, each under its name,
    /// in order; the first failure ends the operation.
    @MainActor
    static func write<D>(
        _ documents: [D], named names: [String], as types: [UTType], into folder: URL,
        with writeOne: @MainActor (D, UTType, URL) async -> Result<URL, any Error>
    ) async -> Result<[URL], any Error> {
        var written: [URL] = []
        for (index, document) in documents.enumerated() {
            let url = folder.appendingPathComponent(names[index])
            if FileManager.default.itemExists(atPath: url.path) {
                return .failure(CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path]))
            }
            let type = SaveName.type(for: names[index], among: types) ?? .data
            switch await writeOne(document, type, url) {
            case .success(let url): written.append(url)
            case .failure(let error): return .failure(error)
            }
        }
        return .success(written)
    }
}
