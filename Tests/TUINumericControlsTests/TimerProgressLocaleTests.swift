//  🖥️ TUI — A Terminal UI framework for Swift
//  TimerProgressLocaleTests.swift
//
//  Verifies ProgressView(timerInterval:) default labels format in the
//  subtree's locale.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
import TUIStyling
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Timer ProgressView subtree locale")
struct TimerProgressLocaleTests {
    @Test("ProgressView timerInterval default label respects subtree locale")
    func timerProgressRespectsLocale() {
        // The frame's date, fixed: 1 h 2 min 3 s left, whenever the test runs.
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let start = now.addingTimeInterval(-100)
        let end = now.addingTimeInterval(3_723)
        let view = ProgressView(timerInterval: start...end, countsDown: true)
            .environment(\.locale, Locale(identifier: "fi_FI"))
        let context = makeBareRenderContext(width: 30, height: 4)
        context.renderCache?.frameDate = now
        let lines = renderToBuffer(view, context: context).lines.map(\.stripped)
        let joined = lines.joined(separator: "\n")
        #expect(joined.contains("1.02.03"), "Finnish locale uses '.' clock separators: \(joined)")
    }
}
