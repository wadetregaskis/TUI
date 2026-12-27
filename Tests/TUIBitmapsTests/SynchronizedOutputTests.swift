//  🖥️ TUI — A Terminal UI framework for Swift
//  SynchronizedOutputTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

/// A frame that writes a row holds the terminal's display while it is drawn
/// (DEC mode 2026), and nothing else does. Step V2 of the Ghostty
/// adoption (`Documentation/Historical/Terminals/Ghostty VT reference adoption study.md`, O1).
@MainActor
@Suite("Synchronized output (DEC mode 2026)")
struct SynchronizedOutputTests {

    private static let begin = "\u{1B}[?2026h"
    private static let end = "\u{1B}[?2026l"

    /// One frame: `transmissions` first, as the render loop writes pending
    /// images, then the hold's begin, then an `x` at column 1, 5, 9… of each
    /// of `rows`.
    private func frame(on terminal: Terminal, transmissions: String = "", rows: [Int], spansPerRow: Int = 1) {
        terminal.beginFrame()
        if !transmissions.isEmpty { terminal.write(transmissions) }
        terminal.beginSynchronizedUpdate()
        for row in rows {
            for span in 0..<spansPerRow {
                terminal.moveCursor(toRow: row, column: 1 + span * 4)
                terminal.write("x")
            }
        }
        terminal.endFrame()
    }

    @Test("A frame that writes more than one row is held once, in the one write that sends it")
    func multiRowFrameIsHeld() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        frame(on: terminal, rows: [2, 3])
        let held: [String] = [Self.begin + "\u{1B}[2;1Hx\u{1B}[3;1Hx" + Self.end]
        #expect(output.writes == held)
        #expect(terminal.lastFrameData == Array(output.bytes.utf8), "the frame dump sees what was sent")
    }

    /// One row is enough: a changed row is rewritten whole, `ESC[2K` and
    /// then its content, and a long one reaches the terminal in several
    /// reads, so Ghostty could paint it erased — a focused toggle's breath
    /// beside a picture drawn in glyphs flickered so (#27, 2026-10-29).
    @Test("A frame that writes one row, in however many spans, is held too")
    func singleRowFrameIsHeld() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        frame(on: terminal, rows: [5], spansPerRow: 3)
        let held: [String] = [Self.begin + "\u{1B}[5;1Hx\u{1B}[5;5Hx\u{1B}[5;9Hx" + Self.end]
        #expect(output.writes == held)
        #expect(terminal.lastFrameData == Array(output.bytes.utf8))
    }

    @Test("A frame that writes nothing sends nothing")
    func emptyFrameWritesNothing() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        frame(on: terminal, rows: [])
        #expect(output.writes.isEmpty)
    }

    @Test("Image transmissions go before the hold, and a frame that draws nothing goes out either side of its unused marker")
    func transmissionsStayOutsideTheHold() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let graphics = "\u{1B}_Ga=t,i=1;AAAA\u{1B}\\"
        frame(on: terminal, transmissions: graphics, rows: [1, 2])
        let held: [String] = [graphics + Self.begin + "\u{1B}[1;1Hx\u{1B}[2;1Hx" + Self.end]
        #expect(output.writes == held)

        output.clear()
        frame(on: terminal, transmissions: graphics, rows: [])
        #expect(output.writes == [graphics] as [String])
        #expect(terminal.lastFrameData == Array(graphics.utf8))
    }

    @Test("TUI_SYNCHRONIZED_OUTPUT=0 holds nothing, and owes nothing")
    func offSwitch() {
        let (terminal, output) = ScriptedTerminalOutput.terminal(
            environment: ["TUI_SYNCHRONIZED_OUTPUT": "0"])
        frame(on: terminal, rows: [1, 2, 3])
        #expect(output.writes == ["\u{1B}[1;1Hx\u{1B}[2;1Hx\u{1B}[3;1Hx"] as [String])
        #expect(!terminal.signalDebt.contains(Self.end))
        #expect(Terminal.synchronizedOutputAllowed(environment: [:]))
        #expect(Terminal.synchronizedOutputAllowed(environment: ["TUI_SYNCHRONIZED_OUTPUT": "1"]))
    }

    /// tmux answers a hold's end by repainting the whole pane at its client.
    @Test("Under tmux a frame isn't held, unless the variable asks for it")
    func notUnderTmux() {
        let tmux = "/private/tmp/tmux-501/default,1,0"
        #expect(!Terminal.synchronizedOutputAllowed(environment: ["TMUX": tmux]))
        #expect(Terminal.synchronizedOutputAllowed(environment: ["TMUX": tmux, "TUI_SYNCHRONIZED_OUTPUT": "1"]))
        #expect(!Terminal.synchronizedOutputAllowed(environment: ["TMUX": tmux, "TUI_SYNCHRONIZED_OUTPUT": "0"]))
        let (terminal, output) = ScriptedTerminalOutput.terminal(environment: ["TMUX": tmux])
        frame(on: terminal, rows: [1, 2, 3])
        #expect(output.writes == ["\u{1B}[1;1Hx\u{1B}[2;1Hx\u{1B}[3;1Hx"] as [String])
    }

    @Test("The end marker is the first thing the teardown sends, and leads the debt a fatal signal pays")
    func endMarkerInTeardownAndDebt() {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        terminal.enableRawMode()
        #expect(terminal.signalDebt.hasPrefix(Self.end))
        output.clear()
        terminal.disableRawMode()
        #expect(output.writes.first?.hasPrefix(Self.end) == true)
    }

    #if !canImport(WASILibc)
    @Test("The longest debts fit the buffers a signal handler writes from")
    func debtFits() {
        // Ghostty's: it is handed Shift back, and its pointer's shape put back
        // once one has been sent, on top of everything else.
        let (terminal, _) = ScriptedTerminalOutput.terminal(environment: ["TERM_PROGRAM": "ghostty"])
        terminal.enterAlternateScreen()
        terminal.enableRawMode()
        terminal.showPointerShape(.link)
        terminal.keyboardFlagsPushed = true
        terminal.pinnedGraphemeClustering = true
        _ = terminal.hostState.show(title: "Notes")
        _ = terminal.hostState.show(progress: .indeterminate, atNanos: 0)
        #expect(terminal.signalDebt.contains("\u{1B}]22;"), "the pointer's reset is not in the debt posed")
        #expect(terminal.signalDebt.utf8.count <= FatalSignalTerminalRestore.capacity)
        #expect(terminal.quitDebt.utf8.count <= FatalSignalTerminalRestore.capacity)

        // And a quit's, the deletes for more images than its farewell holds.
        let images = TerminalImageStore()
        for index in 0..<1000 {  // more than the ~600 deletes the farewell holds
            _ = images.placeholderRows(
                token: "t\(index)",
                signature: TerminalImageSignature(
                    source: .file("s\(index)"), rawWidth: 1, rawHeight: 1, pixelWidth: 1, pixelHeight: 1,
                    colorMode: .trueColor, toneCurve: nil, edgeContrast: 0, dithering: .none,
                    monoInk: RGBA(r: 255, g: 255, b: 255), monoPaper: RGBA(r: 0, g: 0, b: 0),
                    terminalColors: .unknown),
                columns: 1, rows: 1, pixels: { ([0x80, 0x80, 0x80, 0xFF], .rgba, 1, 1) })
        }
        terminal.oweFarewell(for: images)
        #expect(terminal.quitFarewell.utf8.count > Terminal.quitFarewellCapacity - 32, "filled")
        #expect(terminal.quitFarewell.utf8.count <= Terminal.quitFarewellCapacity)
        #expect(terminal.quitDebt.utf8.count <= FatalSignalTerminalRestore.quitCapacity)
        terminal.keyboardFlagsPushed = false
    }
    #endif

    /// `write` that takes `firstWrite` bytes, then fails with `error` (`EIO`
    /// unless a test says otherwise) `times` times, then takes everything,
    /// recording what it took.
    private final class FlakyOutput {
        let firstWrite: Int
        let error: Int32
        let times: Int
        var taken: [UInt8] = []
        var calls = 0

        init(firstWrite: Int, failingWith error: Int32 = EIO, times: Int = 1) {
            self.firstWrite = firstWrite
            self.error = error
            self.times = times
        }

        func write(_ base: UnsafePointer<UInt8>, _ count: Int) -> Int {
            calls += 1
            let length: Int
            switch calls {
            case 1: length = min(count, firstWrite)
            case 2...(1 + times):
                errno = error
                return -1
            default: length = count
            }
            unsafe taken.append(contentsOf: UnsafeBufferPointer(start: base, count: length))
            return length
        }
    }

    /// A descriptor a crashed program left non-blocking reports `EAGAIN` when
    /// full, and the end marker's retry right after met the same. The hold
    /// then lasted until the next held frame, which could be a while.
    @Test("A held frame on a full non-blocking descriptor waits for room and goes out whole, end marker and all")
    func fullNonBlockingDescriptorWaits() {
        let frame = Array((Self.begin + "\u{1B}[1;1Hx\u{1B}[2;1Hx" + Self.end).utf8)
        let output = FlakyOutput(firstWrite: 12, failingWith: EAGAIN, times: 2)
        var waits = 0
        frame.withUnsafeBufferPointer { buffer in
            unsafe Terminal.writeFrame(
                buffer, omitting: nil, holdsDisplay: true, through: output.write,
                waitingForRoom: {
                    waits += 1
                    return true
                })
        }
        #expect(output.taken == frame, "every byte once, in order")
        #expect(waits == 2, "once per EAGAIN")

        let stuck = FlakyOutput(firstWrite: 12, failingWith: EAGAIN, times: 1)
        frame.withUnsafeBufferPointer { buffer in
            unsafe Terminal.writeFrame(
                buffer, omitting: nil, holdsDisplay: true, through: stuck.write, waitingForRoom: { false })
        }
        #expect(
            stuck.taken == Array(frame.prefix(12)) + Array(Self.end.utf8),
            "a wait that gives up is a failed write: the end marker follows on its own")
    }

    @Test("A write that gives up partway through a held frame is followed by the end marker on its own")
    func failedWriteLetsGo() {
        let frame = Array((Self.begin + "\u{1B}[1;1Hx\u{1B}[2;1Hx" + Self.end).utf8)
        let output = FlakyOutput(firstWrite: 12)
        frame.withUnsafeBufferPointer { buffer in
            unsafe Terminal.writeFrame(buffer, omitting: nil, holdsDisplay: true, through: output.write)
        }
        let expected: [UInt8] = Array(frame.prefix(12)) + Array(Self.end.utf8)
        #expect(output.taken == expected)

        let unheld = Array("\u{1B}[1;1Hx".utf8)
        let quiet = FlakyOutput(firstWrite: 3)
        unheld.withUnsafeBufferPointer { buffer in
            unsafe Terminal.writeFrame(buffer, omitting: nil, holdsDisplay: false, through: quiet.write)
        }
        let firstWrite: [UInt8] = Array(unheld.prefix(3))
        #expect(quiet.taken == firstWrite, "a frame that held nothing owes nothing")
    }

    @Test("A rendered frame's hold begins after its image transmissions and before its first cell")
    func renderLoopHoldsAfterTransmissions() throws {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let harness = RenderLoopHarness()
        let loop = harness.loop(PictureApp(), on: terminal)
        KittyGraphics.withSupport(true) { _ = loop.render() }

        let bytes = output.bytes
        let transmission = try #require(bytes.range(of: "a=t,"), "the frame sends its picture")
        let hold = try #require(bytes.range(of: Self.begin))
        let firstMove = try #require(bytes.range(of: "\u{1B}\\[[0-9]+;[0-9]+H", options: .regularExpression))
        #expect(transmission.upperBound <= hold.lowerBound)
        #expect(hold.upperBound <= firstMove.lowerBound)
        #expect(bytes.hasSuffix(Self.end))
        #expect(bytes.components(separatedBy: Self.begin).count == 2, "held once")
    }

    /// A picture that changes — another photo after a navigation, the same one
    /// at the resolution a new box needs — is swapped in one held update: the
    /// new one transmitted under an id of its own ahead of the hold, and the
    /// old one deleted inside it, after the cells that stop naming it. Until
    /// 2026-10-27 the old one was deleted first and the new one sent on the
    /// same id, all ahead of the hold: blank for as long as the bytes took to
    /// travel, and then the new picture for a frame in the old layout (found
    /// filming the Navigation README clip).
    @Test("A picture that changes is transmitted ahead of the hold, and the old one deleted inside it after the cells")
    func renderLoopSwapsAPictureInsideTheHold() throws {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let harness = RenderLoopHarness()
        let ramp = Ramp()
        let loop = harness.loop(PictureApp(ramp: ramp), on: terminal)
        KittyGraphics.withSupport(true) { _ = loop.render() }
        let first = try #require(output.bytes.firstMatch(of: /a=t,[^\u{1B}]*?i=(\d+)/)?.1)

        output.clear()
        ramp.end = .rgb(0, 255, 0)
        KittyGraphics.withSupport(true) { _ = loop.render() }
        let bytes = output.bytes
        let transmission = try #require(bytes.range(of: "a=t,"), "the new picture is sent")
        let second = try #require(bytes.firstMatch(of: /a=t,[^\u{1B}]*?i=(\d+)/)?.1)
        #expect(second != first, "on an id of its own")
        let hold = try #require(bytes.range(of: Self.begin))
        let firstMove = try #require(bytes.range(of: "\u{1B}\\[[0-9]+;[0-9]+H", options: .regularExpression))
        let delete = try #require(bytes.range(of: "a=d,d=I,q=2,i=\(first)\u{1B}"), "the old picture is deleted")
        #expect(transmission.upperBound <= hold.lowerBound, "the bytes travel before the hold")
        #expect(hold.upperBound <= firstMove.lowerBound)
        #expect(firstMove.upperBound <= delete.lowerBound, "the delete comes after the cells, inside the hold")
        // The ramp is drawn as a picture's tiles (TerminalImageStore.tileRows): each tile it changed is sent
        // afresh, and its old one deleted.
        #expect(
            bytes.components(separatedBy: "a=d").count == bytes.components(separatedBy: "a=t,").count,
            "one delete for each tile sent again, nothing else deleted")
        #expect(bytes.hasSuffix(Self.end))
    }
}

/// The far end of ``PictureApp``'s ramp, which a test changes between frames
/// to change the picture.
private final class Ramp {
    var end: Color = .rgb(0, 0, 255)
}

/// A picture above a line of text: a frame of several rows that transmits an
/// image where the terminal draws them.
private struct PictureApp: App {
    let ramp: Ramp
    init() { ramp = Ramp() }
    init(ramp: Ramp) { self.ramp = ramp }
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.rgb(255, 0, 0), ramp.end], startPoint: .leading, endPoint: .trailing
                )
                .frame(width: 10, height: 2)
                Text("below")
            }
        }
    }
}
