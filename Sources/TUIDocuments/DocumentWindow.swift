//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentWindow.swift
//
//  What a `DocumentGroup`'s window draws: the app's editor or viewer, with the
//  panels and the questions around it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFilePanels
import TUIFoundation
import TUIPresentation
import TUIView

/// Keeps a window's session for the life of the window: a reference, made empty
/// wherever the view is, so `newDocument` runs once and not once per declaration
/// (a `@State`'s initial value is made every time its view is).
@MainActor
final class DocumentWindowKeeper {
    nonisolated init() {}

    /// The session, made by the first frame that asks for it.
    private var session: DocumentSession?

    /// The content's `\.dismiss`, kept so the action is equal from frame to
    /// frame, as `PendingDismissal`'s is.
    private(set) lazy var contentDismissal = DismissAction.Box()

    /// The document whose content the focus manager has been told is new
    /// (`DocumentWindow.chooseFocus(for:)`); the first, drawn at launch, as
    /// a window's first content, needs no telling.
    var focusChosenForDocument = 0

    /// Captures `fileDialog*` modifiers written on the document content view
    /// so `DocumentWindow.panels(_:_:)` applies them to Open and Save panels.
    private(set) lazy var dialogCustomizationSink = FileDialogCustomizationSink()

    /// The session, made with `make` the first time.
    func session(make: () -> DocumentSession) -> DocumentSession {
        if let session { return session }
        let made = make()
        session = made
        return made
    }
}

/// The app's editor or viewer, the panels that open and save, and the questions
/// about unsaved changes and failures.
struct DocumentWindow<Content: View>: View {
    let makeStore: @MainActor @Sendable () -> any DocumentStore
    let isViewer: Bool
    let content: (Any) -> Content?

    @State private var keeper = DocumentWindowKeeper()

    /// What `dismiss()` means outside the window: quitting.
    @Environment(\.dismiss) private var outerDismiss

    /// The app's undo manager, which the session empties when the document is
    /// replaced.
    @Environment(\.undoManager) private var undoManager

    /// The focus manager, told when a document replaces the last one.
    @Environment(\.focusManager) private var focusManager

    var body: some View {
        let session = keeper.session { DocumentSession(store: makeStore(), isViewer: isViewer) }
        session.undoManager = undoManager
        chooseFocus(for: session)
        // The quit key's question goes outside the dialog's presenter, which
        // draws what it covers as an inert backdrop: registered from in there, a
        // quit key that works under a dialog would lose the question while it
        // was up, as `dismissalConfirmationDialog`'s would.
        return
            panels(page(session), session)
            // A confirmation dialog, as `dismissalConfirmationDialog`'s question
            // is: an alert draws Cancel first and starts the focus there, which
            // would make Return lose the question's answer on macOS, Save. Its
            // buttons side by side, as a Mac's save question had them before
            // macOS 26, Save at the end and opened on: the stack took room and
            // read badly (the owner, 12-14).
            .sourcedDialog(
                title: LocalizationService.shared.string(for: LocalizationKey.Document.unsavedChanges),
                titleSource: nil,
                isPresented: Self.binding(session, \.isAskingToSave),
                actions: unsavedActions(session),
                message: Text(Self.unsavedMessage(session)),
                verticalButtons: true,
                buttonAxis: .horizontal)
            // A failed save's alert has Save As… first, and so opens on it: the
            // edits are in no file, and the panel after it can still be
            // cancelled. Any other failure has only its OK.
            .alert(
                session.failure?.title ?? "",
                isPresented: Binding(
                    get: { session.failure != nil },
                    set: { if !$0 { session.dismissFailure() } })
            ) {
                if session.failure?.offersSaveAs == true {
                    Button(localized: LocalizationKey.Document.saveAs) { session.answerSaveAsAfterFailure() }
                    Button(localized: LocalizationKey.Button.cancel, role: .cancel) { session.dismissFailure() }
                } else {
                    Button(localized: LocalizationKey.Button.ok) {}
                }
            } message: {
                Text(session.failure?.message ?? "")
            }
            // An alert, which starts on Cancel: Return then leaves the other
            // program's changes where they are.
            .alert(
                LocalizationService.shared.string(for: LocalizationKey.Document.fileChanged),
                isPresented: Self.binding(session, \.isAskingAboutChangedFile)
            ) {
                Button(localized: LocalizationKey.Document.saveAnyway, role: .destructive) {
                    session.answerSaveAnyway()
                }
                Button(localized: LocalizationKey.Button.cancel, role: .cancel) {
                    session.answerKeepFile()
                }
            } message: {
                Text(Self.changedFileMessage(session))
            }
            // Save As… first, and so the button it opens on: it changes no
            // file, and the panel after it can still be cancelled.
            .alert(
                LocalizationService.shared.string(for: LocalizationKey.Document.formatChange),
                isPresented: Self.binding(session, \.isAskingAboutFormat)
            ) {
                Button(localized: LocalizationKey.Document.saveAs) { session.answerSaveAsInstead() }
                if session.formatAsked?.inPlace != nil {
                    Button(localized: LocalizationKey.Document.replaceFile, role: .destructive) {
                        session.answerReplaceFile()
                    }
                }
                Button(localized: LocalizationKey.Button.cancel, role: .cancel) {
                    session.answerKeepFormat()
                }
            } message: {
                Text(Self.formatMessage(session))
            }
            .askingBeforeDismissal(when: session.isEdited) { proceed in
                session.pastChanges(DocumentSession.PendingWork(run: proceed))
            }
    }

    /// Tells the focus manager that the content drawn this pass is a new
    /// document's, if it is: its focus starts where a window's first content's
    /// does — its `.defaultFocus`, else its first control, never a
    /// `.searchable`'s field when it has another — as each document's window
    /// opens on macOS, rather than on the neighbour of the last document's
    /// focused control, which is the new content's first control, its search
    /// field (bonsai's M4 feedback, item 1).
    ///
    /// Told once a document; again while only a backdrop's throwaway manager
    /// has heard, as under the open panel.
    private func chooseFocus(for session: DocumentSession) {
        guard session.documentNumber != keeper.focusChosenForDocument,
            focusManager?.chooseFocusAfresh() == true
        else { return }
        keeper.focusChosenForDocument = session.documentNumber
    }

    /// What is drawn beneath the panels: the app's content, once there is a
    /// document, knowing it is in this window.
    private func page(_ session: DocumentSession) -> some View {
        let outer = outerDismiss
        let dismissal = keeper.contentDismissal
        dismissal.action = {
            // The app's own `dismiss()` asks, as a dismissal confirmation's does.
            session.pastChanges(DocumentSession.PendingWork(run: { outer() }))
        }
        return Group {
            if let configuration = session.store.configuration(in: session), let view = content(configuration) {
                view.id(session.documentNumber)
            } else {
                noDocument(session)
            }
        }
        .environment(\.documentConfiguration, session.configuration)
        .environment(\.newDocument, NewDocumentAction(session: session))
        .environment(\.openDocument, OpenDocumentAction(session: session))
        .environment(\.dismiss, DismissAction(box: dismissal))
        .environment(\.fileDialogCustomizationSink, keeper.dialogCustomizationSink)
        .navigationTitle(session.title)
        .focusedSceneValue(\.documentSession, session)
    }

    /// A viewer's page once the open panel has been cancelled: a word, and a way
    /// back to it that does not need the menu bar.
    private func noDocument(_ session: DocumentSession) -> some View {
        VStack(spacing: 1) {
            Text(localized: LocalizationKey.Document.none)
            Button(localized: LocalizationKey.Document.open) { session.open() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// `page` with the open and save panels on it, opening where the last file
    /// was, when there has been one.
    private func panels(_ page: some View, _ session: DocumentSession) -> some View {
        let sink = keeper.dialogCustomizationSink
        return page
            .fileImporter(
                isPresented: Self.binding(session, \.isOpenPanelShown),
                allowedContentTypes: session.store.readableContentTypes
            ) { result in
                if case .success(let url) = result {
                    session.open(chosen: url)
                }
            }
            .documentSavePanel(
                isPresented: Self.binding(session, \.isSavePanelShown),
                contentTypes: session.store.writableContentTypes,
                defaultFilename: session.nameToSaveAs,
                onChoose: { session.savePanelChose($0) },
                onCancel: { session.savePanelCancelled() }
            )
            .transformEnvironment(\.fileDialogCustomization) { customization in
                if let captured = sink.latest { customization = captured }
            }
            .documentPanelFolder(session.lastFolder)
    }

    /// The question, about this document, and what is at stake.
    private static func unsavedMessage(_ session: DocumentSession) -> String {
        let service = LocalizationService.shared
        let question = LocalizedStringKey.substituting(
            [session.name], into: service.string(for: LocalizationKey.Document.saveChanges))
        return "\(question)\n\(service.string(for: LocalizationKey.Document.changesLost))"
    }

    /// What the question about a file changed by another program says.
    private static func changedFileMessage(_ session: DocumentSession) -> String {
        LocalizedStringKey.substituting(
            [session.name], into: LocalizationService.shared.string(for: LocalizationKey.Document.fileChangedMessage))
    }

    /// What the question about a file's format says: that the file cannot be
    /// saved as what it is, and what it can be saved as instead.
    private static func formatMessage(_ session: DocumentSession) -> String {
        guard let asked = session.formatAsked else { return "" }
        let service = LocalizationService.shared
        let present = DocumentSession.formatName(of: asked.present)
        guard let inPlace = asked.inPlace else {
            return LocalizedStringKey.substituting(
                [session.name, present], into: service.string(for: LocalizationKey.Document.formatUnwritableMessage))
        }
        return LocalizedStringKey.substituting(
            [session.name, present, DocumentSession.formatName(of: inPlace)],
            into: service.string(for: LocalizationKey.Document.formatChangeMessage))
    }

    /// The question's answers, Save first and so on Return, as on macOS.
    @ViewBuilder
    private func unsavedActions(_ session: DocumentSession) -> some View {
        Button(localized: LocalizationKey.Button.save) { session.answerSave() }
        Button(localized: LocalizationKey.Document.dontSave, role: .destructive) {
            session.answerDontSave()
        }
        Button(localized: LocalizationKey.Button.cancel, role: .cancel) {
            session.answerCancel()
        }
    }

    /// A binding to one of `session`'s flags.
    private static func binding(
        _ session: DocumentSession, _ flag: ReferenceWritableKeyPath<DocumentSession, Bool>
    ) -> Binding<Bool> {
        Binding(get: { session[keyPath: flag] }, set: { session[keyPath: flag] = $0 })
    }
}
