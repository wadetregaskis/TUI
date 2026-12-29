//  🖥️ TUI — A Terminal UI framework for Swift
//  AppleTerminalAdvanceModelTests.swift
//
//  How far TUI says Apple Terminal's cursor moves over each cluster, against
//  how far it was measured to move, on macOS 15 (455.1) and macOS 27 (489.11):
//  the number the output path repairs a row by.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@Suite("Apple Terminal's cursor, as modelled and as measured")
struct AppleTerminalAdvanceModelTests {
    /// Characters nobody sees, which Terminal gives a cell each and the model
    /// none: the joiners, the direction marks and the mathematical invisibles.
    /// (A zero-width space, a word joiner and a byte-order mark are modelled, and left out of what is sent.)
    /// No forward move can take a cell back; a text input shows one that
    /// stands alone as U+FFFD.
    private static let invisible: Set<Unicode.Scalar> = [
        "\u{180E}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}",
    ]

    @Test("The model moves the cursor as far as the terminal did, for every cluster measured")
    func modelIsTheMeasuredAdvance() throws {
        for (file, record) in try AdvanceRecord.load([
            "Apple-Terminal-advance.json", "apple-terminal-489.11-advance.json",
        ]) {
            let differing = TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: .appleTerminal)) {
                record.advanceByCluster.sorted { $0.key < $1.key }.compactMap { text, measured -> String? in
                    let modelled = text.reduce(0) { $0 + TerminalClient.cursorAdvance(of: $1, on: .appleTerminal) }
                    // A joiner inside an emoji is the model's to know; one that isn't in one is excepted.
                    let isExcepted = text.unicodeScalars.contains { Self.invisible.contains($0) }
                        && !text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
                    if isExcepted {
                        return modelled < measured ? nil : "\(text.debugDescription) is no exception now"
                    }
                    guard modelled != measured else { return nil }
                    let points = text.unicodeScalars.map { "U+" + String($0.value, radix: 16, uppercase: true) }
                    return "\(points.joined(separator: " ")): \(modelled), measured \(measured)"
                }
            }
            #expect(differing.isEmpty, "\(file): \(differing.joined(separator: "; "))")
        }
    }
}
