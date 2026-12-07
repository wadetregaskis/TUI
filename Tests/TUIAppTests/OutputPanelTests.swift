//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputPanelTests.swift
//
//  The Output sheet's lines, read from the spool a window at a time, and the
//  one toast that says standard error has been written to.
//
//  Created by Wade Tregaskis
//  License: MIT

#if !canImport(WASILibc)

import Foundation
import Testing

@testable import TUIApp
@testable import TUIChrome

@MainActor
@Suite("The Output sheet and its toast")
struct OutputPanelTests {

    /// A spool of `count` lines, alternating stream every `run` lines, each
    /// line written in two records to show a line is joined across them.
    private func spool(lines count: Int, run: Int = 3) -> OutputSpool {
        let spool = OutputSpool(path: OutputSpool.newPath())
        for index in 0..<count {
            let stream: CapturedStream = (index / run).isMultiple(of: 2) ? .standardOutput : .standardError
            Array("line ".utf8).withUnsafeBytes { spool.append(stream, $0) }
            Array("\(index)\n".utf8).withUnsafeBytes { spool.append(stream, $0) }
        }
        return spool
    }

    /// Lines are found through the index and read a window at a time: the
    /// last line of ten thousand reads one window's records, not the file's.
    @Test("The sheet reads the lines around the ones shown, never the whole spool")
    func windowed() {
        let spool = spool(lines: 10_000)
        defer { spool.delete() }
        let lines = OutputSpoolLines(spool: spool)
        lines.refresh()
        #expect(lines.lineCount == 10_000)
        let scanned = lines.recordsRead
        let last = lines.line(at: 9_999)
        #expect(last == CapturedLine(stream: (9_999 / 3).isMultiple(of: 2) ? .standardOutput : .standardError, text: "line 9999"))
        let read = lines.recordsRead - scanned
        // Two records a line; at most a stride back to the index's place, and a window.
        #expect(read <= 2 * (OutputSpoolLines.stride + OutputSpoolLines.windowSize))
        #expect(lines.line(at: 5_000)?.text == "line 5000")
        #expect(lines.line(at: 0)?.text == "line 0")
        #expect(lines.line(at: 10_000) == nil)
    }

    /// Standard output and standard error are told apart line by line, and a
    /// line both wrote to without a line feed between is two lines.
    @Test("Each line keeps its stream, and the other stream's output starts a line of its own")
    func streams() {
        let spool = OutputSpool(path: OutputSpool.newPath())
        defer { spool.delete() }
        for (stream, text) in [
            (CapturedStream.standardOutput, "half "), (.standardError, "warning\n"), (.standardOutput, "rest\nnext"),
        ] {
            Array(text.utf8).withUnsafeBytes { spool.append(stream, $0) }
        }
        let lines = OutputSpoolLines(spool: spool)
        lines.refresh()
        #expect(
            lines.lines(0..<10) == [
                CapturedLine(stream: .standardOutput, text: "half "),
                CapturedLine(stream: .standardError, text: "warning"),
                CapturedLine(stream: .standardOutput, text: "rest"),
                CapturedLine(stream: .standardOutput, text: "next"),
            ])
        // More arrives: the open line goes on, and the count follows.
        Array(" more\n".utf8).withUnsafeBytes { spool.append(.standardOutput, $0) }
        #expect(lines.refresh())
        #expect(lines.lineCount == 4)
        #expect(lines.line(at: 3)?.text == "next more")
    }

    /// Standard error written many times while the toast is up keeps one toast,
    /// whose count rises; once it has gone, the next writing posts another.
    @Test("Standard error posts one quiet toast, whose count goes on rising")
    func oneToast() {
        let spool = OutputSpool(path: OutputSpool.newPath())
        defer { spool.delete() }
        let service = NotificationService()
        let counts = CapturedOutputCounts()
        let panel = OutputPanel(spool: spool, counts: counts, notifications: service, requestFrame: {})
        for _ in 0..<5 {
            Array("oops\n".utf8).withUnsafeBytes { _ = counts.note(.standardError, $0) }
            panel.noteOutput()
        }
        #expect(service.activeEntries().count == 1)
        #expect(counts.errorLines.load(ordering: .relaxed) == 5)
        #expect(OutputPanel.toastMessage(lines: 5).contains("5"))
        service.dismissAll()
        service.clear()
        Array("again\n".utf8).withUnsafeBytes { _ = counts.note(.standardError, $0) }
        panel.noteOutput()
        #expect(service.activeEntries().count == 1, "a new one, once the first has gone")
    }

    /// The drain asks the main actor once for a burst of writes, not once a
    /// write.
    @Test("A burst of standard error asks the main actor once")
    func oneHopPerBurst() {
        let counts = CapturedOutputCounts()
        let asks = (0..<10).map { _ in Array("x\n".utf8).withUnsafeBytes { counts.note(.standardError, $0) } }
        #expect(asks.filter { $0 }.count == 1)
    }
}

#endif
