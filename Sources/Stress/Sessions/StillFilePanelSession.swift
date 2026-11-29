//  🖥️ TUI — A Terminal UI framework for Swift
//  StillFilePanelSession.swift
//
//  A file panel held up and left alone: what a frame costs a program while
//  `fileImporter`'s panel shows and nothing in it moves but the focused
//  row's breath. The file panels' tests found the whole panel laid out again
//  on every frame of a still one (FILEPANEL-MEMO, 2026-11-29); no page here
//  had a file panel before this one, so nothing could A/B it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// A line, with an open panel presented over it, browsing a folder of a path
/// no machine has, so the path bar draws the same segments everywhere.
///
/// A session plays on the main actor from its first step to its last, so the
/// panel's folder is never read: the read is a task, and it waits for the
/// main actor. The panel shows the path, the view switcher, the preview
/// button, an empty table and its buttons, which are what a still panel
/// lays out again; its rows, as any table's, are served from the table's own
/// memo.
struct FilePanelPage: View {
    /// The folder the panel opens on.
    static let folder = URL(fileURLWithPath: "/stress/file-panel/documents/reports/2026", isDirectory: true)

    var body: some View {
        Text(verbatim: "a file panel over this line")
            .fileImporter(isPresented: .constant(true), allowedContentTypes: [.item]) { _ in }
            .fileDialogDefaultDirectory(Self.folder)
    }
}

/// The panel over ``FilePanelPage``, drawn every step, nothing written.
@MainActor
final class StillFilePanelSession: StressSession {
    var page: FilePanelPage { FilePanelPage() }

    func step(_ index: Int) -> SessionStep {
        SessionStep(action: "still")
    }

    /// The panel is up, and shows its folder's name in its path.
    func check(_ screen: [String], after index: Int) -> String? {
        guard index >= 0 else { return nil }
        let text = screen.joined(separator: "\n")
        return text.contains("2026") ? nil : "the panel's path does not show its folder"
    }

    static var descriptor: SessionDescriptor {
        SessionDescriptor(
            id: "file-panel",
            summary: "an open panel (fileImporter) held up over a line, nothing in it moving but the focus's breath",
            exercises:
                "a presented file panel drawn again with nothing changed: its path bar's ViewThatFits, the "
                + "view switcher and preview button beside it, the split, the table and the buttons below",
            make: { _, width, height, cold in
                DrivenSession(StillFilePanelSession(), width: width, height: height, cold: cold)
            },
            size: (110, 34))
    }
}
