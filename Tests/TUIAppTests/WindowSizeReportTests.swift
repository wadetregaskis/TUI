//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowSizeReportTests.swift
//
//  The in-band resize report, which stands in for SIGWINCH in the browser demo.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation

@MainActor
@Suite("An in-band resize report")
struct WindowSizeReportTests {

    /// A terminal whose input is `bytes`.
    private func terminal(reading bytes: [UInt8]) -> Terminal {
        ScriptedTerminalInput.makeTerminal(bytes: bytes).0
    }

    @Test("It gives the size, is not an event, and hides nothing behind it")
    func report() {
        let terminal = terminal(reading: Array("\u{1B}[48;45;164;0;0tq".utf8))
        #expect(!terminal.consumeWindowSizeReport())
        let event = terminal.readEvent()
        guard case .key(let key)? = event else {
            Issue.record("expected the key behind the report, got \(String(describing: event))")
            return
        }
        #expect(key.key == .character("q"))
        #expect(terminal.getSize() == (164, 45))
        #expect(terminal.consumeWindowSizeReport())
        #expect(!terminal.consumeWindowSizeReport())
    }

    @Test("Only a whole report with positive cells is one")
    func parsing() {
        func parsed(_ text: String) -> (width: Int, height: Int)? { Terminal.windowSizeReport(Array(text.utf8)) }
        #expect(parsed("\u{1B}[48;24;80;0;0t")?.width == 80)
        #expect(parsed("\u{1B}[48;24;80t")?.height == 24)
        #expect(parsed("\u{1B}[8;24;80t") == nil)
        #expect(parsed("\u{1B}[48;0;80t") == nil)
        #expect(parsed("\u{1B}[48;x;80t") == nil)
        #expect(parsed("\u{1B}[48;24;80R") == nil)
        #expect(parsed("t") == nil)
        #expect(parsed("\u{1B}[48;24;10001t") == nil)
        #expect(parsed("\u{1B}[48;10001;80t") == nil)
        #expect(parsed("\u{1B}[48;10000;10000t")?.width == 10_000)
        #expect(parsed("\u{1B}[48;10000;10000t")?.height == 10_000)
    }

    /// A report with nothing measured when it came (wasip1, or a terminal that is
    /// no terminal) is all there is, and stands.
    @Test("With nothing measured when it came, a report stands")
    func reportStandsWhereNothingWasMeasured() {
        let terminal = terminal(reading: [])
        terminal.reportedWindowSize = (164, 50)
        #expect(terminal.standingWindowSizeReport()?.width == 164)
        #expect(terminal.standingWindowSizeReport()?.height == 50)
    }

    #if canImport(Darwin) || canImport(Glibc)
        /// A pseudo-terminal of `columns` by `rows`, as the terminal's output.
        private func resize(_ descriptor: Int32, columns: UInt16, rows: UInt16) {
            var size = winsize(ws_row: rows, ws_col: columns, ws_xpixel: 0, ws_ypixel: 0)
            #if canImport(Glibc)
                let result = unsafe ioctl(descriptor, UInt(TIOCSWINSZ), &size)
            #else
                let result = unsafe ioctl(descriptor, TIOCSWINSZ, &size)
            #endif
            #expect(result == 0)
        }

        /// The mode can be on though TUI never set it. One report then pinned the
        /// size: a window resized while the app was stopped, which sends the app
        /// no report, was drawn at the old size from then on.
        @Test("A report is forgotten once the terminal measures a size other than the one it had when the report came")
        func reportIsOutdatedByALaterMeasurement() throws {
            var controller: Int32 = -1
            var device: Int32 = -1
            try unsafe #require(openpty(&controller, &device, nil, nil, nil) == 0)
            defer {
                close(controller)
                close(device)
            }
            resize(device, columns: 164, rows: 50)
            let terminal = terminal(reading: Array("\u{1B}[48;50;164;0;0tq".utf8))
            terminal.outputDescriptor = device
            _ = terminal.readEvent()
            #expect(terminal.getSize() == (164, 50))
            #expect(terminal.getSize() == (164, 50), "and it stands while the measurement does")

            // Resized with the app stopped: the kernel knows, and no report came.
            resize(device, columns: 90, rows: 30)
            // (Not `getSize()` here: with the report gone, a `COLUMNS` this
            // process was started with would be the answer.)
            #expect(terminal.standingWindowSizeReport() == nil)
            #expect(terminal.windowGrid() == (90, 30))
            #expect(terminal.reportedWindowSize == nil)

            // A report that disagrees with the measurement it came with still wins,
            // as the browser page's does: only a change since outdates it.
            terminal.reportedWindowSize = (70, 20)
            terminal.measuredAtWindowSizeReport = (90, 30)
            #expect(terminal.getSize() == (70, 20))
        }
    #endif
}
