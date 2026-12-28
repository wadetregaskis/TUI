//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelPresenter.swift
//
//  The modifier every file panel is presented through: a sheet holding the
//  panel while the binding is true, and the panel's end turned into the
//  caller's callbacks in SwiftUI's order.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIPresentation

/// Presents a ``FilePanel`` in a sheet while `isPresented` is true, and turns
/// how it ends into the caller's callbacks.
///
/// SwiftUI's order: when the user chooses, `isPresented` is set to `false`
/// and then `onChoose` is called; when the panel is dismissed any other way —
/// Cancel, Escape, or the app clearing the binding — `isPresented` is false
/// and `onCancel` is called instead, once, after the sheet has gone.
///
/// Each presentation's request is made in the frame the sheet is presented, after
/// that frame's effects have run, with the
/// `fileDialog` customisations the environment holds then
/// (``FileDialogCustomization``). It opens on, in order: the folder kept
/// under its `fileDialogCustomizationID(_:)`, the `fileDialogDefaultDirectory(_:)`,
/// the folder of the last choice made through this view, and the request's
/// own start folder.
struct FilePanelPresenter<Content: View> {
    let content: Content
    let isPresented: Binding<Bool>

    /// What the panel is asked for, made when it is presented: a request
    /// changed while the panel is up applies the next time, as SwiftUI's does.
    let request: () -> FilePanelRequest

    /// The user chose these URLs; `isPresented` is already false.
    let onChoose: ([URL], String?) -> Void

    /// The panel was dismissed without a choice.
    let onCancel: () -> Void

    init(
        content: Content, isPresented: Binding<Bool>,
        request: @escaping () -> FilePanelRequest,
        onChoose: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void
    ) {
        self.content = content
        self.isPresented = isPresented
        self.request = request
        self.onChoose = { urls, _ in onChoose(urls) }
        self.onCancel = onCancel
    }

    init(
        content: Content, isPresented: Binding<Bool>,
        request: @escaping () -> FilePanelRequest,
        onChooseWithLanguage: @escaping ([URL], String?) -> Void, onCancel: @escaping () -> Void
    ) {
        self.content = content
        self.isPresented = isPresented
        self.request = request
        self.onChoose = onChooseWithLanguage
        self.onCancel = onCancel
    }

    /// What one presentation has to remember past the frame that ends it: a
    /// reference, since the sheet's dismissal callback reads it after the
    /// choice was made.
    @State private var session = Session()

    /// Whether the sheet is up: `isPresented`, one walk later. An `onChange` of the
    /// presentation can change what the panel is asked for, and it runs after the
    /// walk that saw the binding turn true. So this is written beside it, and the
    /// frame's next walk, which the write asks for, builds the panel with what the
    /// app says by then. The panel seeds its state from the request, and keeps it,
    /// so it can't be built from the first walk's and corrected in the second's.
    @State private var isSheetUp = false

    /// The locale the panel writes its sizes and dates in.
    @Environment(\.locale) private var locale
    @Environment(\.stringLanguage) private var stringLanguage

    /// What the `fileDialog` modifiers above have set.
    @Environment(\.fileDialogCustomization) private var customization

    /// The store a `fileDialogCustomizationID(_:)` keeps a panel's state in.
    @Environment(\.defaultAppStorage) private var defaultAppStorage

    private final class Session {
        /// Whether this presentation ended in a choice.
        var chose = false
        /// The folder the last choice was made in.
        var lastDirectory: URL?
        /// The request this presentation was made with.
        var current: FilePanelRequest?
        /// The last locale and language applied to `current`, so live changes
        /// while the sheet is open update its chrome words and browser rule.
        var lastLocale: Locale?
        var lastLanguage: String?
    }

    @MainActor @ViewBuilder var body: some View {
        content
            .environment(\.fileDialogCustomizationSink, nil)
            .sheet(isPresented: sheetBinding, onDismiss: dismissed) {
                // Built only while the sheet is presented, so the request is
                // made when it is.
                let req = currentRequest()
                let sizeKeys = FilePanelRequest.sizeStorageKeys(for: customization.customizationID, isSave: req.isSave)
                let storedW = store.entry(forKey: sizeKeys.width, as: Int.self).value
                let storedH = store.entry(forKey: sizeKeys.height, as: Int.self).value
                FilePanel(request: req, finish: finish)
                    .presentationSizing(.filePanel)
                    .presentationPersistedSize(width: storedW, height: storedH) { newW, newH in
                        // Only what the user has set: an axis not dragged keeps
                        // following the terminal.
                        if let newW { store.setValue(newW, forKey: sizeKeys.width) }
                        if let newH { store.setValue(newH, forKey: sizeKeys.height) }
                    } onResetSize: {
                        // Put back at its own size, it follows the terminal again.
                        store.removeValue(forKey: sizeKeys.width)
                        store.removeValue(forKey: sizeKeys.height)
                    }
            }
            .onChange(of: isPresented.wrappedValue, initial: true) { _, presented in
                isSheetUp = presented
            }
    }

    /// `isPresented`, but true only once ``isSheetUp`` has caught up with it, as
    /// this body read it: the `onChange` outside the sheet writes it before the
    /// sheet is drawn, in the same walk, ahead of that frame's other effects.
    @MainActor private var sheetBinding: Binding<Bool> {
        let isUp = isSheetUp
        return Binding(get: { isPresented.wrappedValue && isUp }, set: { isPresented.wrappedValue = $0 })
    }

    /// The request this presentation was made with: made the first time the
    /// sheet's content is built, and kept until it is dismissed.
    @MainActor private func currentRequest() -> FilePanelRequest {
        if var current = session.current {
            if session.lastLocale != locale || session.lastLanguage != stringLanguage {
                Self.applyLocalization(locale: locale, stringLanguage: stringLanguage, to: &current)
                Self.applyLocalizedCustomizations(customization, to: &current)
                session.lastLocale = locale
                session.lastLanguage = stringLanguage
                session.current = current
            }
            return current
        }
        var made = request()
        Self.applyLocalization(locale: locale, stringLanguage: stringLanguage, to: &made)
        if made.usesUntitledDefaultFilename {
            made.defaultFilename = filePanelWord(LocalizationKey.FilePanel.untitled, in: stringLanguage)
        }
        Self.apply(customization, to: &made)
        // Passed over once it has gone, as a folder kept under an identifier
        // is (``keptDirectory()``): the panel opened on "can't be opened".
        if let lastDirectory = session.lastDirectory, customization.defaultDirectory == nil,
            Self.isFolder(lastDirectory.path)
        {
            made.startDirectory = lastDirectory
        }
        if let keptDirectory = keptDirectory() {
            made.startDirectory = keptDirectory
        }
        let hiddenKey = FilePanelRequest.showsHiddenFilesStorageKey(for: customization.customizationID)
        if let storedHidden = store.entry(forKey: hiddenKey, as: Bool.self).value {
            made.showsHiddenFiles = storedHidden
        }
        made.viewModeKey = FilePanelViewMode.storageKey(for: customization.customizationID)
        made.previewKey = FilePanelPreviewVisibility.storageKey(for: customization.customizationID)
        made.showsHiddenFilesKey = hiddenKey
        session.lastLocale = locale
        session.lastLanguage = stringLanguage
        session.current = made
        return made
    }

    @MainActor private static func applyLocalization(
        locale: Locale, stringLanguage: String?, to request: inout FilePanelRequest
    ) {
        request.rule.locale = locale
        request.rule.stringLanguage = stringLanguage
        if let titleKey = request.defaultTitleKey {
            request.title = LocalizationService.shared.frameworkReading(titleKey, in: stringLanguage).text
        }
        if let confirmKey = request.defaultConfirmationKey {
            request.confirmationLabel = LocalizationService.shared.frameworkReading(confirmKey, in: stringLanguage).text
        }
    }

    @MainActor private static func applyLocalizedCustomizations(
        _ customization: FileDialogCustomization, to request: inout FilePanelRequest
    ) {
        let language = request.rule.stringLanguage
        let locale = request.rule.locale
        if let message = customization.message {
            request.message = customization.messageSource?.relocalizedWords(language: language, locale: locale)
                ?? message
        }
        if let label = customization.confirmationLabel {
            request.confirmationLabel = customization.confirmationLabelSource?.relocalizedWords(
                language: language, locale: locale) ?? label
        }
        if let label = customization.filenameLabel {
            request.filenameLabel = customization.filenameLabelSource?.relocalizedWords(
                language: language, locale: locale) ?? label
        }
    }

    /// `customization` applied to `request`: the words, the default folder,
    /// the browsing options, the URL test, how links are handed back, and
    /// whether the type pop-up and the remote-machine notice show.
    @MainActor static func apply(_ customization: FileDialogCustomization, to request: inout FilePanelRequest) {
        applyLocalizedCustomizations(customization, to: &request)
        if let folder = customization.defaultDirectory { request.startDirectory = folder }
        request.showsHiddenFiles = customization.browserOptions.contains(.includeHiddenFiles)
        request.rule.enumeratesPackages = customization.browserOptions.contains(.enumeratePackages)
        request.rule.urlEnabled = customization.urlEnabled?.predicate
        request.resolvesSymbolicLinks = !customization.importsUnresolvedAliases
        request.contentTypePicker = customization.contentTypePicker
        request.remoteNotice = customization.remoteNotice
    }

    @MainActor private func finish(_ outcome: FilePanelOutcome) {
        keep(outcome.ending)
        switch outcome {
        case .chose(let urls, let ending):
            session.chose = true
            session.lastDirectory = ending.directory
            isPresented.wrappedValue = false
            onChoose(urls, stringLanguage)
        case .cancelled:
            isPresented.wrappedValue = false
        }
    }

    /// The sheet has gone: a cancellation, unless the panel chose.
    @MainActor private func dismissed() {
        let chose = session.chose
        session.chose = false
        session.current = nil
        session.lastLocale = nil
        session.lastLanguage = nil
        if !chose { onCancel() }
    }

    // MARK: - fileDialogCustomizationID

    /// The store the panel's state is kept in.
    @MainActor private var store: any StorageBackend {
        defaultAppStorage?.store ?? StorageDefaults.backend
    }

    /// The keys the state of the panel with identifier `id` is kept under.
    @MainActor static func storageKeys(_ id: String) -> (directory: String, showsHiddenFiles: String) {
        ("TUIFilePanels.\(id).directory", FilePanelRequest.showsHiddenFilesStorageKey(for: id))
    }

    /// The folder kept under this panel's identifier, when it has one and a
    /// folder is kept that still exists.
    @MainActor private func keptDirectory() -> URL? {
        guard let id = customization.customizationID else { return nil }
        let keys = Self.storageKeys(id)
        guard let path: String = store.entry(forKey: keys.directory, as: String.self).value, Self.isFolder(path)
        else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Whether `path` is a folder, or a link to one, that is there now.
    private static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return unsafe FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Keeps where the panel ended under its identifier, when it has one.
    @MainActor private func keep(_ ending: FilePanelEnding) {
        guard let id = customization.customizationID else { return }
        let keys = Self.storageKeys(id)
        store.setValue(ending.directory.path, forKey: keys.directory)
        store.setValue(ending.showsHiddenFiles, forKey: keys.showsHiddenFiles)
    }
}
extension FilePanelPresenter: View {}
