//  🖥️ TUI — A Terminal UI framework for Swift
//  Terminal+ModeVerdicts.swift
//
//  What a terminal's word about the DEC private modes it recognises changes
//  of what TUI sends (owner, 2026-12-07: take it at its word unless a
//  measured record says otherwise).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension Terminal {
    /// Takes the terminal at its word about the modes it answered at startup
    /// (`TerminalClient.modeVerdicts`, the answer unless TUI measured it
    /// answering wrongly), before the first frame. A mode it was not asked
    /// about, or did not answer, is left as it was.
    ///
    /// - Synchronized output (2026): a terminal that says the mode does
    ///   nothing has no frame held (``synchronizesOutput``), unless
    ///   `TUI_SYNCHRONIZED_OUTPUT=1` holds them anyway.
    /// - Bracketed paste (2004): a terminal that says the mode does nothing is
    ///   not asked for it again (``setsBracketedPaste``), on a resume. A paste
    ///   then arrives as typed keys, as it would anyway.
    /// - Colour-scheme reports (2031): likewise (``asksColorSchemeReports``).
    ///   A theme changed under the app is still noticed when the window takes
    ///   the focus back, or the screen is resized.
    ///
    /// - Parameter environment: Where the person's `TUI_*` switches are
    ///   read, which beat the terminal's word.
    func applyModeVerdicts(_ verdicts: [Int: TerminalClient.ModeVerdict], environment: [String: String]) {
        if verdicts[TerminalModeReport.synchronizedOutput]?.supported == false,
            environment["TUI_SYNCHRONIZED_OUTPUT"] != "1"
        {
            synchronizesOutput = false
        }
        if verdicts[TerminalModeReport.bracketedPaste]?.supported == false { setsBracketedPaste = false }
        if verdicts[TerminalModeReport.colorSchemeReports]?.supported == false { asksColorSchemeReports = false }
    }
}
