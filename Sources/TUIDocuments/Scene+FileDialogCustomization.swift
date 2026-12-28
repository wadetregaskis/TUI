//  🖥️ TUI — A Terminal UI framework for Swift
//  Scene+FileDialogCustomization.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIApp
import TUIFilePanels
import TUIFoundation

// SwiftUI declares the `fileDialog…` modifiers and `fileExporterFilenameLabel` on `View` only. Offering
// them on `Scene` as well is TUI's own, kept by the owner's ruling of 2026-12-27 (compatibility guide, §4c).
extension Scene {
    /// Gives the file panels presented by this scene (including a
    /// ``DocumentGroup``'s Open and Save panels) a message above their folder.
    ///
    /// This and the scene's other `fileDialog…` modifiers are TUI's own:
    /// SwiftUI has them on a view only. Each does what the view modifier of
    /// the same name does, for every panel the scene shows. They are the only
    /// way to dress a ``DocumentGroup``'s own Open and Save panels: a
    /// `fileDialog…` modifier inside the document's view reaches the panels
    /// that view presents, and not the group's.
    public func fileDialogMessage(_ message: Text?) -> some Scene {
        let source = message?.localization
        let resolved = message?.content
        return transformEnvironment(\.fileDialogCustomization) {
            $0.message = resolved
            $0.messageSource = source
        }
    }

    /// Gives the file panels presented by this scene a localised message.
    public func fileDialogMessage(_ messageKey: LocalizedStringKey) -> some Scene {
        let resolved = messageKey.resolvedLocalizedTitle
        return transformEnvironment(\.fileDialogCustomization) {
            $0.message = resolved.plain
            $0.messageSource = resolved.source
        }
    }

    /// Gives the file panels presented by this scene a literal message.
    @_disfavoredOverload
    public func fileDialogMessage<S: StringProtocol>(_ message: S) -> some Scene {
        let message = String(message)
        return transformEnvironment(\.fileDialogCustomization) {
            $0.message = message
            $0.messageSource = nil
        }
    }

    /// Renames the confirmation button of the file panels presented by this
    /// scene.
    public func fileDialogConfirmationLabel(_ label: Text?) -> some Scene {
        let source = label?.localization
        let resolved = label?.content
        return transformEnvironment(\.fileDialogCustomization) {
            $0.confirmationLabel = resolved
            $0.confirmationLabelSource = source
        }
    }

    /// Renames the confirmation button of the file panels presented by this
    /// scene using a localised key.
    public func fileDialogConfirmationLabel(_ labelKey: LocalizedStringKey) -> some Scene {
        let resolved = labelKey.resolvedLocalizedTitle
        return transformEnvironment(\.fileDialogCustomization) {
            $0.confirmationLabel = resolved.plain
            $0.confirmationLabelSource = resolved.source
        }
    }

    /// Renames the confirmation button of the file panels presented by this
    /// scene using a literal string.
    @_disfavoredOverload
    public func fileDialogConfirmationLabel<S: StringProtocol>(_ label: S) -> some Scene {
        let label = String(label)
        return transformEnvironment(\.fileDialogCustomization) {
            $0.confirmationLabel = label
            $0.confirmationLabelSource = nil
        }
    }

    /// Relabels the filename field of save panels presented by this scene.
    public func fileExporterFilenameLabel(_ label: Text?) -> some Scene {
        let source = label?.localization
        let resolved = label?.content
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = resolved
            $0.filenameLabelSource = source
        }
    }

    /// Relabels the filename field of save panels presented by this scene using
    /// a localised key.
    public func fileExporterFilenameLabel(_ labelKey: LocalizedStringKey) -> some Scene {
        let resolved = labelKey.resolvedLocalizedTitle
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = resolved.plain
            $0.filenameLabelSource = resolved.source
        }
    }

    /// Relabels the filename field of save panels presented by this scene using
    /// a literal string.
    @_disfavoredOverload
    public func fileExporterFilenameLabel<S: StringProtocol>(_ label: S) -> some Scene {
        let label = String(label)
        return transformEnvironment(\.fileDialogCustomization) {
            $0.filenameLabel = label
            $0.filenameLabelSource = nil
        }
    }

    /// Sets the initial folder for file panels presented by this scene.
    public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.defaultDirectory = defaultDirectory }
    }

    /// Sets browser options for file panels presented by this scene.
    public func fileDialogBrowserOptions(_ options: FileDialogBrowserOptions) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.browserOptions = options }
    }

    /// Sets whether file panels presented by this scene return unresolved
    /// symbolic links.
    public func fileDialogImportsUnresolvedAliases(_ imports: Bool) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.importsUnresolvedAliases = imports }
    }

    /// Sets the persistence identifier for file panels presented by this scene.
    public func fileDialogCustomizationID(_ id: String) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.customizationID = id }
    }

    /// Shows or hides the content-type pop-up in file panels presented by this
    /// scene.
    public func fileDialogContentTypePicker(_ visibility: Visibility) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.contentTypePicker = visibility }
    }

    /// Shows or hides the remote-browsing notice in file panels presented by
    /// this scene.
    public func fileDialogRemoteNotice(_ visibility: Visibility) -> some Scene {
        transformEnvironment(\.fileDialogCustomization) { $0.remoteNotice = visibility }
    }
}
