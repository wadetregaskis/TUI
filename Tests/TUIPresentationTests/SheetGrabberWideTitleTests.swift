//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetGrabberWideTitleTests.swift
//
//  Verifies SheetGrabber.topBorderRun measures terminal columns rather
//  than Character counts when titles contain wide glyphs.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUIStrings
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("SheetGrabber column width with wide title glyphs")
struct SheetGrabberWideTitleTests {
    @Test("SheetGrabber.topBorderRun measures columns rather than Characters for wide glyphs")
    func sheetGrabberTopBorderRunMeasuresTerminalColumns() {
        let buffer = FrameBuffer(lines: ["┌─ 設定 ──────────────┐"])
        let run = SheetGrabber.topBorderRun(of: buffer)
        // "┌─ " = 3 cols, "設定" = 4 cols, " " = 1 col -> start is column 8, followed by 14 '─' glyphs.
        #expect(run?.start == 8, "Expected start column 8, got \(String(describing: run))")
        #expect(run?.length == 14, "Expected length 14, got \(String(describing: run))")

        let detents = PresentedDetents(
            of: Text("x").presentationDetents([.height(3), .height(6)]),
            extent: 10,
            environment: EnvironmentValues(),
            state: SheetDetentState())!
        let anchored = SheetGrabber.attach(
            to: FrameBuffer(lines: [
                "┌─ 設定 ──────────────┐",
                "│ body                │",
                "└─────────────────────┘",
            ]),
            detents: detents,
            contentInteraction: .automatic,
            inTopBorder: true,
            sectionID: "s",
            focusIDIndex: 0,
            handlerIndex: 1,
            context: makeRenderContext(width: 23, height: 4)
        )
        #expect(anchored.lines[0].strippedLength == 23, "Top line width corrupted: \(anchored.lines[0].stripped)")
        #expect(anchored.lines[0].stripped.hasSuffix("┐"), "Right corner overwritten: \(anchored.lines[0].stripped)")
    }
}
