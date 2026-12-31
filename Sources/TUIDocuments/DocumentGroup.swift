//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentGroup.swift
//
//  SwiftUI's `DocumentGroup`: a scene that opens, edits and saves a document,
//  one at a time, in the terminal's one window.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIApp
import TUICommands
import TUIFilePanels
import TUIFoundation

/// A scene for an app that makes, opens and saves documents.
///
/// SwiftUI's scene, with its signatures, for a ``FileDocument`` (a value) or a
/// ``ReferenceFileDocument`` (an object), as an editor or a viewer:
///
/// ```swift
/// @main
/// struct TextEdit: App {
///     var body: some Scene {
///         DocumentGroup(newDocument: TextFile()) { file in
///             TextEditor(text: file.$document.text)
///         }
///     }
/// }
/// ```
///
/// ## One document at a time
///
/// macOS gives each document a window. A terminal has one surface, so here one
/// document is open at a time, and **opening or creating another replaces it**,
/// after asking about its unsaved changes as closing its window would: Save,
/// Don't Save or Cancel. Don't Save loses them, Cancel keeps everything as it
/// was, and Save saves first, through the save panel if the document has no
/// file yet; cancelling that panel, or a save that fails, keeps it too. An open
/// that fails keeps the document as well. So does the panel: the question comes
/// once a file has been chosen, not before. The document stays editable while
/// the file is read, and edits made meanwhile bring the question again before
/// the file replaces them.
///
/// An app declares one document type this way. With a second `DocumentGroup`,
/// only the first window scene opens at launch, and nothing reaches the second.
///
/// ## At launch
///
/// An editor opens with a new document, from `newDocument`, as a document app
/// with no iCloud does on macOS. A viewer cannot make one, so it opens the open
/// panel, and cancelling that leaves a page saying no document is open, with a
/// button that asks again. TUI never parses an app's arguments: an app that
/// takes a path on its command line opens it with
/// ``EnvironmentValues/openDocument``.
///
/// ## Commands
///
/// The File menu has what a document app's has, through the panels
/// (`fileImporter`'s and `fileExporter`'s):
///
/// | Item | Key | Where |
/// |---|---|---|
/// | New | ⌘N | editors |
/// | Open… | ⌘O | editors and viewers |
/// | Save | ⌘S | editors: the save panel, for a document with no file or a read-only one |
/// | Save As… | ⇧⌘S | editors |
///
/// The keys answer to Control where the terminal does not report ⌘
/// (``EnvironmentValues/commandKey``), and in a terminal's legacy encoding ⇧⌘S
/// is ⌘S, which leaves Save As… to the menu bar's keys. `.commands` on the scene
/// adds to or replaces these (`CommandGroup(replacing: .newItem)`) as it does in
/// SwiftUI, and `.commandsRemoved()` takes them away.
///
/// ## Unsaved changes
///
/// A value document counts as edited once something writes through
/// ``FileDocumentConfiguration/document``. A reference document does as
/// ``ReferenceFileDocument`` says. The window's title reads *name* — Edited
/// meanwhile, and quitting, or the content's own `dismiss()`, asks the same
/// question as replacing it does.
///
/// Saves are written one at a time, in the order they were asked for, so a
/// Save pressed while a Save As is written goes to the new file. Changes made
/// while a save is written are not in it: the document stays edited, and the
/// question comes again before New, Open or quitting loses them.
///
/// A save over a file that another program has changed since the document
/// was read or last saved asks first, Save Anyway or Cancel. A save keeps the
/// file's permissions, unless the document's `FileWrapper` states its own.
///
/// A save never changes a file's format unasked. A document read as a type
/// that `writableContentTypes` leaves out cannot be saved as what it was, so
/// Save first says so, and what it can be saved as instead: Replace File
/// writes that over the file, Save As… opens the panel for a separate file,
/// and Cancel writes nothing. Where the app writes nothing of the kind, only
/// the last two are offered. The question comes once a document, and never
/// to an app that writes the types it reads: list a type in
/// `writableContentTypes`, and write it back as the `WriteConfiguration`'s
/// `contentType` says.
///
/// A save that fails says so, and why, and offers Save As… beside Cancel:
/// the changes are still in the document, and another file may take them.
/// A quit, a New or an Open that waited on the save waits on that answer,
/// and on the panel after Save As…; Cancel leaves the document open and
/// edited.
///
/// Another file is no help where the document itself is what cannot be
/// written. There the error can say how to go on: throw one that conforms to
/// Foundation's `RecoverableError`, and the alert shows its description and
/// recovery suggestion (`LocalizedError`) and offers its `recoveryOptions`
/// as buttons, the first on Return, then Cancel, with no Save As….
///
/// ```swift
/// @MainActor
/// final class FixBox {    // the editor's way to the open document
///     var apply: (Int) -> Bool = { _ in false }
/// }
///
/// struct UnencodableText: RecoverableError, LocalizedError {
///     let fix: FixBox
///
///     var errorDescription: String? { "The file's encoding has no “→”." }
///     var recoverySuggestion: String? { "Convert the file to UTF-8, or remove the character." }
///     var recoveryOptions: [String] { ["Convert to UTF-8", "Remove the Character"] }
///
///     func attemptRecovery(optionIndex: Int) -> Bool {
///         MainActor.assumeIsolated { fix.apply(optionIndex) }
///     }
/// }
/// ```
///
/// Choosing an option calls the error's `attemptRecovery`, on the main actor.
/// If it answers `true` the document is saved once more, and whatever waited
/// on the save goes on waiting. If it answers `false`, or that second save
/// fails too, the alert is the plain one, with Save As… and Cancel, so
/// nothing goes round for ever. The error is thrown from a copy of a value
/// document, so give it a way to the open one, such as a box the document
/// carries into which the editor puts its binding. An option that changes
/// the document should register an undo, as any edit does. Don't list a
/// Cancel among the options: the alert has its own.
///
/// There is no autosave: macOS can undo an autosave through a document's
/// versions, and a terminal app has none. File has no Close, which would leave
/// a window with nothing in it, nor Duplicate, Rename, Move To or Revert To,
/// which are AppKit's document browser. An edit undone leaves the document
/// edited. Each document starts with nothing to undo: New and Open empty the
/// app's undo manager (``EnvironmentValues/undoManager``), as a new document's
/// window has an undo manager of its own on macOS.
///
/// Available everywhere the framework's file panels are; on Linux and Windows
/// the `FileWrapper` it reads and writes through is TUI's.
public struct DocumentGroup<Document, Content: View> {
    /// Makes what holds the document, once, as the window first draws.
    let makeStore: @MainActor @Sendable () -> any DocumentStore

    /// The app's editor or viewer, given the configuration of the store's
    /// document.
    let content: (Any) -> Content?

    /// Whether the document can be changed and saved here.
    let isViewer: Bool

    /// Optional file URL to open when the window first appears.
    var initialDocumentURL: URL?

    /// On an editor, create a new document bound to `initialDocumentURL` if
    /// that file does not exist on disk.
    var createsInitialDocumentIfMissing = false
}

extension DocumentGroup {
    /// Opens `url` when the document window first launches instead of starting
    /// with a blank untitled document (for editors) or the open panel (for
    /// viewers).
    ///
    /// - Parameters:
    ///   - url: The file to open at launch, or `nil` for the default launch
    ///     behaviour.
    ///   - createIfMissing: On an editor, if `url` does not exist on disk,
    ///     create a new document bound to `url` so Save writes straight to it
    ///     without opening the save panel. Ignored by viewers.
    /// - Returns: A copy of this document group configured with the launch
    ///   file.
    nonisolated public func initialDocument(url: URL?, createIfMissing: Bool = false) -> Self {
        var copy = self
        copy.initialDocumentURL = url
        copy.createsInitialDocumentIfMissing = createIfMissing
        return copy
    }
}

// In an extension, so the type is not isolated to the main actor as the
// conformance would make it, which its `nonisolated` initializers, SwiftUI's
// spelling, could not then store a closure in.
extension DocumentGroup: Scene {
    /// The scene: the one window, with its File commands.
    @MainActor public var body: some Scene {
        WindowGroup {
            DocumentWindow(
                makeStore: makeStore, isViewer: isViewer,
                initialDocumentURL: initialDocumentURL,
                createsInitialDocumentIfMissing: createsInitialDocumentIfMissing,
                content: content)
        }
        .commands {
            DocumentCommands(isViewer: isViewer)
        }
    }
}

// MARK: - FileDocument

extension DocumentGroup where Document: FileDocument {
    /// Makes a document group that creates and edits value-type documents.
    ///
    /// - Parameters:
    ///   - newDocument: The contents a new document starts with, worked out
    ///     afresh for each one.
    ///   - editor: Builds the editor for the open document.
    @preconcurrency
    nonisolated public init(
        newDocument: @autoclosure @escaping @Sendable () -> Document,
        @ViewBuilder editor: @escaping (FileDocumentConfiguration<Document>) -> Content
    ) {
        self.makeStore = { FileDocumentStore(make: newDocument) }
        self.content = { ($0 as? FileDocumentConfiguration<Document>).map(editor) }
        self.isViewer = false
    }

    /// Makes a document group that opens value-type documents to read, not
    /// to change.
    ///
    /// Its configuration's `isEditable` is `false` and its binding ignores
    /// writes. The File menu has only Open….
    ///
    /// - Parameters:
    ///   - documentType: The type of document to open.
    ///   - viewer: Builds the viewer for the open document.
    nonisolated public init(
        viewing documentType: Document.Type,
        @ViewBuilder viewer: @escaping (FileDocumentConfiguration<Document>) -> Content
    ) {
        self.makeStore = { FileDocumentStore<Document>(make: nil) }
        self.content = { ($0 as? FileDocumentConfiguration<Document>).map(viewer) }
        self.isViewer = true
    }
}

// MARK: - ReferenceFileDocument

extension DocumentGroup where Document: ReferenceFileDocument {
    /// Makes a document group that creates and edits reference-type
    /// documents.
    ///
    /// - Parameters:
    ///   - newDocument: Makes the object a new document starts as, called once
    ///     for each.
    ///   - editor: Builds the editor for the open document.
    @preconcurrency
    nonisolated public init(
        newDocument: @escaping @Sendable () -> Document,
        @ViewBuilder editor: @escaping (ReferenceFileDocumentConfiguration<Document>) -> Content
    ) {
        self.makeStore = { ReferenceDocumentStore(make: newDocument) }
        self.content = { ($0 as? ReferenceFileDocumentConfiguration<Document>).map(editor) }
        self.isViewer = false
    }

    /// Makes a document group that opens reference-type documents to read,
    /// not to change.
    ///
    /// - Parameters:
    ///   - documentType: The type of document to open.
    ///   - viewer: Builds the viewer for the open document.
    nonisolated public init(
        viewing documentType: Document.Type,
        @ViewBuilder viewer: @escaping (ReferenceFileDocumentConfiguration<Document>) -> Content
    ) {
        self.makeStore = { ReferenceDocumentStore<Document>(make: nil) }
        self.content = { ($0 as? ReferenceFileDocumentConfiguration<Document>).map(viewer) }
        self.isViewer = true
    }
}
