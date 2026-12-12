//  🖥️ TUI — A Terminal UI framework for Swift
//  StringTruncationANSITests.swift
//
//  Truncation with `atWordBoundary` and space trimming must preserve balanced
//  OSC 8 hyperlinks and SGR escape sequences and never discard all visible text
//  when leading/trailing spaces sit beside SGR escapes.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

@Suite("String Truncation ANSI & OSC 8 Preservation")
struct StringTruncationANSITests {
    @Test("Word-boundary .tail truncation keeps OSC 8 hyperlink balanced")
    func tailWordBoundaryPreservesClosingHyperlink() {
        let link = TerminalHyperlink(destination: "https://example.com")
        let input = "Hello world".hyperlinked(to: link)
        let cut = input.truncatedToWidth(9, mode: .tail, atWordBoundary: true)
        #expect(cut.stripped == "Hello…")
        #expect(cut.contains(link.opening ?? ""))
        #expect(cut.contains(TerminalHyperlink.closing), "missing closing OSC 8 in \(cut.debugDescription)")
    }

    @Test("Word-boundary .head truncation retains opening OSC 8 hyperlink")
    func headWordBoundaryPreservesOpeningHyperlink() {
        let link = TerminalHyperlink(destination: "https://example.com")
        let input = "Hello world".hyperlinked(to: link)
        let cut = input.truncatedToWidth(9, mode: .head, atWordBoundary: true)
        #expect(cut.stripped == "…world")
        #expect(cut.contains(link.opening ?? ""), "missing opening OSC 8 in \(cut.debugDescription)")
        #expect(cut.contains(TerminalHyperlink.closing))
    }

    @Test("Word-boundary truncation does not wipe visible text when spaces adjoin SGR escapes")
    func wordBoundaryWithSpacesAdjoiningSGRPreservesWordFallback() {
        let tail = "\u{1B}[31m   helloworld\u{1B}[0m".truncatedToWidth(9, mode: .tail, atWordBoundary: true)
        #expect(tail.stripped == "   hello…", "got \(tail.debugDescription)")

        let head = "\u{1B}[31mhelloworld   \u{1B}[0m".truncatedToWidth(9, mode: .head, atWordBoundary: true)
        #expect(head.stripped == "…world   ", "got \(head.debugDescription)")
    }

    @Test("Word-boundary and leading space trimming respect ANSI resets while keeping shielded blanks")
    func trimmingCutSpacesRespectsShieldingAndResets() {
        let wordReset = "\u{1B}[31mHello\u{1B}[0m world".truncatedToWidth(9, mode: .tail, atWordBoundary: true)
        #expect(wordReset == "\u{1B}[31mHello\u{1B}[0m…", "expected reset before ellipsis in \(wordReset.debugDescription)")

        #expect("\u{1B}[31mHello world\u{1B}[0m".truncatedToWidth(7, mode: .tail).stripped == "Hello…")
        #expect("\u{1B}[31mHello \u{1B}[32mworld\u{1B}[0m".truncatedToWidth(7, mode: .tail, atWordBoundary: true).stripped == "Hello…")
        // A mid-word cut drops a space with an escape after it that resets nothing.
        let link = TerminalHyperlink(destination: "https://example.com")
        #expect("Hello world".hyperlinked(to: link).truncatedToWidth(7, mode: .tail).stripped == "Hello…")
        #expect("\u{1B}[31mHello \u{1B}[32mworld\u{1B}[0m".truncatedToWidth(7, mode: .tail).stripped == "Hello…")
        #expect("\u{1B}[31mHello\u{1B}[0m \u{1B}[32mworld\u{1B}[0m".truncatedToWidth(7, mode: .head).stripped == "…world")
    }

    @Test("Mid-word .tail truncation preserves a styled space shielded by a closing SGR reset")
    func sgrShieldedTrailingSpaceAndResetArePreserved() {
        let cut = "\u{1B}[31ma \u{1B}[0mrest".truncatedToWidth(3, mode: .tail)
        #expect(cut == "\u{1B}[31ma \u{1B}[0m…", "expected reset before ellipsis, got \(cut.debugDescription)")
    }
}
