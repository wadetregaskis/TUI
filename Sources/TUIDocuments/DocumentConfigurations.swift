//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentConfigurations.swift
//
//  What a `DocumentGroup` hands its editor or viewer, and what the views inside
//  it can read of the document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

// MARK: - FileDocumentConfiguration

/// An open value-type document, with its file and whether it can be changed.
///
/// A ``DocumentGroup`` of value-type documents hands one to its editor or
/// viewer, which reads and changes the document through it.
public struct FileDocumentConfiguration<Document: FileDocument> {
    /// The document, as it stands.
    ///
    /// Setting a new value marks the document as having changes for later
    /// saving and to prompt before they are lost. In a viewer, or for a file
    /// that cannot be written, it is ignored.
    @Binding public var document: Document

    /// Where the document is saved, or `nil` if it has never been saved.
    public var fileURL: URL?

    /// Whether the document can be changed: `false` in a viewer and for a file
    /// that cannot be written.
    public var isEditable: Bool

    /// The format the document is in, which an editor that converts the
    /// document sets. It is TUI's own: SwiftUI's configuration has no such
    /// property.
    ///
    /// Setting this to another type in ``FileDocument/writableContentTypes``
    /// marks the document as edited, and makes Save As… propose the new
    /// type's filename extension. Save then asks first, and writes the
    /// document beside its file under that extension, `settings.plist` as
    /// `settings.json`, which becomes the document's file. It asks before
    /// replacing a file already at that name, and afterwards whether to keep
    /// the original or move it to the Trash. A type the document can't write
    /// is ignored, and so is any type in a document that can't be edited.
    @Binding public var contentType: UTType

    /// Module-made, as SwiftUI's has no public initialiser.
    init(document: Binding<Document>, fileURL: URL?, isEditable: Bool, contentType: Binding<UTType>) {
        self._document = document
        self.fileURL = fileURL
        self.isEditable = isEditable
        self._contentType = contentType
    }
}

// MARK: - ReferenceFileDocumentConfiguration

/// An open reference-type document, with its file and whether it can be
/// changed.
///
/// A ``DocumentGroup`` of reference-type documents hands one to its editor or
/// viewer.
@MainActor
@preconcurrency
public struct ReferenceFileDocumentConfiguration<Document: ReferenceFileDocument> {
    /// The document object.
    ///
    /// `$document` makes a binding to one of its properties
    /// (`file.$document.text`), which ignores writes where ``isEditable`` is
    /// `false`.
    @ReferenceFileDocumentObject public var document: Document

    /// Where the document is saved, or `nil` if it has never been saved.
    public var fileURL: URL?

    /// Whether the document can be changed: `false` in a viewer and for a file
    /// that cannot be written.
    public var isEditable: Bool

    /// The format the document is in, which an editor that converts the
    /// document sets. It is TUI's own: SwiftUI's configuration has no such
    /// property.
    ///
    /// Setting this to another type in ``ReferenceFileDocument/writableContentTypes``
    /// marks the document as edited, and makes Save As… propose the new
    /// type's filename extension. Save then asks first, and writes the
    /// document beside its file under that extension, `settings.plist` as
    /// `settings.json`, which becomes the document's file. It asks before
    /// replacing a file already at that name, and afterwards whether to keep
    /// the original or move it to the Trash. A type the document can't write
    /// is ignored, and so is any type in a document that can't be edited.
    @Binding public var contentType: UTType

    /// Module-made, as SwiftUI's has no public initialiser.
    init(
        document: ReferenceFileDocumentObject<Document>, fileURL: URL?, isEditable: Bool,
        contentType: Binding<UTType>
    ) {
        self._document = document
        self.fileURL = fileURL
        self.isEditable = isEditable
        self._contentType = contentType
    }
}

/// What ``ReferenceFileDocumentConfiguration/document`` is wrapped in, and what
/// its `$document` is: a way to bindings to the document's properties.
///
/// SwiftUI's is `@ObservedObject`, and its `$document` an `ObservedObject.Wrapper`,
/// which TUI declares only for the compile error that points at `@Observable`
/// (`ObservedObject` in TUIFoundation), and which has a wrapped object of its own
/// to watch where this one's group watches it. It spells the same at a use:
/// `file.$document.text` is a binding either way.
@propertyWrapper
@dynamicMemberLookup
@MainActor
public struct ReferenceFileDocumentObject<ObjectType: AnyObject> {
    /// The document.
    public var wrappedValue: ObjectType

    /// What a binding's writes go through: whether they count, and saying so.
    private let write: @MainActor (() -> Void) -> Void

    /// `wrappedValue`, with `write` around each of its bindings' writes.
    init(wrappedValue: ObjectType, write: @escaping @MainActor (() -> Void) -> Void) {
        self.wrappedValue = wrappedValue
        self.write = write
    }

    /// `$document`.
    public var projectedValue: Self { self }

    /// A binding to one of the document's properties.
    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, Subject>) -> Binding<Subject> {
        let object = wrappedValue
        let write = write
        return Binding(
            get: { object[keyPath: keyPath] },
            set: { value in write { object[keyPath: keyPath] = value } })
    }
}

// MARK: - DocumentConfiguration

/// The properties of an open document, whichever kind it is.
public struct DocumentConfiguration: Sendable, Equatable {
    /// Whether the document can be changed.
    public let isEditable: Bool

    /// Where the document is saved, or `nil` if it has never been saved.
    public let fileURL: URL?

    /// The format the document is in: the type it was read as or last saved
    /// as, or the one its editor has since set. It is TUI's own: SwiftUI's
    /// configuration has no such property.
    public let contentType: UTType
}

extension EnvironmentValues {
    private struct DocumentConfigurationKey: EnvironmentKey {
        static let defaultValue: DocumentConfiguration? = nil
    }

    /// The configuration of the document this view is in, or `nil` outside a
    /// ``DocumentGroup``, and while one shows no document.
    public internal(set) var documentConfiguration: DocumentConfiguration? {
        get { self[DocumentConfigurationKey.self] }
        set { self[DocumentConfigurationKey.self] = newValue }
    }
}
