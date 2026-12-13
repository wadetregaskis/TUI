//  🖥️ TUI — A Terminal UI framework for Swift
//  View+FileImporter.swift
//
//  SwiftUI's three `fileImporter` modifiers: an open panel TUI draws, in
//  a sheet.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension View {
    /// Shows an open panel, so the user can choose a file that already
    /// exists.
    ///
    /// The panel shows while `isPresented` is `true`. Once the user chooses,
    /// `isPresented` turns `false`, and then `onCompletion` is called. If the
    /// user cancels, `isPresented` turns `false` and `onCompletion` is never
    /// called.
    ///
    /// The panel is one TUI draws in a sheet, as SwiftUI presents
    /// the system's open panel: the items of a folder in a table, folders first,
    /// the ones of a type `allowedContentTypes` does not name dimmed. Return
    /// or a double-click opens a folder or chooses a file; Backspace goes
    /// to the enclosing folder, `~` to the home folder; Escape cancels. It
    /// opens on the process's working directory, the folder its user started
    /// it from, then on the folder of the last choice made through this
    /// modifier.
    ///
    /// The panel browses the file system of the machine the app runs on — over
    /// `ssh`, the remote machine's, not the user's own.
    ///
    /// ```swift
    /// @State private var importing = false
    ///
    /// Button("Choose templates directory") { importing = true }
    ///     .fileImporter(isPresented: $importing, allowedContentTypes: [.directory]) { result in
    ///         if case .success(let directory) = result { useTemplates(at: directory) }
    ///     }
    /// ```
    ///
    /// The URL is a plain file URL. Apple's documentation asks for
    /// `startAccessingSecurityScopedResource()` around its use, which a sandboxed
    /// macOS app needs; the call is harmless here on macOS (it returns `true`),
    /// and the Foundation of Linux and Windows has no such method, so code
    /// shared with them keeps it inside `#if canImport(Darwin)`.
    ///
    /// - Note: The panel reads `allowedContentTypes` as it opens. A change
    ///   while it is up waits for the next time it opens.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - allowedContentTypes: The types of file the user may choose.
    ///   - onCompletion: Called after the user chooses, with the file's URL or
    ///     the error that stopped it.
    nonisolated public func fileImporter(
        isPresented: Binding<Bool>, allowedContentTypes: [UTType],
        onCompletion: @escaping (Result<URL, any Error>) -> Void
    ) -> some View {
        fileImporterPanel(
            isPresented: isPresented, allowedContentTypes: allowedContentTypes, allowsMultipleSelection: false,
            onChoose: { urls in
                if let url = urls.first { onCompletion(.success(url)) }
            }, onCancellation: {})
    }

    /// Shows an open panel, so the user can choose one or more files that
    /// already exist.
    ///
    /// The panel shows while `isPresented` is `true`. Once the user chooses,
    /// `isPresented` turns `false`, and then `onCompletion` is called. If the
    /// user cancels, `isPresented` turns `false` and `onCompletion` is never
    /// called.
    ///
    /// The panel is the one ``fileImporter(isPresented:allowedContentTypes:onCompletion:)``
    /// presents; with `allowsMultipleSelection`, Space adds the item under the
    /// cursor to the selection (and takes it out again), and Return on a
    /// selected item, or the confirmation button, chooses the whole selection.
    ///
    /// - Note: The panel reads `allowedContentTypes` and
    ///   `allowsMultipleSelection` as it opens. A change while it is up waits
    ///   for the next time it opens.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - allowedContentTypes: The types of file the user may choose.
    ///   - allowsMultipleSelection: Whether the user may choose several files
    ///     at once.
    ///   - onCompletion: Called after the user chooses, with the files' URLs
    ///     or the error that stopped them.
    nonisolated public func fileImporter(
        isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void
    ) -> some View {
        fileImporterPanel(
            isPresented: isPresented, allowedContentTypes: allowedContentTypes,
            allowsMultipleSelection: allowsMultipleSelection, onChoose: { onCompletion(.success($0)) },
            onCancellation: {})
    }

    /// Shows an open panel, so the user can choose one or more files that
    /// already exist, and says when the user cancels.
    ///
    /// The same as ``fileImporter(isPresented:allowedContentTypes:allowsMultipleSelection:onCompletion:)``,
    /// and `onCancellation` is called once the panel has gone without a choice:
    /// Cancel, Escape, or the app setting `isPresented` to `false` itself.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - allowedContentTypes: The types of file the user may choose.
    ///   - allowsMultipleSelection: Whether the user may choose several files
    ///     at once.
    ///   - onCompletion: Called after the user chooses, with the files' URLs
    ///     or the error that stopped them.
    ///   - onCancellation: Called if the panel closes without a choice.
    nonisolated public func fileImporter(
        isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void
    ) -> some View {
        fileImporterPanel(
            isPresented: isPresented, allowedContentTypes: allowedContentTypes,
            allowsMultipleSelection: allowsMultipleSelection, onChoose: { onCompletion(.success($0)) },
            onCancellation: onCancellation)
    }

    /// The three importers' one presentation.
    nonisolated private func fileImporterPanel(
        isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
        onChoose: @escaping ([URL]) -> Void, onCancellation: @escaping () -> Void
    ) -> some View {
        FilePanelPresenter(
            content: self, isPresented: isPresented,
            request: {
                let open = LocalizationService.shared.string(for: LocalizationKey.FilePanel.open)
                return FilePanelRequest(
                    purpose: .open(allowsMultipleSelection: allowsMultipleSelection),
                    rule: FileChoiceRule(allowedContentTypes: allowedContentTypes), title: open,
                    defaultTitleKey: LocalizationKey.FilePanel.open.rawValue, confirmationLabel: open,
                    defaultConfirmationKey: LocalizationKey.FilePanel.open.rawValue,
                    startDirectory: FilePanelRequest.defaultStartDirectory)
            },
            onChoose: onChoose, onCancel: onCancellation)
    }
}
