//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppHostTests.swift
//
//  A TestApp draws for no terminal in particular: not the one its test process
//  was started in, which `TERM_PROGRAM` and `$TMUX` name, and which differs
//  from a developer's machine to CI. No `@testable`, as a client's tests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITesting

@MainActor
@Suite("A TestApp draws for the same terminal wherever its tests run")
struct TestAppHostTests {
    /// A toggle that is on, as a terminal TUI has measured nothing of draws it:
    /// the glyphs every terminal draws, never the emoji ones a measured host
    /// earns (`⬛︎`).
    private static let toggleOn = "■ On"

    /// What a toggle that is on draws in a `TestApp`, in a child whose host
    /// variables are `variables` and nothing else.
    private static func toggleText(under variables: [String: String]) -> String {
        for name in ["TERM_PROGRAM", "TUI_TERM_PROGRAM", "LC_TERMINAL", "TMUX"] {
            ChildProcessEnvironment.set(name, to: variables[name])
        }
        return TestApp(width: 12, height: 1) { Toggle("On", isOn: .constant(true)) }.screen.text
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        @Test("A toggle draws the same where no terminal is named")
        func noTerminalNamed() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run { #expect(Self.toggleText(under: [:]) == Self.toggleOn) }
            }
        }

        @Test("A toggle draws the same where the tests were started in iTerm2")
        func startedInITerm2() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    #expect(Self.toggleText(under: ["TERM_PROGRAM": "iTerm.app"]) == Self.toggleOn)
                }
            }
        }

        @Test("A toggle draws the same where the tests were started inside tmux")
        func startedInTmux() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run { #expect(Self.toggleText(under: ["TMUX": "/x"]) == Self.toggleOn) }
            }
        }
    #endif
}
