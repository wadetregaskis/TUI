//  🖥️ TUI — A Terminal UI framework for Swift
//  View+FileExporter.swift
//
//  SwiftUI's `fileExporter` for `Transferable` items, and the label of the
//  save panel's name field: a save panel TUI draws, and the write.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

// MARK: - The name field's label

extension View {
    /// Relabels the name field of the `fileExporter` save panels beneath this
    /// view.
    ///
    /// TUI's save panel shows it beside its name field on every platform;
    /// without one the field is labelled Save As:.
    ///
    /// - Parameter label: The field's new label; `nil` keeps the panel's own.
    nonisolated public func fileExporterFilenameLabel(_ label: Text?) -> some View {
        let source = label?.localization
        let resolved = label?.content
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = resolved
            $0.filenameLabelSource = source
        }
    }

    /// Relabels the name field of the save panels beneath this view, with a
    /// label looked up in the app's strings.
    ///
    /// - Parameter labelKey: The key of the localised label.
    nonisolated public func fileExporterFilenameLabel(_ labelKey: LocalizedStringKey) -> some View {
        let resolved = labelKey.resolvedLocalizedTitle
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = resolved.plain
            $0.filenameLabelSource = resolved.source
        }
    }

    /// Relabels the name field of the save panels beneath this view, with a
    /// label shown as written.
    ///
    /// - Parameter label: The field's new label.
    @_disfavoredOverload
    nonisolated public func fileExporterFilenameLabel<S: StringProtocol>(_ label: S) -> some View {
        let label = String(label)
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = label
            $0.filenameLabelSource = nil
        }
    }
}

// MARK: - The save panel's two shapes

extension FilePanelRequest {
    /// A save panel: a name, in a folder, for one file of `contentTypes`,
    /// offering `defaultFilename`, else Untitled, as a macOS save panel offers
    /// one: never an empty field, in which Save does nothing.
    static func save(contentTypes: [UTType], defaultFilename: String?) -> Self {
        let save = LocalizationService.shared.string(for: LocalizationKey.Button.save)
        var request = Self(
            purpose: .save(contentTypes: contentTypes),
            rule: FileChoiceRule(allowedContentTypes: contentTypes), title: save,
            defaultTitleKey: LocalizationKey.Button.save.rawValue, confirmationLabel: save,
            defaultConfirmationKey: LocalizationKey.Button.save.rawValue,
            startDirectory: defaultStartDirectory)
        request.defaultFilename =
            defaultFilename ?? LocalizationService.shared.string(for: LocalizationKey.FilePanel.untitled)
        request.usesUntitledDefaultFilename = (defaultFilename == nil)
        return request
    }

    /// A panel choosing the folder several files are saved into, each under
    /// its own name: a mover's panel, titled Save.
    static func saveInto() -> Self {
        let save = LocalizationService.shared.string(for: LocalizationKey.Button.save)
        return Self(
            purpose: .open(allowsMultipleSelection: false),
            rule: FileChoiceRule(allowedContentTypes: [.folder], choosesFiles: false), title: save,
            defaultTitleKey: LocalizationKey.Button.save.rawValue, confirmationLabel: save,
            defaultConfirmationKey: LocalizationKey.Button.save.rawValue,
            startDirectory: defaultStartDirectory,
            // It saves, though it picks a folder to do it.
            opensWithNewFolder: true)
    }
}

/// The names several exported files are given in the folder chosen for
/// them: each one's suggested name, else Untitled — a suggestion no file can
/// have too — with its type's extension, as ``SaveName/resolve(_:contentTypes:)``
/// gives one; and numbered as Finder numbers a copy it keeps beside the
/// original (`note.txt`, `note 2.txt`, `note 3.txt`) where the folder has the
/// name already, or a file saved before it in the same export took it. So an
/// export neither replaces a file nor fails on its own names: two items that
/// suggest one name, or the same documents exported twice, once ended at the
/// second file, with the first written.
enum ExportNames {
    static func names(
        _ suggested: [String?], contentTypes: [[UTType]], in folder: URL, language: String? = nil
    ) -> [String] {
        let untitled = LocalizationKey.FilePanel.untitled.word(in: language)
        // Lowercased: a Mac's disk does not tell two names apart by their
        // case alone, so neither does this.
        var taken: Set<String> = []
        return zip(suggested, contentTypes).map { suggestion, types in
            let name =
                suggestion.flatMap { SaveName.resolve($0, contentTypes: types) }
                ?? SaveName.resolve(untitled, contentTypes: types) ?? untitled
            let free = firstFree(name) { candidate in
                !taken.contains(candidate.lowercased())
                    && !FileManager.default.itemExists(atPath: folder.appendingPathComponent(candidate).path)
            }
            taken.insert(free.lowercased())
            return free
        }
    }

    /// `name`, or else the first of `name 2`, `name 3`, …, the number before
    /// the extension, that `isFree` takes.
    static func firstFree(_ name: String, isFree: (String) -> Bool) -> String {
        if isFree(name) { return name }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var number = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            if isFree(candidate) { return candidate }
            number += 1
        }
    }
}

/// Writing a file a save panel chose, off the main actor.
enum FileExportWrite {
    /// Writes `data` to `url`, atomically, replacing what is there: the panel
    /// asked before handing over a URL that exists.
    @concurrent
    static func write(_ data: Data, to url: URL) async -> Result<URL, any Error> {
        do {
            // Atomically where the platform can, which WASI cannot.
            try data.writeAtomicallyWherePossible(to: url)
            return .success(url)
        } catch {
            return .failure(error)
        }
    }

    /// Writes `items` into `folder`, each under its name, in order; the first
    /// failure ends the operation — an item of the name made since the names
    /// were chosen never replaced.
    @MainActor
    static func writeAll<Item>(
        _ items: [Item], named names: [String], into folder: URL,
        with writeOne: @MainActor (Item, String, URL) async -> Result<URL, any Error>
    ) async -> Result<[URL], any Error> {
        var written: [URL] = []
        for (item, name) in zip(items, names) {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.itemExists(atPath: url.path) {
                return .failure(CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path]))
            }
            switch await writeOne(item, name, url) {
            case .success(let url): written.append(url)
            case .failure(let error): return .failure(error)
            }
        }
        return .success(written)
    }
}

#if canImport(CoreTransferable)
    import CoreTransferable

    // MARK: - Transferable items

    extension View {
        /// Shows a save panel, so the user can write a `Transferable` item to
        /// a file.
        ///
        /// The panel shows while `isPresented` is `true` and `item` is not
        /// `nil`. Once the user saves, `isPresented` turns `false`, and then
        /// `onCompletion` is called. If the user cancels, `isPresented` turns
        /// `false` and `onCancellation` is called, never `onCompletion`.
        ///
        /// The panel is TUI's save panel, drawn as a sheet: a name field — Save As:, or
        /// the `fileExporterFilenameLabel(_:)` — offering `defaultFilename`, or
        /// the item's suggested file name, or Untitled, above the folder
        /// browser; Return in the field, or Save, saves. A name typed without
        /// the type's extension is given it. Saving over a file asks first.
        /// The item is exported through its `transferRepresentation` as the
        /// type its name's extension names, of `contentTypes` (or of the types
        /// it exports, when `contentTypes` is empty), and written atomically.
        ///
        /// Apple platforms only: `Transferable` is CoreTransferable's, which
        /// Linux and Windows do not have.
        ///
        /// - Parameters:
        ///   - isPresented: Whether the panel is showing; set to `false` as it
        ///     closes.
        ///   - item: The item to save; while it is `nil`, no panel shows.
        ///   - contentTypes: The types the user may save as. Empty, the
        ///     default, means every type the item's `transferRepresentation`
        ///     exports.
        ///   - defaultFilename: The name to offer.
        ///   - onCompletion: Called after the user saves, with where the file
        ///     went or the error that stopped it.
        ///   - onCancellation: Called if the panel closes without saving.
        @MainActor public func fileExporter<T: Transferable>(
            isPresented: Binding<Bool>, item: T?, contentTypes: [UTType] = [], defaultFilename: String? = nil,
            onCompletion: @escaping (Result<URL, any Error>) -> Void, onCancellation: @escaping () -> Void = {}
        ) -> some View {
            // The item is registered with a provider only when the panel needs
            // it — as it presents, and as it saves — not on every body.
            let shown = Binding<Bool>(
                get: { isPresented.wrappedValue && item != nil },
                set: { isPresented.wrappedValue = $0 })
            return FilePanelPresenter(
                content: self, isPresented: shown,
                request: {
                    let export = item.map { TransferableExport($0, contentTypes: contentTypes) }
                    return .save(
                        contentTypes: export?.contentTypes ?? contentTypes,
                        defaultFilename: defaultFilename ?? export?.suggestedFilename)
                },
                onChoose: { urls in
                    guard let item, let url = urls.first else { return }
                    let export = TransferableExport(item, contentTypes: contentTypes)
                    Task { @MainActor in
                        onCompletion(await export.write(to: url))
                    }
                },
                onCancel: onCancellation)
        }

        /// Shows a panel where the user chooses a folder to save several
        /// `Transferable` items into.
        ///
        /// The panel shows while `isPresented` is `true` and `items` is not
        /// empty. Once the user chooses, `isPresented` turns `false`, and then
        /// `onCompletion` is called. If the user cancels, `isPresented` turns
        /// `false` and `onCancellation` is called, never `onCompletion`.
        ///
        /// The panel is TUI's folder chooser, drawn as a sheet and titled Save; each
        /// item is saved into it under its suggested file name, or Untitled,
        /// with its type's extension — numbered, `note 2.txt`, where the folder
        /// has the name already or an item before it took it, so nothing is
        /// replaced. The items are written in order, and the first that cannot
        /// be ends the operation with its error.
        ///
        /// Apple platforms only, as ``fileExporter(isPresented:item:contentTypes:defaultFilename:onCompletion:onCancellation:)``.
        ///
        /// - Parameters:
        ///   - isPresented: Whether the panel is showing; set to `false` as it
        ///     closes.
        ///   - items: The items to save, one file each; while there are none,
        ///     no panel shows.
        ///   - contentTypes: The types the items may be saved as. Empty, the
        ///     default, means the types each item's `transferRepresentation`
        ///     exports.
        ///   - onCompletion: Called after the user chooses, with where the
        ///     files went or the error that stopped them.
        ///   - onCancellation: Called if the panel closes without a choice.
        @MainActor public func fileExporter<C: Collection, T: Transferable>(
            isPresented: Binding<Bool>, items: C, contentTypes: [UTType] = [],
            onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void = {}
        ) -> some View where T == C.Element {
            let shown = Binding<Bool>(
                get: { isPresented.wrappedValue && !items.isEmpty },
                set: { isPresented.wrappedValue = $0 })
            return FilePanelPresenter(
                content: self, isPresented: shown, request: { .saveInto() },
                onChooseWithLanguage: { folders, language in
                    guard let folder = folders.first else { return }
                    let exports = items.map { TransferableExport($0, contentTypes: contentTypes) }
                    let names = ExportNames.names(
                        exports.map(\.suggestedFilename), contentTypes: exports.map(\.contentTypes),
                        in: folder, language: language)
                    Task { @MainActor in
                        onCompletion(await TransferableExport.write(exports, named: names, into: folder))
                    }
                },
                onCancel: onCancellation)
        }
    }

    /// A `Transferable` item to export, made ready before its panel shows:
    /// registered with an item provider, which knows the types the item
    /// exports as and the name it suggests, and loads its data.
    ///
    /// Through `NSItemProvider` rather than `Transferable.exported(as:)`, which
    /// is macOS 15.2's, where TUI runs on macOS 15.0 (registering a
    /// `Transferable` is macOS 13's).
    nonisolated struct TransferableExport {
        /// The provider the item is registered with. Only read, and only
        /// asked to load.
        private let provider: NSItemProvider

        /// The types the file can be saved as: the caller's, else the ones
        /// the item exports as.
        let contentTypes: [UTType]

        /// The file name the item suggests, if any.
        let suggestedFilename: String?

        init<T: Transferable>(_ item: T, contentTypes: [UTType]) {
            let provider = NSItemProvider()
            // The provider takes the item as a `@Sendable` autoclosure, which
            // it may call on a queue of its own when it loads the data: the
            // item is `Sendable`, as every `Transferable` is.
            provider.register(item)
            self.provider = provider
            self.contentTypes = contentTypes.isEmpty ? provider.registeredContentTypes : contentTypes
            // An empty suggestion is none: the panel offers Untitled instead.
            self.suggestedFilename = provider.suggestedName.flatMap { $0.isEmpty ? nil : $0 }
        }

        /// The item exported as the type `url`'s name names and written there.
        @MainActor func write(to url: URL) async -> Result<URL, any Error> {
            guard let type = SaveName.type(for: url.lastPathComponent, among: contentTypes) else {
                return .failure(CocoaError(.fileWriteUnsupportedScheme))
            }
            do {
                return await FileExportWrite.write(try await data(as: type), to: url)
            } catch {
                return .failure(error)
            }
        }

        /// The item's data as `type`.
        @MainActor private func data(as type: UTType) async throws -> Data {
            try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadDataRepresentation(for: type) { data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    }
                }
            }
        }

        /// Writes `exports` into `folder`, each under its name, in order; the
        /// first failure ends the operation — an item of the name made since
        /// the names were chosen (``ExportNames``) one, never replaced.
        @MainActor static func write(
            _ exports: [Self], named names: [String], into folder: URL
        ) async -> Result<[URL], any Error> {
            await FileExportWrite.writeAll(exports, named: names, into: folder) { export, _, url in
                await export.write(to: url)
            }
        }
    }
#endif
