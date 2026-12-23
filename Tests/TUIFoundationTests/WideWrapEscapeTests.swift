//  🖥️ TUI — A Terminal UI framework for Swift
//  WideWrapEscapeTests.swift
//
//  Escape sequences a text keeps take no room, whatever the letters round them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

@MainActor
@Suite("Kept escape sequences among wide characters")
struct WideWrapEscapeTests {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    private static let red = "\u{1B}[31m"
    private static let reset = "\u{1B}[0m"

    @Test("A coloured line as wide as its letters fits where they do")
    func fits() {
        let wrapped = TextWrapping.wrapMeasured("\(Self.red)日本語\(Self.reset)", width: 6)
        #expect(wrapped.lines == ["\(Self.red)日本語\(Self.reset)"])
        #expect(wrapped.widths == [6])
    }

    @Test("A text wraps where it would without them, and keeps every one")
    func wrapsAlike() {
        let pieces = ["日本", "語", "let x", " ", "  ", Self.red, Self.reset, "\u{1B}[38;2;1;2;3m", "word", "=", "é"]
        var random = Seeded(state: 7)
        for _ in 0..<600 {
            let text = "日" + (0..<Int.random(in: 1...12, using: &random)).map { _ in
                pieces[Int.random(in: 0..<pieces.count, using: &random)]
            }.joined()
            let width = Int.random(in: 2...14, using: &random)
            let wrapped = TextWrapping.wrapMeasured(text, width: width)
            let label = "\(text.debugDescription) at \(width)"
            #expect(wrapped.widths == wrapped.lines.map(\.strippedLength), "\(label)")
            #expect(wrapped.lines.joined().filter { $0 == "\u{1B}" }.count == text.filter { $0 == "\u{1B}" }.count, "\(label)")
            // A word that holds one is not broken between its letters, so where
            // a word is wider than the line the two part.
            guard wrapped.widths.allSatisfy({ $0 <= width }) else { continue }
            #expect(wrapped.lines.map(\.stripped) == TextWrapping.wrapMeasured(text.stripped, width: width).lines, "\(label)")
        }
    }
}
