//  🖥️ TUI — A Terminal UI framework for Swift
//  ContainerViewCore+Title.swift
//
//  A box's title spelled in ASCII: moved out of ContainerViewCore.swift,
//  which had reached the length the project's lint allows.
//
//  Created by Wade Tregaskis
//  License: MIT

extension _ContainerViewCore {
    /// This container with its title spelled in ASCII, where
    /// ``RenderContext/textSpelling`` asks and that changes it, so
    /// the measure and the render both see the title as a ``Text`` would
    /// draw it; `nil` otherwise. The title is drawn into the border, not by
    /// a `Text`.
    ///
    /// The copy answers `nil` in turn: the transform's output is ASCII, or
    /// what it had nothing to say about, which it leaves as it is again.
    func spelled(in context: RenderContext) -> Self? {
        guard let title, context.textSpelling.isASCII || title.mayHoldTerminalControls else { return nil }
        let spelledTitle = context.spelled(title)
        guard spelledTitle != title else { return nil }
        var spelled = self
        spelled.title = spelledTitle
        return spelled
    }

    /// Leaves the whole title over the box's top line, for a tooltip to show,
    /// where the line has no room for it.
    ///
    /// - Parameters:
    ///   - innerWidth: The width inside the walls, or of a box with none.
    ///   - hasBorder: Whether the title is in a border, three cells in.
    func fileCutTitle(in buffer: inout FrameBuffer, innerWidth: Int, hasBorder: Bool, context: RenderContext) {
        guard let title, !context.isMeasuring else { return }
        let room = hasBorder ? innerWidth - BorderRenderer.titleUsedLeftWidth - 2 : innerWidth
        guard room > 0, title.strippedLength(atMost: room) == nil, !title.strippedIsBlank else { return }
        buffer.fileCutText(
            title.stripped, over: CellRect(x: hasBorder ? BorderRenderer.titleUsedLeftWidth + 2 : 0, y: 0, width: room, height: 1),
            context: context)
    }
}
