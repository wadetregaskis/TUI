//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+Copy.swift
//
//  A `List`'s Copy (`listCopyCommands(_:)`): its rows' text on the clipboard,
//  from the Copy key and from the row menu.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// LIST-COPY, after TABLE-COPY, 2026-12-09.
extension _ListCore {
    /// Whether this list offers Copy: only where ``View/listCopyCommands(_:)``
    /// makes it visible, since a SwiftUI list copies nothing of its own.
    func copies(_ environment: EnvironmentValues) -> Bool {
        environment.listCopyCommands == .visible
    }

    /// The Copy key (⌘C, through ``EnvironmentValues/commandKey``) while the
    /// list has the focus: the selected rows' text. Declined with nothing
    /// selected, so the key goes on to whatever is around the list.
    func registerCopyKey(
        handler: ItemListHandler<SelectionValue>, source: RowSource<SelectionValue>, context: RenderContext
    ) {
        guard copies(context.environment), !context.isMeasuring, !isDisabled, context.environment.isEnabled
        else { return }
        TransferKeys.register("c", focusIDs: [handler.focusID], context: context) { [weak handler] _, clipboard in
            guard let handler else { return false }
            let rows = (0..<handler.itemCount).filter { handler.isSelected(at: $0) }
            guard !rows.isEmpty else { return false }
            clipboard.write(Self.copiedText(rows: rows, source: source))
            return true
        }
    }

    /// The row menu's Copy, for the rows named by `ids`: their text, found and
    /// read when it is chosen. Disabled for no rows.
    func copyItem(
        ids: [AnyHashable], handler: ItemListHandler<SelectionValue>, source: RowSource<SelectionValue>,
        context: RenderContext
    ) -> (() -> Void)? {
        guard !ids.isEmpty else { return nil }
        let copyToClipboard = context.environment.copyToClipboard
        return { [weak handler] in
            guard let handler else { return }
            let wanted = Set(ids)
            let rows = (0..<handler.itemCount).filter { index in
                handler.id(at: index).map { wanted.contains(AnyHashable($0)) } ?? false
            }
            copyToClipboard(Self.copiedText(rows: rows, source: source))
        }
    }

    /// The rows at `indices`, in order, as Copy puts them: each row's text
    /// (``LazyListRowContent/copiedText``), a line apiece, or more for a row
    /// that draws more.
    static func copiedText(rows indices: [Int], source: RowSource<SelectionValue>) -> String {
        indices.map { source.copiedText(at: $0) }.joined(separator: "\n")
    }
}

extension RowSource {
    /// The text Copy takes from the row at `index`, read from the box type
    /// select reads (``typeSelectContent(at:)``): this frame's, or one made
    /// for the reading and not kept, so copying ten thousand rows keeps none
    /// of them.
    func copiedText(at index: Int) -> String {
        typeSelectContent(at: index).copiedText
    }
}

/// A list's row menu where the list offers Copy: the selection menu's items,
/// when there is one, then Copy, then Copy Image for a row holding one
/// picture.
struct _ListRowMenu: View {
    /// The selection menu's items, or `nil` for none.
    let own: AnyView?

    /// Copies the rows the menu acts on, or `nil` where it acts on none.
    let copy: (() -> Void)?

    /// Copies the picture in the row the menu opened on, or `nil` where that
    /// row holds none, or more than one.
    let copyImage: (@MainActor () -> Void)?

    var body: some View {
        if let own {
            own
            Divider()
        }
        Button(localized: LocalizationKey.Button.copy) { copy?() }
            .disabled(copy == nil)
        if let copyImage {
            Button(localized: LocalizationKey.Menu.copyImage) { copyImage() }
        }
    }
}
