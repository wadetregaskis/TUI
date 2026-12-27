//  🖥️ TUI — A Terminal UI framework for Swift
//  StylingTestHelpers.swift
//
//  Shared test helpers and fixtures for TUIStylingTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIStyling

/// Builds a ``TerminalColors/RGB`` value from 8-bit channel components.
func terminalRGB(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> TerminalColors.RGB {
    TerminalColors.RGB(red: red, green: green, blue: blue)
}

/// Apple Terminal 455.1's "Basic" sixteen ANSI slots, as its OSC 4 replies
/// reported them on 2026-09-14 (Terminal compatibility survey.md), in slot order.
let appleBasicTerminalSlots: [TerminalColors.RGB] = [
    terminalRGB(0, 0, 0), terminalRGB(153, 0, 0), terminalRGB(0, 166, 0), terminalRGB(153, 153, 0),
    terminalRGB(0, 0, 179), terminalRGB(179, 0, 179), terminalRGB(0, 166, 179), terminalRGB(191, 191, 191),
    terminalRGB(102, 102, 102), terminalRGB(230, 0, 0), terminalRGB(0, 217, 0), terminalRGB(230, 230, 0),
    terminalRGB(0, 0, 255), terminalRGB(230, 0, 230), terminalRGB(0, 230, 230), terminalRGB(230, 230, 230),
]
