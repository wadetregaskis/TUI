//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIRunSlicingSingleRunWideGlyphTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore

@Suite("ANSI run slicing keeps wide glyphs whole on single-run cuts")
struct ANSIRunSlicingSingleRunWideGlyphTests {

    private func sliceKeepingWhole(_ row: String, width: Int) -> [String] {
        var pieces: [String] = []
        row.ansiAwareSlicedRuns(
            runCount: 1,
            width: { _ in width },
            keepingWideGlyphsWhole: true,
            receive: { _, piece in pieces.append(piece) })
        return pieces
    }

    @Test("Single narrow run keeps wide glyph whole when keepingWideGlyphsWhole is true")
    func singleRunKeepsWideGlyphWhole() {
        #expect(sliceKeepingWhole("漢", width: 1) == ["漢"])
        #expect(sliceKeepingWhole("漢字", width: 1) == ["漢"])
        #expect(sliceKeepingWhole("a漢", width: 2) == ["a漢"])

        let styled = sliceKeepingWhole("\u{1B}[31m漢\u{1B}[0m", width: 1)
        #expect(styled.count == 1)
        #expect(styled[0].stripped == "漢")
        #expect(styled[0].contains("\u{1B}[31m"))

        var clipped: [String] = []
        "漢".ansiAwareSlicedRuns(
            runCount: 1,
            width: { _ in 1 },
            keepingWideGlyphsWhole: false,
            receive: { _, piece in clipped.append(piece) })
        #expect(clipped == [" "])
    }
}
