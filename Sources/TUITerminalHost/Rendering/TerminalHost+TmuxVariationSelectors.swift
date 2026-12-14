//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHost+TmuxVariationSelectors.swift
//
//  Whether tmux widens a one-cell cluster carrying U+FE0F: its server option
//  `variation-selector-always-wide`, read where tmux can be asked.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension TerminalHost {
    /// The server option that decides how far tmux advances a cluster
    /// carrying U+FE0F.
    static let tmuxVariationSelectorOption = "variation-selector-always-wide"

    /// Whether tmux widens a one-cell cluster carrying U+FE0F to two cells:
    /// its `variation-selector-always-wide`, asked of tmux, or the behaviour of
    /// its version where tmux does not answer.
    ///
    /// A bounded subprocess (``tmuxOption(_:)``), asked with the clients, at
    /// launch and when a resize or a client change says something may have
    /// changed (``TerminalHost/probeTmuxClients()``), never per frame. `true`
    /// off tmux, where nothing asks.
    package static func tmuxWidensVariationSelectors() -> Bool {
        guard isTmux else { return true }
        return tmuxWidensVariationSelectors(
            option: tmuxOption(tmuxVariationSelectorOption), environment: ProcessInfo.processInfo.environment)
    }

    // tmux's source: 3.4 (`screen_write_combine`, `utf8_is_vs`) widens a
    // one-cell cell followed by U+FE0F unconditionally; 3.6 added the option,
    // on by default; 3.3a and older join the selector without widening. The
    // pane's `TERM_PROGRAM_VERSION` is the server's (tmux sets it since 3.2).
    /// Whether tmux widens a one-cell cluster carrying U+FE0F, from the value
    /// of `variation-selector-always-wide` it answered (`nil` where it did
    /// not: no such option before 3.6, a timeout, tmux missing) and the
    /// version it states in a pane's environment.
    ///
    /// `on` and `off` are the answer. Anything else is the default of the
    /// version: tmux 3.4 and later widen (3.4 and 3.5 always, 3.6 and later by
    /// default), older tmux does not. A version that is not stated, or does
    /// not parse, is taken for a current one.
    static func tmuxWidensVariationSelectors(option: String?, environment: [String: String]) -> Bool {
        switch option {
        case "on": true
        case "off": false
        default: PointerShapeHost.version(environment, program: "tmux", atLeast: [3, 4])
        }
    }
}
