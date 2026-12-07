//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+SecondHandProfiles.swift
//
//  The terminals TUI knows only second hand.
//
//  Created by Wade Tregaskis
//  License: MIT

extension TerminalClient.Profile {
    /// The terminals TUI knows only from what other projects publish, each
    /// with its fingerprint and the facts TUI may take from it
    /// (`Documentation/Terminals/Second-hand terminal sources.md`). None is
    /// measured, none has a model, and none is repaired.
    package static let secondHand: [Self] = []
}
