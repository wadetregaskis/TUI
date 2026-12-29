//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentActions.swift
//
//  SwiftUI's `newDocument` and `openDocument` environment actions.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Starts a new document, from a view inside a ``DocumentGroup``.
///
/// SwiftUI's opens a window. Here there is one document at a time, so it
/// replaces the one open, after asking about any unsaved changes
/// (``DocumentGroup``). It does nothing outside a `DocumentGroup`, and for a
/// document of another type than the group's.
public struct NewDocumentAction: Sendable, Equatable {
    /// The document scene this acts on, if there is one.
    let session: DocumentSession?

    /// Starts a new, unsaved document with the contents you give it.
    ///
    /// - Parameter newDocument: The new document's contents.
    @preconcurrency
    @MainActor
    public func callAsFunction<D: FileDocument>(_ newDocument: @autoclosure @escaping @Sendable () -> D) {
        guard let session, let store = session.store as? FileDocumentStore<D> else { return }
        session.new { store.replaceDocument(with: newDocument()) }
    }

    /// Starts a new, unsaved reference document that `newDocument` makes.
    ///
    /// - Parameter newDocument: Makes the new document.
    @preconcurrency
    @MainActor
    public func callAsFunction<D: ReferenceFileDocument>(_ newDocument: @escaping @Sendable () -> D) {
        guard let session, let store = session.store as? ReferenceDocumentStore<D> else { return }
        session.new { store.replaceDocument(with: newDocument()) }
    }

    /// Starts a new document of the given content type, from the
    /// `newDocument` the group was declared with: what it saves as, unless the
    /// save panel is told otherwise.
    ///
    /// - Parameter contentType: The type of the new document.
    @preconcurrency
    @MainActor
    public func callAsFunction(contentType: UTType) {
        session?.new(contentType: contentType)
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.session === rhs.session
    }
}

/// Opens a document that is saved in a file, from a view inside a
/// ``DocumentGroup``.
///
/// SwiftUI's opens a window. Here there is one document at a time, so it
/// replaces the one open, after asking about any unsaved changes
/// (``DocumentGroup``).
public struct OpenDocumentAction: Sendable, Equatable {
    /// The document scene this acts on, if there is one.
    let session: DocumentSession?

    /// Opens the document at `url`.
    ///
    /// - Parameter url: The file to open. A symbolic link opens its target,
    ///   which is then the document's file, so a save replaces the target and
    ///   leaves the link.
    /// - Throws: Whatever reading it threw, leaving the document open as it was;
    ///   `CocoaError(.fileReadCorruptFile)` for a folder, unless the document
    ///   reads one (a package type); `CocoaError(.fileReadNoSuchFile)` for a
    ///   link that leads nowhere;
    ///   `CancellationError` where the person chose Cancel or cancelled saving
    ///   the changes; `CocoaError(.featureUnsupported)` outside a
    ///   ``DocumentGroup``.
    @MainActor
    public func callAsFunction(at url: URL) async throws {
        guard let session else { throw CocoaError(.featureUnsupported) }
        try await session.open(url)
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.session === rhs.session
    }
}

extension EnvironmentValues {
    private struct NewDocumentKey: EnvironmentKey {
        static let defaultValue = NewDocumentAction(session: nil)
    }

    /// Starts a new document in the app's ``DocumentGroup``.
    public internal(set) var newDocument: NewDocumentAction {
        get { self[NewDocumentKey.self] }
        set { self[NewDocumentKey.self] = newValue }
    }

    private struct OpenDocumentKey: EnvironmentKey {
        static let defaultValue = OpenDocumentAction(session: nil)
    }

    /// Opens a saved document in the app's ``DocumentGroup``.
    public internal(set) var openDocument: OpenDocumentAction {
        get { self[OpenDocumentKey.self] }
        set { self[OpenDocumentKey.self] = newValue }
    }
}
