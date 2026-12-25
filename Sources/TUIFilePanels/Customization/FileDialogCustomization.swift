//  🖥️ TUI — A Terminal UI framework for Swift
//  FileDialogCustomization.swift
//
//  What SwiftUI's `fileDialog` modifiers say about the file panels presented
//  beneath them: one environment value, which a panel reads as it is
//  presented.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// What the `fileDialog` modifiers have set for the file panels beneath them.
///
/// Written as SwiftUI's are: outside the modifier that presents the panel,
///
/// ```swift
/// .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { … }
/// .fileDialogMessage("Choose the PDFs to combine")
/// .fileDialogConfirmationLabel("Combine")
/// ```
///
/// so each is an environment value the presenting modifier reads, when it
/// presents a panel. A change while a panel is up applies the next time one
/// is presented, as `allowedContentTypes` does.
package struct FileDialogCustomization: Equatable {
    /// The text a panel shows above its folder, like a title.
    package var message: String?
    package var messageSource: LocalizedTextSource?

    /// The confirmation button's label.
    package var confirmationLabel: String?
    package var confirmationLabelSource: LocalizedTextSource?

    /// The label of a save panel's name field (`fileExporterFilenameLabel(_:)`).
    package var filenameLabel: String?
    package var filenameLabelSource: LocalizedTextSource?

    /// The folder a panel opens on.
    package var defaultDirectory: URL?

    /// How a panel presents the file system.
    package var browserOptions: FileDialogBrowserOptions = []

    /// The test a URL must pass to be chosen.
    package var urlEnabled: URLEnabled?

    /// Whether a chosen symbolic link is handed back as itself.
    package var importsUnresolvedAliases = false

    /// The name a panel's state is kept under, across presentations and launches.
    package var customizationID: String?

    /// Whether a panel shows its file-type pop-up
    /// (`fileDialogContentTypePicker(_:)`).
    package var contentTypePicker: Visibility = .automatic

    /// Whether a panel says it browses another machine than the user's
    /// (`fileDialogRemoteNotice(_:)`).
    package var remoteNotice: Visibility = .automatic

    package init() {}

    /// A `fileDialogURLEnabled(_:)` predicate, by the identity of the box the
    /// modifier keeps it in: a `Predicate` cannot be compared, and an
    /// environment value that cannot be compared turns the memos beneath it
    /// off. The box is refreshed from each body, and a panel reads it only
    /// when it is presented, never while anything draws, so an identity that
    /// does not change says all a memo needs to know (as
    /// `SelectionContextMenu`'s closures are handed down).
    package struct URLEnabled: Equatable {
        /// The box the modifier keeps.
        let box: Box

        /// The predicate the box holds now.
        var predicate: Predicate<URL> { box.predicate }

        package static func == (lhs: Self, rhs: Self) -> Bool { lhs.box === rhs.box }

        /// The predicate a modifier's latest body gave it. Main-actor state:
        /// written by a body, read by a presentation.
        final class Box {
            var predicate: Predicate<URL>

            init(_ predicate: Predicate<URL>) {
                self.predicate = predicate
            }
        }
    }
}

/// Captures `fileDialog*` customizations written on a `DocumentGroup`'s editor
/// view so the enclosing `DocumentWindow` can forward them to its Open and
/// Save panels.
@MainActor
package final class FileDialogCustomizationSink {
    package var latest: FileDialogCustomization?
    package init() {}
}

private struct FileDialogCustomizationSinkKey: EnvironmentKey {
    static let defaultValue: FileDialogCustomizationSink? = nil
}

private struct FileDialogCustomizationKey: EnvironmentKey {
    static var defaultValue: FileDialogCustomization { FileDialogCustomization() }
}

extension EnvironmentValues {
    /// What the `fileDialog` modifiers above have set.
    package var fileDialogCustomization: FileDialogCustomization {
        get { self[FileDialogCustomizationKey.self] }
        set { self[FileDialogCustomizationKey.self] = newValue }
    }

    /// Sink provided by `DocumentWindow` to receive `fileDialog*` modifiers
    /// applied to its document content view.
    package var fileDialogCustomizationSink: FileDialogCustomizationSink? {
        get { self[FileDialogCustomizationSinkKey.self] }
        set { self[FileDialogCustomizationSinkKey.self] = newValue }
    }
}

/// Applies a mutation to `EnvironmentValues.fileDialogCustomization` and
/// forwards the result to any enclosing `DocumentWindow`'s
/// ``FileDialogCustomizationSink``.
nonisolated struct FileDialogCustomizationModifier<Content: View>: View {
    let content: Content
    let mutate: @Sendable (inout FileDialogCustomization) -> Void

    @MainActor var body: Never {
        fatalError("FileDialogCustomizationModifier renders via Renderable")
    }
}

@MainActor extension FileDialogCustomizationModifier: Renderable, Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var childContext = context
        mutate(&childContext.environment.fileDialogCustomization)
        if !context.isMeasuring, let sink = childContext.environment.fileDialogCustomizationSink {
            sink.latest = childContext.environment.fileDialogCustomization
        }
        return TUIView.renderToBuffer(content, context: childContext)
    }
}

@MainActor extension FileDialogCustomizationModifier: ContentRewrapping {
    var wrappedContent: Content { content }
    func rewrapping<V: View>(_ view: V) -> any View {
        FileDialogCustomizationModifier<V>(content: view, mutate: mutate)
    }
}

@MainActor extension FileDialogCustomizationModifier: ChildViewProvider where Content: ChildViewProvider {}
@MainActor extension FileDialogCustomizationModifier: GridRowProviding where Content: GridRowProviding {}

extension View {
    nonisolated func customizingFileDialog(
        _ mutate: @escaping @Sendable (inout FileDialogCustomization) -> Void
    ) -> some View {
        FileDialogCustomizationModifier(content: self, mutate: mutate)
    }
}

// MARK: - The modifiers

extension View {
    /// Gives the file panels beneath this view a message, such as what the
    /// user is choosing files for.
    ///
    /// The panels of `fileExporter`, `fileImporter` and `fileMover` show it on
    /// every platform, as a line above the folder.
    ///
    /// - Parameter message: The message to show; `nil` shows none.
    nonisolated public func fileDialogMessage(_ message: Text?) -> some View {
        let source = message?.localization
        let resolved = message?.content
        return customizingFileDialog {
            $0.message = resolved
            $0.messageSource = source
        }
    }

    /// Gives the file panels beneath this view a message, looked up in the
    /// app's strings.
    ///
    /// - Parameter messageKey: The key of the localised message to show.
    nonisolated public func fileDialogMessage(_ messageKey: LocalizedStringKey) -> some View {
        let resolved = messageKey.resolvedLocalizedTitle
        return customizingFileDialog {
            $0.message = resolved.plain
            $0.messageSource = resolved.source
        }
    }

    /// Gives the file panels beneath this view a message, shown as written.
    ///
    /// - Parameter message: The message to show.
    @_disfavoredOverload
    nonisolated public func fileDialogMessage<S: StringProtocol>(_ message: S) -> some View {
        let message = String(message)
        return customizingFileDialog {
            $0.message = message
            $0.messageSource = nil
        }
    }

    /// Renames the button that confirms the choice in the file panels beneath
    /// this view.
    ///
    /// - Parameter label: The button's new label; `nil` keeps the panel's own
    ///   (Open, Save, Move).
    nonisolated public func fileDialogConfirmationLabel(_ label: Text?) -> some View {
        let source = label?.localization
        let resolved = label?.content
        return customizingFileDialog {
            $0.confirmationLabel = resolved
            $0.confirmationLabelSource = source
        }
    }

    /// Renames the confirming button of the file panels beneath this view,
    /// with a label looked up in the app's strings.
    ///
    /// - Parameter labelKey: The key of the localised label.
    nonisolated public func fileDialogConfirmationLabel(_ labelKey: LocalizedStringKey) -> some View {
        let resolved = labelKey.resolvedLocalizedTitle
        return customizingFileDialog {
            $0.confirmationLabel = resolved.plain
            $0.confirmationLabelSource = resolved.source
        }
    }

    /// Renames the confirming button of the file panels beneath this view,
    /// with a label shown as written.
    ///
    /// - Parameter label: The button's new label.
    @_disfavoredOverload
    nonisolated public func fileDialogConfirmationLabel<S: StringProtocol>(_ label: S) -> some View {
        let label = String(label)
        return customizingFileDialog {
            $0.confirmationLabel = label
            $0.confirmationLabelSource = nil
        }
    }

    /// Chooses the folder the file panels beneath this view open on.
    ///
    /// A panel with a `fileDialogCustomizationID(_:)` opens on the folder it
    /// was last left in once it has one, ignoring this, as SwiftUI documents.
    /// Without either, a TUI panel opens on the working directory, then on
    /// the folder of the last choice made through its modifier.
    ///
    /// - Parameter defaultDirectory: The folder to open on; `nil` leaves the
    ///   choice to the panel.
    nonisolated public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some View {
        customizingFileDialog { $0.defaultDirectory = defaultDirectory }
    }

    /// Sets how the file panels beneath this view list the file system.
    ///
    /// TUI's panels honour `.includeHiddenFiles` — the hidden-files switch
    /// starts on — and `.enumeratePackages` — a package (an `.app`) opens as
    /// the folder it is rather than being chosen as one file.
    /// `.displayFileExtensions` has no effect, as on macOS: a TUI panel
    /// shows every name whole.
    ///
    /// - Parameter options: The listing options the panels use.
    nonisolated public func fileDialogBrowserOptions(_ options: FileDialogBrowserOptions) -> some View {
        customizingFileDialog { $0.browserOptions = options }
    }

    /// Sets whether the file panels beneath this view hand back a link the
    /// user chooses, or the item it leads to.
    ///
    /// By default a panel hands back the item a symbolic link the user chose
    /// leads to; `true` hands back the link itself. (A Finder alias file is a
    /// file of its own to a TUI panel, resolved or not.)
    ///
    /// - Parameter imports: `true` to receive the link's own URL; `false` to
    ///   receive the URL of the item it leads to.
    nonisolated public func fileDialogImportsUnresolvedAliases(_ imports: Bool) -> some View {
        customizingFileDialog { $0.importsUnresolvedAliases = imports }
    }

    /// Names the file panels beneath this view, so each remembers how the
    /// user left it.
    ///
    /// A TUI panel with an identifier keeps the folder it was left in,
    /// whether it listed hidden files, and its view (list or columns), in the
    /// app's storage (the store
    /// `defaultAppStorage(_:)` names, else `StorageDefaults.backend`) under
    /// that identifier, and opens with them the next time — in this launch or
    /// a later one — in place of `fileDialogDefaultDirectory(_:)`'s folder.
    /// Without one, it opens on the default each launch.
    ///
    /// - Parameter id: The name the panels' settings are kept under.
    nonisolated public func fileDialogCustomizationID(_ id: String) -> some View {
        customizingFileDialog { $0.customizationID = id }
    }

    /// Shows or hides the file-type pop-up of the `fileImporter` or
    /// `fileExporter` panels beneath this view. A TUI-specific modifier:
    /// SwiftUI has no way to ask for the pop-up, which on macOS an app adds to
    /// an `NSOpenPanel` as an accessory view or turns on with `NSSavePanel`'s
    /// `showsContentTypes`.
    ///
    /// An open panel's pop-up, "Show:", narrows the files it lets the user
    /// choose to one of `allowedContentTypes`, or widens them to every file
    /// with All Files; the others are dimmed, as a type the panel does not
    /// take always is. A save panel's, "Format:", chooses which of
    /// `contentTypes` to save as, and gives the name that type's extension.
    ///
    /// ```swift
    /// .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { … }
    /// .fileDialogContentTypePicker(.visible)
    /// ```
    ///
    /// - Parameter visibility: `.automatic`, the default, shows it where a
    ///   panel has more than one type; `.visible` where it has any (so one
    ///   type and All Files); `.hidden` never. A panel that takes every type,
    ///   or chooses a folder, has none to show.
    nonisolated public func fileDialogContentTypePicker(_ visibility: Visibility) -> some View {
        customizingFileDialog { $0.contentTypePicker = visibility }
    }

    /// Shows or hides the line the `fileImporter`, `fileExporter` and
    /// `fileMover` panels beneath this view show when they browse a machine
    /// other than the one the user is at. A TUI-specific modifier: a macOS
    /// panel always browses the Mac it is on, where a terminal app's panel
    /// browses the machine the app runs on, which over ssh is not the
    /// user's.
    ///
    /// The line, right-aligned beside the dialog message when one is shown or
    /// centred on the panel's top line otherwise, reads "You are browsing the
    /// file system on *host*, not your local machine", after a warning sign, in
    /// the palette's warning colour, *host* being the name of the machine the
    /// app runs on.
    ///
    /// ```swift
    /// .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { … }
    /// .fileDialogRemoteNotice(.hidden)  // an app only ever run over ssh
    /// ```
    ///
    /// - Parameter visibility: `.automatic`, the default, shows it where
    ///   TUI has evidence that the user is at another machine: an ssh,
    ///   mosh or other remote session, or, inside tmux, an attached client
    ///   that is one. `.visible` shows it too where TUI cannot tell — a
    ///   session kept by GNU screen, zellij or another keeper whose clients
    ///   cannot be asked, which may be attached from anywhere — so the line
    ///   may then be wrong at the desk. `.hidden` never shows it.
    nonisolated public func fileDialogRemoteNotice(_ visibility: Visibility) -> some View {
        customizingFileDialog { $0.remoteNotice = visibility }
    }

    /// Decides, item by item, which files the `fileImporter` and `fileMover`
    /// panels beneath this view let the user choose.
    ///
    /// An item whose URL the predicate refuses — or that it throws on — is
    /// drawn dimmed and cannot be chosen; a folder it refuses can still be
    /// opened. TUI evaluates it as it reads a folder, on another thread, so
    /// as Apple asks it should be quick and read nothing of the file.
    ///
    /// - Parameter predicate: A test of each listed item's URL; an item that
    ///   fails it is disabled.
    nonisolated public func fileDialogURLEnabled(_ predicate: Predicate<URL>) -> some View {
        FileDialogURLEnabledModifier(content: self, predicate: predicate)
    }
}

/// `fileDialogURLEnabled(_:)`: the predicate kept in a box of this view's own,
/// so the environment value it writes compares equal from frame to frame
/// (``FileDialogCustomization/URLEnabled``).
private struct FileDialogURLEnabledModifier<Content: View> {
    let content: Content
    let predicate: Predicate<URL>

    /// The box: the first one made, kept for as long as this view lives.
    @State private var box: FileDialogCustomization.URLEnabled.Box

    init(content: Content, predicate: Predicate<URL>) {
        self.content = content
        self.predicate = predicate
        _box = State(initialValue: FileDialogCustomization.URLEnabled.Box(predicate))
    }

    @MainActor var body: some View {
        // The box's contents, not the state itself: nothing redraws for it.
        box.predicate = predicate
        let enabled = FileDialogCustomization.URLEnabled(box: box)
        return content.transformEnvironment(\.fileDialogCustomization) { $0.urlEnabled = enabled }
    }
}
extension FileDialogURLEnabledModifier: View {}

// MARK: - Each Member of a Group

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members, so the
/// container round the group still lays out, lists or lays out as form rows
/// each member, this modifier on each.
@MainActor extension FileDialogURLEnabledModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        FileDialogURLEnabledModifier<V>(content: view, predicate: predicate)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension FileDialogURLEnabledModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension FileDialogURLEnabledModifier: GridRowProviding where Content: GridRowProviding {}
