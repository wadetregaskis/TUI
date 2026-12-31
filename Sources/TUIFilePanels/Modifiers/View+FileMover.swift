//  🖥️ TUI — A Terminal UI framework for Swift
//  View+FileMover.swift
//
//  SwiftUI's four `fileMover` modifiers: a panel TUI draws to choose a
//  folder, and the move into it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

extension View {
    /// Shows a panel where the user chooses a folder to move a file into.
    ///
    /// The panel shows while `isPresented` is `true` and `file` is not `nil`.
    /// Once the user chooses, `isPresented` turns `false`, and then
    /// `onCompletion` is called. If the user cancels, `isPresented` turns
    /// `false` and `onCompletion` is never called.
    ///
    /// The panel is the one `fileImporter` presents, titled Move, choosing a
    /// folder: the files in it are dimmed, Return opens a folder, and Move moves
    /// the file into the folder selected, or into the folder shown when none
    /// is. It opens on the folder that holds the file; once a move has been
    /// made through this view, on the folder moved into, as every file panel
    /// opens on the folder of its last choice (and a macOS panel on the
    /// folder used last); `fileDialogDefaultDirectory(_:)` names one before
    /// both. The move is `FileManager.moveItem(at:to:)`, done off the main
    /// actor; `onCompletion` is handed the file's new URL, or the error — an
    /// item of the same name already in the folder is one,
    /// `CocoaError.fileWriteFileExists`. Moving a file to the folder it is in
    /// already is a success that moves nothing.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - file: The file to move; while it is `nil`, no panel shows.
    ///   - onCompletion: Called after the user chooses, with the file's new
    ///     URL or the error that stopped the move.
    @MainActor public func fileMover(
        isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, any Error>) -> Void
    ) -> some View {
        fileMoverPanel(
            isPresented: isPresented, files: file.map { [$0] } ?? [],
            onCompletion: { result in onCompletion(result.map { $0[0] }) }, onCancellation: {})
    }

    /// Shows a panel where the user chooses a folder to move a file into,
    /// and says when the user cancels.
    ///
    /// The same as ``fileMover(isPresented:file:onCompletion:)``, and
    /// `onCancellation` is called once the panel has gone without a choice.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - file: The file to move; while it is `nil`, no panel shows.
    ///   - onCompletion: Called after the user chooses, with the file's new
    ///     URL or the error that stopped the move.
    ///   - onCancellation: Called if the panel closes without a choice.
    @MainActor public func fileMover(
        isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, any Error>) -> Void,
        onCancellation: @escaping () -> Void
    ) -> some View {
        fileMoverPanel(
            isPresented: isPresented, files: file.map { [$0] } ?? [],
            onCompletion: { result in onCompletion(result.map { $0[0] }) }, onCancellation: onCancellation)
    }

    /// Shows a panel where the user chooses a folder to move several files
    /// into.
    ///
    /// The panel shows while `isPresented` is `true` and `files` is not empty.
    /// Once the user chooses, `isPresented` turns `false`, and then
    /// `onCompletion` is called. If the user cancels, `isPresented` turns
    /// `false` and `onCompletion` is never called.
    ///
    /// The files move one after another, in the collection's order; the first
    /// that cannot be moved ends the operation with its error, and the ones
    /// before it stay where they were moved.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - files: The files to move; while there are none, no panel shows.
    ///   - onCompletion: Called after the user chooses, with the files' new
    ///     URLs or the error that stopped the move.
    @MainActor public func fileMover<C: Collection>(
        isPresented: Binding<Bool>, files: C, onCompletion: @escaping (Result<[URL], any Error>) -> Void
    ) -> some View where C.Element == URL {
        fileMoverPanel(
            isPresented: isPresented, files: Array(files), onCompletion: onCompletion, onCancellation: {})
    }

    /// Shows a panel where the user chooses a folder to move several files
    /// into, and says when the user cancels.
    ///
    /// The same as ``fileMover(isPresented:files:onCompletion:)``, and
    /// `onCancellation` is called once the panel has gone without a choice.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel is showing; set to `false` as it
    ///     closes.
    ///   - files: The files to move; while there are none, no panel shows.
    ///   - onCompletion: Called after the user chooses, with the files' new
    ///     URLs or the error that stopped the move.
    ///   - onCancellation: Called if the panel closes without a choice.
    @MainActor public func fileMover<C: Collection>(
        isPresented: Binding<Bool>, files: C, onCompletion: @escaping (Result<[URL], any Error>) -> Void,
        onCancellation: @escaping () -> Void
    ) -> some View where C.Element == URL {
        fileMoverPanel(
            isPresented: isPresented, files: Array(files), onCompletion: onCompletion,
            onCancellation: onCancellation)
    }

    /// The four movers' one presentation: a panel choosing a folder, shown only
    /// while there are files to move, and the move into the folder chosen.
    @MainActor private func fileMoverPanel(
        isPresented: Binding<Bool>, files: [URL], onCompletion: @escaping (Result<[URL], any Error>) -> Void,
        onCancellation: @escaping () -> Void
    ) -> some View {
        // Shown only with files to move, as SwiftUI documents; the app's
        // binding is cleared as it is for any other dismissal.
        let shown = Binding<Bool>(
            get: { isPresented.wrappedValue && !files.isEmpty },
            set: { isPresented.wrappedValue = $0 })
        return FilePanelPresenter(
            content: self, isPresented: shown,
            request: {
                let move = LocalizationService.shared.string(for: LocalizationKey.FilePanel.move)
                return FilePanelRequest(
                    purpose: .open(allowsMultipleSelection: false),
                    rule: FileChoiceRule(allowedContentTypes: [.folder], choosesFiles: false), title: move,
                    defaultTitleKey: LocalizationKey.FilePanel.move.rawValue, confirmationLabel: move,
                    defaultConfirmationKey: LocalizationKey.FilePanel.move.rawValue,
                    // Until a choice is made through this view, which the
                    // presenter opens on instead.
                    startDirectory: files.first?.deletingLastPathComponent() ?? FilePanelRequest.defaultStartDirectory,
                    // Where to move something is often a folder that isn't
                    // there yet, as in the Finder's Move To. An importer of
                    // folders chooses among what exists, and has none.
                    opensWithNewFolder: true)
            },
            onChoose: { folders in
                guard let folder = folders.first else { return }
                Task { @MainActor in
                    onCompletion(await FileMove.move(files, into: folder))
                }
            },
            onCancel: onCancellation)
    }
}

/// Moving files into a folder a mover chose.
enum FileMove {
    /// Moves `files` into `folder`, in order, off the main actor.
    ///
    /// - Returns: The files' new URLs, or the first error, which ends the
    ///   operation: the files moved before it stay moved.
    @concurrent
    static func move(_ files: [URL], into folder: URL) async -> Result<[URL], any Error> {
        var moved: [URL] = []
        for file in files {
            let destination = folder.appendingPathComponent(file.lastPathComponent)
            // Already there: nothing to move, and `moveItem` would refuse.
            if FolderPath.equals(destination.panelStandardized.path, file.panelStandardized.path) {
                moved.append(file)
                continue
            }
            do {
                try FileManager.default.moveItem(at: file, to: destination)
                moved.append(destination)
            } catch {
                return .failure(error)
            }
        }
        return .success(moved)
    }
}
