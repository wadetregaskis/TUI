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
}
