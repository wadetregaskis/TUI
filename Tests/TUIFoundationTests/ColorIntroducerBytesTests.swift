//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorIntroducerBytesTests.swift
//
//  A canvas's cells are spelled straight into a row's UTF-8
//  (`ANSIRenderer.appendColorIntroducer(foreground:background:depth:to:)`), each
//  number written digit by digit. The bytes must be the ones the colours'
//  parameters spell as strings, joined, at every depth.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling

@Suite("A colour introducer written as bytes spells what its parameters do")
struct ColorIntroducerBytesTests {
    /// Every kind of colour a cell states, and the numbers at the edges of a
    /// digit: 0, 9, 10, 99, 100 and 255.
    private static let colours: [Color?] = [
        nil, .rgb(0, 9, 10), .rgb(99, 100, 255), .rgb(255, 255, 255), .rgb(12, 200, 7), .ansi(.red),
        .ansi(.brightCyan), .default, .palette256(0), .palette256(99), .palette256(231),
    ]

    @Test("Foreground and background, at every depth", arguments: [ColorDepth.noColor, .basic16, .palette256, .truecolor])
    func spelled(depth: ColorDepth) {
        for foreground in Self.colours {
            for background in Self.colours {
                var bytes: [UInt8] = []
                let opened = ANSIRenderer.appendColorIntroducer(
                    foreground: foreground, background: background, depth: depth, to: &bytes)
                let parameters =
                    depth == .noColor
                    ? []
                    : (foreground?.uncheckedForegroundParameters(depth: depth).codes(extended: "38") ?? [])
                        + (background?.uncheckedBackgroundParameters(depth: depth).codes(extended: "48") ?? [])
                let expected = parameters.isEmpty ? "" : "\u{1B}[" + parameters.joined(separator: ";") + "m"
                // swiftlint:disable:next optional_data_string_conversion - no `Data`; ASCII
                #expect(String(decoding: bytes, as: UTF8.self) == expected, "\(String(describing: foreground)) on \(String(describing: background))")
                #expect(opened == !expected.isEmpty)
            }
        }
    }
}
