//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+ModeAnswers.swift
//
//  What the hosting terminal answered, this session, when asked which DEC
//  private modes it recognises: first-hand evidence, shown, not acted on.
//
//  Created by Wade Tregaskis
//  License: MIT

extension TerminalClient {
    /// The DECRPM answers the terminal gave at startup, by mode: `0` not
    /// recognised, `1` set, `2` reset, `3` permanently set, `4` permanently
    /// reset. Empty where nothing was asked (the terminal was not one
    /// identification shows safe to ask, see `TerminalModeReport` in TUIApp)
    /// or nothing was answered.
    ///
    /// Queried, the strongest provenance there is short of the person's own
    /// configuration, and still not acted on: a terminal's DECRQM answer has
    /// been measured wrong (iTerm2 3.7.6 answers `4` for mode 1016 and draws
    /// it), so it is shown in diagnostics (`TerminalClientQuirks`) and changes
    /// nothing TUI sends. Written once, by the app's startup colour exchange.
    @MainActor package static var answeredModes: [Int: Int] = [:]

    /// Whether the terminal sent a DECRQM question back as input at startup:
    /// one that echoes what it does not understand, never asked a mode again.
    @MainActor package static var echoedModeQuestions = false
}
