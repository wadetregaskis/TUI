//  🖥️ TUI — A Terminal UI framework for Swift
//  SignedListRows.swift
//
//  A list's rows with what they draw, compared: for a list built by the
//  framework, which knows that and can say it before the rows are read.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

// SIDEBAR-GRAD (2026-12-05): the width kept against the rows' signature.
/// The rows of a list, `content`, with `signature`: what they draw, compared,
/// as their builder knows it — the sidebar a `.sidebarAdaptable` tab view
/// lists its tabs in (``_SidebarSectionList``).
///
/// A list that hugs its rows (`.fixedSize(horizontal:)`) answers the width of
/// the widest of all of them, on every measure and every draw, and keeps that
/// width against the rows' data where it can say what it is: a `ForEach`'s
/// collection, compared (`_ListCore.widestRowWidth(source:context:)`). Rows
/// written out — sections, a header beside a loop — have no such data, and
/// were read and measured whole at every ask: the tab view's sidebar was
/// asked about ten times a frame, 36% of Stress `sidebar-tabs`' frame. Their
/// builder can say what they draw. The list keeps the width against that,
/// and serves it without reading the rows.
///
/// Transparent: the list takes it off before it reads anything from its
/// content (``ListRowsPassThrough``), as it takes off a `Group`, and the rows
/// are extracted where they would have been without it. Only ever a list's
/// content.
package struct _SignedListRows<Content: View>: View {
    /// What the rows draw, compared; `nil` where their builder cannot say,
    /// and the list reads and measures them whole, as it does any rows
    /// written out.
    let signature: AnyEquatableBox?

    /// The rows.
    let content: Content

    package init(signature: AnyEquatableBox?, @ViewBuilder content: () -> Content) {
        self.signature = signature
        self.content = content()
    }

    package var body: some View { content }
}

extension _SignedListRows: ListRowsPassThrough {
    package var listRowsContent: any View { content }

    package static var listRowsContentTypes: [any View.Type] { [Content.self] }
}

/// A list's content that says what its rows draw: ``_SignedListRows``, asked
/// without its generic argument.
@MainActor
protocol _ListRowsSigning {
    var rowsSignature: AnyEquatableBox? { get }
}

extension _SignedListRows: _ListRowsSigning {
    var rowsSignature: AnyEquatableBox? { signature }
}
