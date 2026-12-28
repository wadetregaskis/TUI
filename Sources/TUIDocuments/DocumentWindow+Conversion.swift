//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentWindow+Conversion.swift
//
//  A document window's questions about a file's format: the answers to the
//  one before a save that changes it, and the two that follow the save of a
//  document its app converted.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation
import TUIPresentation
import TUIView

/// What the format questions say, and the first one's answers.
@MainActor
enum DocumentConversionWords {
    /// The answers to the question about a file's format.
    ///
    /// For a document the app converted, Save first, and so the button the
    /// alert opens on: it writes a new file beside the original, and asks
    /// again before it replaces one that exists. For any other, Save As…
    /// first: it changes no file, and the panel after it can still be
    /// cancelled.
    @ViewBuilder
    static func formatActions(_ session: DocumentSession) -> some View {
        if session.formatAsked?.beside != nil {
            Button(localized: LocalizationKey.Button.save) { session.answerSaveBeside() }
            Button(localized: LocalizationKey.Document.saveAs) { session.answerSaveAsInstead() }
        } else {
            Button(localized: LocalizationKey.Document.saveAs) { session.answerSaveAsInstead() }
            if session.formatAsked?.inPlace != nil {
                Button(localized: LocalizationKey.Document.replaceFile, role: .destructive) {
                    session.answerReplaceFile()
                }
            }
        }
        Button(localized: LocalizationKey.Button.cancel, role: .cancel) {
            session.answerKeepFormat()
        }
    }

    /// What the question about a file's format says: that the file cannot be
    /// saved as what it is, and what it can be saved as instead; or, for a
    /// document the app converted, what it is now and where Save writes it.
    static func formatMessage(_ session: DocumentSession) -> String {
        guard let asked = session.formatAsked else { return "" }
        let service = LocalizationService.shared
        let present = DocumentSession.formatName(of: asked.present)
        guard let inPlace = asked.inPlace else {
            return LocalizedStringKey.substituting(
                [session.name, present], into: service.string(for: LocalizationKey.Document.formatUnwritableMessage))
        }
        let other = DocumentSession.formatName(of: inPlace)
        guard asked.isConversion else {
            return LocalizedStringKey.substituting(
                [session.name, present, other],
                into: service.string(for: LocalizationKey.Document.formatChangeMessage))
        }
        guard let beside = asked.beside else {
            return LocalizedStringKey.substituting(
                [session.name, present, other],
                into: service.string(for: LocalizationKey.Document.formatConvertedInPlaceMessage))
        }
        return LocalizedStringKey.substituting(
            [session.name, other, beside.lastPathComponent],
            into: service.string(for: LocalizationKey.Document.formatConvertedMessage))
    }

    /// The title of the question about a file already at the new name: the
    /// save panel's own, about that file.
    static func existingFileTitle(_ session: DocumentSession) -> String {
        LocalizedStringKey.substituting(
            [session.formatAsked?.beside?.lastPathComponent ?? ""],
            into: LocalizationService.shared.string(for: LocalizationKey.FilePanel.replaceTitle))
    }

    /// And its message, naming the folder, as the save panel's does.
    static func existingFileMessage(_ session: DocumentSession) -> String {
        LocalizedStringKey.substituting(
            [session.formatAsked?.beside?.deletingLastPathComponent().lastPathComponent ?? ""],
            into: LocalizationService.shared.string(for: LocalizationKey.FilePanel.replaceMessage))
    }

    /// What the question about the file left behind says: the file the
    /// document is now, and the one still beside it.
    static func oldFileMessage(_ session: DocumentSession) -> String {
        guard let asked = session.oldFileAsked else { return "" }
        return LocalizedStringKey.substituting(
            [asked.old.lastPathComponent, asked.new.lastPathComponent],
            into: LocalizationService.shared.string(for: LocalizationKey.Document.oldFileMessage))
    }
}

extension View {
    /// The two questions that follow the save of a document its app
    /// converted: whether to replace a file already at the new name, and what
    /// to do with the file left behind.
    ///
    /// Each is an alert, which starts on its Cancel: Return then replaces
    /// nothing, and leaves the old file where it is.
    func documentConversionQuestions(_ session: DocumentSession) -> some View {
        alert(
            DocumentConversionWords.existingFileTitle(session),
            isPresented: Binding(
                get: { session.isAskingAboutExistingFile }, set: { session.isAskingAboutExistingFile = $0 })
        ) {
            Button(localized: LocalizationKey.Button.replace, role: .destructive) {
                session.answerReplaceExistingFile()
            }
            Button(localized: LocalizationKey.Button.cancel, role: .cancel) {
                session.answerKeepExistingFile()
            }
        } message: {
            Text(DocumentConversionWords.existingFileMessage(session))
        }
        .alert(
            LocalizationService.shared.string(for: LocalizationKey.Document.oldFile),
            isPresented: Binding(get: { session.isAskingAboutOldFile }, set: { session.isAskingAboutOldFile = $0 })
        ) {
            Button(localized: LocalizationKey.Document.moveToTrash, role: .destructive) {
                session.answerTrashOldFile()
            }
            Button(localized: LocalizationKey.Document.keepFile, role: .cancel) {
                session.answerKeepOldFile()
            }
        } message: {
            Text(DocumentConversionWords.oldFileMessage(session))
        }
    }
}
