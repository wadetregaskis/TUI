//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentStore.swift
//
//  What holds a `DocumentGroup`'s document: a value or an object, behind one
//  shape, so the rest of the scene does not care which.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Synchronization
import TUICore
import TUIFilePanels
import TUIFoundation

#if canImport(Combine)
    import Combine
#endif

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Holds a document, and reads and writes it.
@MainActor
protocol DocumentStore: AnyObject {
    /// The types it opens.
    var readableContentTypes: [UTType] { get }

    /// The types it saves as.
    var writableContentTypes: [UTType] { get }

    /// Whether there is a document: a viewer's has none until one is opened.
    var hasDocument: Bool { get }

    /// Whether it can make a new document: a viewer's cannot.
    var canMakeNew: Bool { get }

    /// Replaces the document with a new one.
    func makeNew()

    /// Reads the document at `url`, and answers what puts it in place of the
    /// one held; or throws. Nothing is replaced until that is called, so that
    /// edits made during the read can be asked about first.
    func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void

    /// Reads the document at `url` synchronously, replacing the one held when
    /// it succeeds, or throws. Used for `DocumentGroup.initialDocument` so the
    /// first frame shows the opened file without flashing an untitled document.
    func readInitial(from url: URL, as type: UTType) throws

    /// Writes the document to `url`, where the file at `existing` is its
    /// current one, if it has one.
    func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error>

    /// Captures the document state synchronously on the main actor and returns
    /// an async write closure, so edits or document replacements arriving before
    /// the write task starts cannot alter or hijack what is written, without
    /// adding a second `Task` hop on completion.
    func prepareSave(to url: URL, as type: UTType, existing: URL?) -> @MainActor () async -> Result<URL, any Error>

    /// Calls `edited` when the document changes other than through a binding.
    ///
    /// Each call replaces the last, so a change is told of at most once per
    /// call for what ``ReferenceDocumentStore`` learns by observation.
    func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void)

    /// The configuration the app's editor or viewer is given, or `nil` with no
    /// document, to draw in `session`.
    func configuration(in session: DocumentSession) -> Any?
}

extension DocumentStore {
    func readInitial(from url: URL, as type: UTType) throws {
        throw CocoaError(.featureUnsupported)
    }

    func prepareSave(to url: URL, as type: UTType, existing: URL?) -> @MainActor () async -> Result<URL, any Error> {
        { await self.save(to: url, as: type, existing: existing) }
    }
}

// MARK: - A value

/// Holds a ``FileDocument``, whose edits all come through its binding.
@MainActor
@Observable
final class FileDocumentStore<Document: FileDocument>: DocumentStore {
    /// What makes a new document; `nil` in a viewer.
    @ObservationIgnored private let make: (@Sendable () -> Document)?

    /// The document.
    private(set) var document: Document?

    init(make: (@Sendable () -> Document)?) {
        self.make = make
        self.document = make?()
    }

    var readableContentTypes: [UTType] { Document.readableContentTypes }
    var writableContentTypes: [UTType] { Document.writableContentTypes }
    var hasDocument: Bool { document != nil }
    var canMakeNew: Bool { make != nil }

    func makeNew() {
        if let make { document = make() }
    }

    /// Replaces the document with `document`.
    func replaceDocument(with document: Document) {
        self.document = document
    }

    func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void {
        let read = try await FileDocumentRead.read(Document.self, from: url, as: type)
        return { self.document = read }
    }

    func readInitial(from url: URL, as type: UTType) throws {
        document = try Document(
            configuration: FileDocumentReadConfiguration(
                contentType: type, file: FileWrapper(url: url, options: .immediate)))
    }

    func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
        let performSave = prepareSave(to: url, as: type, existing: existing)
        return await performSave()
    }

    func prepareSave(to url: URL, as type: UTType, existing: URL?) -> @MainActor () async -> Result<URL, any Error> {
        guard let document else { return { .failure(CocoaError(.fileNoSuchFile)) } }
        return { await FileDocumentWrite.write(document, as: type, to: url, existing: existing) }
    }

    func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {}

    func configuration(in session: DocumentSession) -> Any? {
        guard let drawn = document else { return nil }
        let binding = Binding<Document>(
            get: { self.document ?? drawn },
            set: { value in
                guard session.isEditable else { return }
                self.document = value
                session.noteEdit()
            })
        let typeBinding = Binding<UTType>(
            get: { session.contentType },
            set: { session.setContentType($0) })
        return FileDocumentConfiguration(
            document: binding, fileURL: session.fileURL, isEditable: session.isEditable, contentType: typeBinding)
    }
}

// MARK: - An object

/// Holds a ``ReferenceFileDocument``, which can change without saying so to
/// anything but what is watching it.
@MainActor
@Observable
final class ReferenceDocumentStore<Document: ReferenceFileDocument>: DocumentStore {
    /// What makes a new document; `nil` in a viewer.
    @ObservationIgnored private let make: (@Sendable () -> Document)?

    /// The document.
    private(set) var document: Document?

    /// Counts the changes `objectWillChange` announced: what a view that drew
    /// the document depends on, since nothing tells Observation about a
    /// `@Published` property.
    private var announcedChanges = 0

    /// Monotonic generation incremented whenever the document is replaced or
    /// watching restarts, so callbacks from an older document or watch are ignored.
    @ObservationIgnored private var watchGeneration: UInt64 = 0

    #if canImport(Combine)
        /// The subscription to the document's `objectWillChange`.
        @ObservationIgnored private var announcements: AnyCancellable?
    #endif

    /// Where observation-snapshot errors are emitted (overridden in tests).
    @ObservationIgnored var snapshotDiagnosticDestination: String? = DiagnosticChannel.destination

    init(make: (@Sendable () -> Document)?) {
        self.make = make
        self.document = make?()
    }

    var readableContentTypes: [UTType] { Document.readableContentTypes }
    var writableContentTypes: [UTType] { Document.writableContentTypes }
    var hasDocument: Bool { document != nil }
    var canMakeNew: Bool { make != nil }

    func makeNew() {
        watchGeneration &+= 1
        if let make { document = make() }
    }

    /// Replaces the document with `document`.
    func replaceDocument(with document: Document) {
        watchGeneration &+= 1
        self.document = document
    }

    func read(from url: URL, as type: UTType) async throws -> @MainActor () -> Void {
        let read = try await FileDocumentRead.read(Document.self, from: url, as: type)
        return {
            self.watchGeneration &+= 1
            self.document = read
        }
    }

    func readInitial(from url: URL, as type: UTType) throws {
        let read = try Document(
            configuration: FileDocumentReadConfiguration(
                contentType: type, file: FileWrapper(url: url, options: .immediate)))
        watchGeneration &+= 1
        document = read
    }

    func save(to url: URL, as type: UTType, existing: URL?) async -> Result<URL, any Error> {
        let performSave = prepareSave(to: url, as: type, existing: existing)
        return await performSave()
    }

    func prepareSave(to url: URL, as type: UTType, existing: URL?) -> @MainActor () async -> Result<URL, any Error> {
        guard let document else { return { .failure(CocoaError(.fileNoSuchFile)) } }
        do {
            let snapshot = try document.snapshot(contentType: type)
            let box = Mutex<Document.Snapshot?>(snapshot)
            return {
                guard let taken = box.withLock({ $0.take() }) else {
                    return .failure(CocoaError(.fileNoSuchFile))
                }
                return await FileDocumentWrite.write(
                    snapshot: taken, of: document, as: type, to: url, existing: existing)
            }
        } catch {
            return { .failure(error) }
        }
    }

    /// Watches both ways a document can say it changed. Observation is asked
    /// about what a snapshot reads, the document's stored state; on `@MainActor`
    /// mutations `edited` is notified synchronously. Observation is one-shot per
    /// `watchForEdits` call so subsequent edits while already dirty do not
    /// snapshot the whole document on every keystroke; `DocumentSession` re-arms
    /// when the document becomes clean again or before a save/open checkpoint.
    func watchForEdits(contentType: UTType, _ edited: @escaping @MainActor @Sendable () -> Void) {
        watchGeneration &+= 1
        let generation = watchGeneration
        guard let document else { return }

        armObservation(generation: generation, contentType: contentType, edited: edited)

        #if canImport(Combine)
            announcements = document.objectWillChange.sink { [weak self] _ in
                if MainActorCheck.isCurrent {
                    MainActor.assumeIsolated {
                        guard let self, self.watchGeneration == generation else { return }
                        self.announcedChanges &+= 1
                        edited()
                    }
                } else {
                    Task { @MainActor [weak self] in
                        guard let self, self.watchGeneration == generation else { return }
                        self.announcedChanges &+= 1
                        edited()
                    }
                }
            }
        #endif
    }

    private func armObservation(
        generation: UInt64, contentType: UTType, edited: @escaping @MainActor @Sendable () -> Void
    ) {
        guard watchGeneration == generation, let current = document else { return }
        let destination = snapshotDiagnosticDestination
        withObservationTracking {
            do {
                _ = try current.snapshot(contentType: contentType)
            } catch {
                DiagnosticChannel.emit(
                    "[documents] snapshot during observation failed: \(error)\n", to: destination)
            }
        } onChange: { [weak self] in
            if MainActorCheck.isCurrent {
                MainActor.assumeIsolated {
                    self?.noteObservedEdit(generation: generation, edited: edited)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.noteObservedEdit(generation: generation, edited: edited)
                }
            }
        }
    }

    private func noteObservedEdit(generation: UInt64, edited: @escaping @MainActor @Sendable () -> Void) {
        guard watchGeneration == generation else { return }
        edited()
    }

    func configuration(in session: DocumentSession) -> Any? {
        guard let document else { return nil }
        _ = announcedChanges
        let object = ReferenceFileDocumentObject(
            wrappedValue: document,
            write: { write in
                guard session.isEditable else { return }
                write()
                session.noteEdit()
            })
        let typeBinding = Binding<UTType>(
            get: { session.contentType },
            set: { session.setContentType($0) })
        return ReferenceFileDocumentConfiguration(
            document: object, fileURL: session.fileURL, isEditable: session.isEditable, contentType: typeBinding)
    }
}
