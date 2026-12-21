//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRStateAppendRenderedTests.swift
//
//  A state's change spelled into bytes a row already holds: the same bytes as
//  its String spelling, after whatever came before, with nothing of that lost.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("A change of state spelled into a row's bytes")
struct SGRStateAppendRenderedTests {

    /// States each pair below goes between: colours in every form and slot, an
    /// attribute turned on and off, an underline's shape and colour, and none.
    private static let states: [String] = [
        "\u{1B}[0m",
        "\u{1B}[0;1m",
        "\u{1B}[0;31m",
        "\u{1B}[0;97;44m",
        "\u{1B}[0;38;5;208m",
        "\u{1B}[0;1;38;5;9;48;5;0m",
        "\u{1B}[0;38;2;0;9;10m",
        "\u{1B}[0;38;2;99;100;255;48;2;255;255;255m",
        "\u{1B}[0;48;2;5;10;5m",
        "\u{1B}[0;3;7;38;2;12;200;7m",
        "\u{1B}[0;4:3;58:2::1:2:3m",
        "\u{1B}[0;4;58:5:46m",
        "\u{1B}[0;9;38;5;231;48;5;16m",
    ]

    private static func state(_ sequence: String) -> SGRState {
        var state = SGRState()
        state.apply(sequence)
        return state
    }

    @Test("Between any two states, after bytes already there, the String's spelling exactly")
    func sameAsTheString() {
        let prefix = Array("ab\u{1B}[0m".utf8)
        for before in Self.states {
            for after in Self.states {
                let (from, to) = (Self.state(before), Self.state(after))
                var bytes = prefix
                to.appendRendered(changingFrom: from, to: &bytes)
                #expect(Array(bytes.prefix(prefix.count)) == prefix)
                #expect(
                    Array(bytes.dropFirst(prefix.count)) == Array(to.rendered(changingFrom: from).utf8),
                    "\(before.debugDescription) to \(after.debugDescription)")
            }
        }
    }

    @Test("A number is appended as String(_:) spells it, at every count of digits and a sign")
    func decimals() {
        for value in [0, 5, 9, 10, 42, 99, 100, 255, 1000, 65535, -1, -10, -255, Int.max, Int.min] {
            var bytes: [UInt8] = [0x3B]
            bytes.appendDecimal(value)
            #expect(bytes == Array((";" + String(value)).utf8))
        }
        var small: [UInt8] = []
        small.appendDecimal(UInt8(200))
        #expect(small == Array("200".utf8))
    }
}
