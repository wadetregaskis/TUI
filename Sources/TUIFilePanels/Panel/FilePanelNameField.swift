//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelNameField.swift
//
//  A save panel's name field, and the rule that turns what is typed in it
//  into the name a file is saved under.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUITextInput

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// The row a save panel names its file in: the label (Save As:, or the
/// `fileExporterFilenameLabel(_:)`) and the field.
struct FilePanelNameField: View {
    let label: String
    let name: Binding<String>

    var body: some View {
        HStack(spacing: 1) {
            Text(label).foregroundStyle(.palette.foregroundSecondary)
            TextField(label, text: name)
        }
    }
}

/// The name a save panel saves under, from what was typed.
package enum SaveName {
    /// `typed` as a file's name: trimmed, and given the first content type's
    /// extension when it has none of the types' own (as a macOS save panel
    /// adds the extension of the type it saves) — `notes` saved as plain text
    /// is `notes.txt`, `notes.md` stays as it is, since Markdown is plain text.
    /// `nil` for a name no file can have: empty, `.` or `..`, or one with a `/`,
    /// and on Windows what it refuses besides (``FileNameRules``), such as a `:`.
    static func resolve(_ typed: String, contentTypes: [UTType]) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !FileNameRules.refuses(name) else { return nil }
        guard let preferred = contentTypes.first?.preferredFilenameExtension else { return name }
        let ext = (name as NSString).pathExtension
        if !ext.isEmpty, let typedType = UTType(filenameExtension: ext),
            contentTypes.contains(where: { typedType.conforms(to: $0) })
        {
            return name
        }
        return name.hasSuffix(".") ? name + preferred : name + "." + preferred
    }

    /// The content type to save as, of `types`: the one the name's extension
    /// names, else the first it conforms to, else the first; `nil` when there
    /// are none. `notes.md` among plain text and Markdown is Markdown, which
    /// conforms to plain text too.
    static func type(for name: String, among types: [UTType]) -> UTType? {
        namedType(for: name, among: types) ?? types.first
    }

    /// The one of `types` the name's extension names, else the first it
    /// conforms to; `nil` where it says none of them, or has no extension.
    package static func namedType(for name: String, among types: [UTType]) -> UTType? {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, let named = UTType(filenameExtension: ext) else { return nil }
        return types.first(where: { $0 == named }) ?? types.first(where: { named.conforms(to: $0) })
    }

    /// `typed` given `type`'s extension, as a save panel's Format pop-up
    /// gives it: an extension of another of `types` is replaced, one of
    /// `type` itself kept, and a name with neither has it added; an empty
    /// name stays empty. `notes.txt` saved as Markdown is `notes.md`. The
    /// ends' blanks go first, as ``resolve(_:contentTypes:)`` trims them:
    /// kept, `report ` became `report .md`, and was saved so.
    package static func renamed(_ typed: String, as type: UTType, among types: [UTType]) -> String {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let preferred = type.preferredFilenameExtension, !name.isEmpty else { return typed }
        let ext = (name as NSString).pathExtension
        if !ext.isEmpty, let named = UTType(filenameExtension: ext) {
            if named == type { return name }
            if types.contains(where: { named.conforms(to: $0) }) {
                return (name as NSString).deletingPathExtension + "." + preferred
            }
        }
        return name.hasSuffix(".") ? name + preferred : name + "." + preferred
    }
}
