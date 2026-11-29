//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppColorDepthTests.swift
//
//  A TestApp's colours do not depend on where its tests run: `swift test` sets
//  NO_COLOR whenever its output is not a terminal, and TERM and COLORTERM
//  differ from one machine to the next. No `@testable`, as a client's tests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUITesting

/// A model a button changes under an animation, which owes the app an update
/// walk between the press and its frame.
@Observable
@MainActor
private final class Lamp {
    var isOn = false
}

/// A part of the screen the lamp's change does not reach, which counts its
/// body's runs.
private struct Bystander: View {
    @MainActor static var bodies = 0

    var body: some View {
        Self.bodies += 1
        return Text("bystander")
    }
}

private struct LampPage: View {
    let lamp: Lamp

    var body: some View {
        VStack {
            Button("Switch") { withAnimation { lamp.isOn.toggle() } }
            Text(lamp.isOn ? "lit" : "dark")
            Bystander()
        }
    }
}

@MainActor
@Suite("A TestApp draws in the same colours wherever its tests run")
struct TestAppColorDepthTests {
    /// One word in pure red, which 24-bit colour sends as `38;2;255;0;0`.
    private static func redWord() -> TestApp {
        TestApp(width: 10, height: 1) { Text("red").foregroundStyle(Color(red: 1, green: 0, blue: 0)) }
    }

    /// How many times the bystander's body ran for a click that switched the
    /// lamp on, at the process's depth as it is.
    private static func bystanderBodiesForASwitch() -> Int {
        let lamp = Lamp()
        let app = TestApp(width: 20, height: 4) { LampPage(lamp: lamp) }
        #expect(app.screen.contains("dark"))
        Bystander.bodies = 0
        #expect(throws: Never.self) { try app.click("Switch") }
        #expect(app.screen.contains("lit"))
        return Bystander.bodies
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        @Test("It draws in 24-bit colour, though the process's own depth is no colour, as NO_COLOR makes it")
        func ignoresTheProcessDepth() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    // An exit test's child, where no other test runs: the process's
                    // depth is this test's to set, as a piped `swift test`'s
                    // NO_COLOR sets it for an app's tests.
                    // swiftlint:disable:next process_wide_write_in_tests
                    ColorDepth.current = .noColor
                    #expect(Self.redWord().screen.styledLines[0].contains("38;2;255;0;0"))
                }
            }
        }

        @Test("An update walked between a press and its frame is walked in 24-bit colour too")
        func walksAtTheDrawnDepth() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    // swiftlint:disable:next process_wide_write_in_tests
                    ColorDepth.current = .truecolor
                    let atTheDrawnDepth = Self.bystanderBodiesForASwitch()
                    // As NO_COLOR, which a piped `swift test` sets, makes it.
                    // swiftlint:disable:next process_wide_write_in_tests
                    ColorDepth.current = .noColor
                    #expect(Self.bystanderBodiesForASwitch() == atTheDrawnDepth)
                }
            }
        }
    #endif

    @Test("A depth the test pins is the depth it draws in")
    func honoursTheTestsPin() {
        ColorDepth.withCurrent(.noColor) {
            let screen = Self.redWord().screen
            #expect(screen.lines[0] == "red")
            #expect(!screen.styledLines[0].contains("38;"))
        }
        ColorDepth.withCurrent(.palette256) {
            #expect(Self.redWord().screen.styledLines[0].contains("38;5;"))
        }
    }
}
