//  🖥️ TUI — A Terminal UI framework for Swift
//  SystemClipboardTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// The system clipboard is a helper process, which wasip1 cannot start: its
// `SystemClipboard` is a stub.
// Windows reaches its clipboard through the system's API, with no helper to run:
// WindowsConsoleTests.swift.
#if !canImport(WASILibc) && !os(Windows)

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

/// Drives ``SystemClipboard``'s bounded child I/O against scripted stand-ins
/// for the real helpers, because the failure modes it exists to survive can't
/// be arranged with the genuine clipboard: a helper that exits without
/// reading (xclip with no display), one that stops reading mid-payload
/// (wedged X connection), and one that never closes its stdout. The old
/// implementation blocked forever — or died on SIGPIPE — in exactly these
/// cases, from a synchronous Ctrl+C/V/X on the main actor.
@Suite("System Clipboard child I/O")
struct SystemClipboardTests {
    /// Comfortably past the ~64 KB pipe buffer, so a child that isn't reading
    /// forces the writer into the would-block path.
    private static let bigPayload = Data(repeating: 0x41, count: 1_000_000)

    /// The deadline for exchanges that are supposed to SUCCEED.
    ///
    /// Those tests assert the data path — every byte written, every byte read
    /// back — and not that it happens quickly. `defaultDeadline` (2 s) is the
    /// right bound for a *real* clipboard helper, but using it here makes the
    /// assertion a race against the wall clock: this suite runs alongside 530
    /// others, and on a saturated machine a `/bin/sh` spawn, a pipe exchange
    /// and the reap can exceed 2 s with nothing wrong at all. Measured: these
    /// failed about one run in three, always as `result == nil` a hair past
    /// the deadline (2.156 s against 2 s), and that is what turned CI red on
    /// whichever lane lost the lottery.
    ///
    /// Promptness is still covered, by the deadline tests above: they assert a
    /// timeout *does* happen, and load only makes those more certain, never
    /// less. So the timing assertions live where load helps them, and the
    /// correctness assertions no longer depend on the scheduler.
    private static let generousDeadline: TimeInterval = 60

    /// Wall-clock guard: generous enough for a loaded machine, tight enough
    /// to prove nothing waited on a 30-second child.
    private func expectPrompt(_ start: DispatchTime, within seconds: Double = 5) {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
        #expect(elapsed < seconds, "bounded I/O must not wait on a wedged child (took \(elapsed)s)")
    }

    @Test("A payload to a child that exits without reading fails cleanly (no SIGPIPE death)")
    func writeToChildThatExitsEarly() {
        let start = DispatchTime.now()
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "exit 0"],
            writing: Self.bigPayload, readsOutput: false
        )
        #expect(result == nil, "an unread payload is a failed copy, reported cleanly")
        expectPrompt(start)
    }

    @Test("A child that stops reading mid-payload is abandoned at the deadline")
    func writeToChildThatStopsReading() {
        let start = DispatchTime.now()
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "sleep 30"],
            writing: Self.bigPayload, readsOutput: false, deadline: 0.3
        )
        #expect(result == nil)
        expectPrompt(start)
    }

    @Test("A child that never closes its stdout is abandoned at the deadline")
    func readFromChildThatHangs() {
        let start = DispatchTime.now()
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "printf hi; sleep 30"],
            writing: nil, readsOutput: true, deadline: 0.3
        )
        #expect(result == nil, "a half-delivered paste is worse than none")
        expectPrompt(start)
    }

    /// One that did would hold it open: the child it was made for would wait
    /// for the end of its input until the other exited.
    @Test("No other child inherits an end of a helper's pipe")
    func pipeIsNotInherited() {
        let pipe = Pipe.notInherited()
        for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] {
            #expect(fcntl(end.fileDescriptor, F_GETFD) & FD_CLOEXEC != 0)
        }
    }

    @Test("A well-behaved copy of a large payload succeeds")
    func largeWriteSucceeds() {
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "cat > /dev/null"],
            writing: Self.bigPayload, readsOutput: false, deadline: Self.generousDeadline
        )
        #expect(result != nil)
    }

    @Test("A well-behaved paste of a large payload succeeds")
    func largeReadSucceeds() {
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "head -c 200000 /dev/zero"],
            writing: nil, readsOutput: true, deadline: Self.generousDeadline
        )
        #expect(result?.count == 200_000)
    }

    /// Small enough to fit both pipe buffers: the exchange writes everything
    /// before reading (real clipboard exchanges are one-directional, so the
    /// sequencing never matters there).
    @Test("A round-trip through cat preserves the bytes")
    func roundTrip() {
        let payload = Data("hello clipboard ✂️".utf8)
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "cat"],
            writing: payload, readsOutput: true, deadline: Self.generousDeadline
        )
        #expect(result == payload)
    }

    /// No helper appends a line break of its own (`wl-paste` is asked not to),
    /// so the one a paste ends with is the text's: a cut whole line pasted
    /// elsewhere must keep it, or it joins the line after it.
    @Test("A paste keeps the text's own trailing line break")
    func pasteKeepsTrailingLineBreak() {
        let text = SystemClipboard.textFromHelper(
            tool: "/bin/sh", arguments: ["-c", "printf 'a\\n'"], deadline: Self.generousDeadline)
        #expect(text == "a\n")
    }

    /// pbcopy(1): "pbcopy and pbpaste use locale environment variables to
    /// determine the encoding to be used for input and output… If an encoding
    /// cannot be determined from the locale, the standard C encoding will be
    /// used." TUI writes and reads UTF-8 whatever the app's locale is.
    @Test(
        "A helper that follows the locale is run in a UTF-8 one, whatever the app was started with",
        arguments: [
            ["LC_ALL": "C", "LANG": "C", "HOME": "/h"],
            ["HOME": "/h"],
            ["LC_CTYPE": "ISO8859-1", "LANG": "fr_FR.ISO8859-1", "HOME": "/h"],
        ])
    func localeFollowingHelperGetsUTF8(appEnvironment: [String: String]) throws {
        let helper = SystemClipboard.Helper(
            copyTool: "/usr/bin/pbcopy", copyArguments: [], pasteTool: "/usr/bin/pbpaste", pasteArguments: [],
            followsLocale: true)
        let environment = try #require(helper.environment(from: appEnvironment))
        #expect(environment["LC_ALL"] == nil, "it would outrank LC_CTYPE")
        #expect(environment["LC_CTYPE"] == "UTF-8")
        #expect(environment["LANG"] == appEnvironment["LANG"])
        #expect(environment["HOME"] == "/h")
        // And it is what the helper is started with.
        let seen = SystemClipboard.textFromHelper(
            tool: "/bin/sh", arguments: ["-c", "printf '%s/%s' \"$LC_CTYPE\" \"${LC_ALL-unset}\""],
            deadline: Self.generousDeadline, environment: environment)
        #expect(seen == "UTF-8/unset")
    }

    @Test("A helper that passes bytes through keeps the app's environment, its display included")
    func byteHelperKeepsTheEnvironment() {
        let helper = SystemClipboard.Helper(
            copyTool: "/usr/bin/xclip", copyArguments: [], pasteTool: "/usr/bin/xclip", pasteArguments: [])
        #expect(helper.environment(from: ["LC_ALL": "C", "DISPLAY": ":0"]) == nil)
    }

    #if os(macOS)
        @Test("macOS's pbcopy and pbpaste are the helper that follows the locale")
        func pasteboardHelperFollowsLocale() {
            let helpers = SystemClipboard.helpers(environment: [:], exists: { _ in true })
            #expect(helpers.map(\.followsLocale) == [true])
        }
    #endif

    @Test("A missing tool reports failure instead of throwing")
    func missingTool() {
        let result = SystemClipboard.run(
            tool: "/nonexistent/definitely-not-a-clipboard", arguments: [],
            writing: Data("x".utf8), readsOutput: false
        )
        #expect(result == nil)
    }

    @Test("A non-zero exit reports failure")
    func failingTool() {
        let result = SystemClipboard.run(
            tool: "/bin/sh", arguments: ["-c", "exit 3"],
            writing: nil, readsOutput: true
        )
        #expect(result == nil)
    }

    @Test("Non-finite and extreme deadlines convert without trapping")
    func nonFiniteDeadlinesDoNotTrap() {
        #expect(SystemClipboard.deadlineNanoseconds(.nan) == 0)
        #expect(SystemClipboard.deadlineNanoseconds(-.infinity) == 0)
        #expect(SystemClipboard.deadlineNanoseconds(-1.0) == 0)
        #expect(SystemClipboard.deadlineNanoseconds(0) == 0)
        #expect(SystemClipboard.deadlineNanoseconds(.infinity) == .max)
        #expect(SystemClipboard.deadlineNanoseconds(.greatestFiniteMagnitude) == .max)
        #expect(SystemClipboard.deadlineNanoseconds(2.5) == 2_500_000_000)
    }
}

#endif
