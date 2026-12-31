//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputCaptureTests.swift
//
//  What an app prints while TUI draws: kept in order in a file, written out
//  once the terminal is handed back, put back for a hand-off, and named by the
//  crash path. Every test that points descriptors 1 and 2 elsewhere does it in
//  an exit test, whose body runs in a process of its own.
//
//  Created by Wade Tregaskis
//  License: MIT

// Descriptors and pipes the POSIX way; Windows's capture is OutputCapture+Windows.swift.
#if !canImport(WASILibc) && !os(Windows)

import Foundation
import Synchronization
import Testing

@testable import TUIApp
import TUICore

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

@Suite("Output capture: what an app prints while TUI draws")
struct OutputCaptureTests {

    // MARK: Whether to capture

    /// Default on; pass-through under a debugger; an explicit setting wins
    /// over a debugger either way; and never without a terminal on standard
    /// output, whatever the variable says.
    @Test(
        "TUI_CAPTURE_OUTPUT decides, a debugger turns the default off, and nothing is captured without a terminal",
        arguments: [
            // (variable, stdout a terminal, debugger attached, captures)
            (String?.none, true, false, true),
            (nil, true, true, false),
            ("1", true, true, true),
            ("1", true, false, true),
            ("0", true, false, false),
            ("0", true, true, false),
            ("1", false, false, false),
            (nil, false, false, false),
            ("yes", true, false, true),
            ("yes", true, true, false),
        ] as [(String?, Bool, Bool, Bool)])
    func wanted(variable: String?, terminal: Bool, debugger: Bool, captures: Bool) {
        let environment = variable.map { ["TUI_CAPTURE_OUTPUT": $0] } ?? [:]
        #expect(
            OutputCapture.isWanted(
                environment: environment, standardOutputIsTerminal: terminal, debuggerAttached: { debugger })
                == captures)
    }

    /// No debugger runs the tests, so the kernel says none is attached.
    @Test("No debugger is attached to the tests")
    func noDebugger() {
        #expect(!DebuggerPresence.isAttached())
    }

    /// Linux's `/proc/self/status` names the tracer: zero for none.
    @Test("A TracerPid of zero is no debugger, any other is one, and a status without one says nothing")
    func tracerPID() {
        let status = "Name:\tapp\nState:\tS (sleeping)\nTracerPid:\t%@\nUid:\t501\n"
        #expect(DebuggerPresence.tracerPID(inStatus: status.replacingOccurrences(of: "%@", with: "0")) == 0)
        #expect(DebuggerPresence.tracerPID(inStatus: status.replacingOccurrences(of: "%@", with: "4242")) == 4242)
        #expect(DebuggerPresence.tracerPID(inStatus: "Name:\tapp\n") == nil)
    }

    // MARK: The spool

    /// Records come back in the order they were appended, whichever stream,
    /// each whole; a write longer than a record is split, and a record cut
    /// short by a crash is where reading stops.
    @Test("The spool keeps records in the order received, splits long ones, and stops at one cut short")
    func spoolOrder() throws {
        let spool = OutputSpool(path: Self.temporaryPath())
        defer { spool.delete() }
        #expect(!spool.exists, "made with the first record, not before")
        let long = [UInt8](repeating: 0x41, count: OutputSpool.maximumPayload + 10)
        let writes: [(CapturedStream, [UInt8])] = [
            (.standardOutput, Array("one\n".utf8)), (.standardError, Array("two\n".utf8)),
            (.standardOutput, Array("three".utf8)), (.standardError, long),
        ]
        for (stream, bytes) in writes {
            spool.append(stream, bytes[...])
        }
        var read: [(CapturedStream, [UInt8])] = []
        spool.forEachRecord { stream, payload, _ in
            read.append((stream, Array(payload)))
            return true
        }
        try #require(read.map(\.0) == [.standardOutput, .standardError, .standardOutput, .standardError, .standardError] as [CapturedStream])
        #expect(read.prefix(3).map(\.1) == writes.prefix(3).map(\.1))
        #expect(read[3].1.count == OutputSpool.maximumPayload && read[4].1.count == 10)

        // A crash in the middle of a record: the header says more than follows.
        spool.close()
        let handle = try #require(FileHandle(forWritingAtPath: spool.path))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(OutputSpool.header(.standardOutput, count: 100) + Array("cut".utf8)))
        try handle.close()
        var count = 0
        spool.forEachRecord { _, _, _ in
            count += 1
            return true
        }
        #expect(count == 5)
    }

    /// A write that fails (unwritable path or already-closed spool) must not
    /// notify the observer for a record that was never written, and a truncated
    /// header stops `forEachRecord` at the last good record.
    @Test("The spool's observer only fires for records actually written")
    func observerNotCalledWhenWriteFails() throws {
        let observed = Mutex<[String]>([])
        let unwritable = OutputSpool(
            path: "/nonexistent-tui-spool-dir-\(UUID().uuidString)/spool.log",
            observer: { _, data in
                observed.withLock { $0.append(String(bytes: data, encoding: .utf8) ?? "") }
            })
        unwritable.append(.standardOutput, Array("dropped".utf8)[...])
        #expect(unwritable.length == 0)
        #expect(observed.withLock { $0 }.isEmpty, "observer fired when file creation failed")

        let spool = OutputSpool(
            path: Self.temporaryPath(),
            observer: { _, data in
                observed.withLock { $0.append(String(bytes: data, encoding: .utf8) ?? "") }
            })
        defer { spool.delete() }
        spool.append(.standardOutput, Array("kept".utf8)[...])
        spool.close()
        spool.append(.standardOutput, Array("after-close".utf8)[...])
        #expect(observed.withLock { $0 } == ["kept"] as [String])

        // Truncated header (fewer than headerLength bytes) stops cleanly at the last good record.
        let handle = try #require(FileHandle(forWritingAtPath: spool.path))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("o000".utf8))
        try handle.close()
        var read: [String] = []
        let end = spool.forEachRecord { _, payload, _ in
            read.append(String(bytes: payload, encoding: .utf8) ?? "")
            return true
        }
        #expect(read == ["kept"] as [String])
        #expect(end == OutputSpool.headerLength + 4)
        #expect(spool.forEachRecord(from: -1) { _, _, _ in true } == -1)
    }

    @Test("The spool reports write and read I/O failures once per instance")
    func ioErrorsEmitDiagnosticOnce() throws {
        let diagPath = Self.temporaryPath()
        let filePath = Self.temporaryPath()
        defer {
            try? FileManager.default.removeItem(atPath: diagPath)
            try? FileManager.default.removeItem(atPath: filePath)
        }

        // Write failure: a read-only handle rejects writes with EBADF/EACCES.
        // Non-empty so Foundation issues read(2) on the write-only handle below
        // instead of returning nil immediately at size 0.
        try Data("x".utf8).write(to: URL(fileURLWithPath: filePath))
        let readOnly = try #require(FileHandle(forReadingAtPath: filePath))
        let observed = Mutex<Int>(0)
        let writeSpool = OutputSpool(
            path: filePath, handle: readOnly, diagnosticDestination: diagPath,
            observer: { _, _ in observed.withLock { $0 += 1 } })
        defer { writeSpool.close() }
        writeSpool.append(.standardOutput, Array("first".utf8)[...])
        writeSpool.append(.standardOutput, Array("second".utf8)[...])
        #expect(writeSpool.length == 0)
        #expect(observed.withLock { $0 } == 0)
        let writeLog = try String(contentsOfFile: diagPath, encoding: .utf8)
        let writeLines = writeLog.split(separator: "\n")
        #expect(writeLines.count == 1 && writeLines[0].contains("OutputSpool write failed"), "\(writeLog)")

        // Read failure: a write-only handle seeks and then rejects read() with EBADF.
        let readSpool = OutputSpool(path: filePath, diagnosticDestination: diagPath)
        let writeOnly1 = try #require(FileHandle(forWritingAtPath: filePath))
        let writeOnly2 = try #require(FileHandle(forWritingAtPath: filePath))
        #expect(readSpool.forEachRecord(using: writeOnly1) { _, _, _ in true } == 0)
        #expect(readSpool.forEachRecord(using: writeOnly2) { _, _, _ in true } == 0)
        let combinedLog = try String(contentsOfFile: diagPath, encoding: .utf8)
        let readLines = combinedLog.split(separator: "\n").filter { $0.contains("OutputSpool read failed") }
        #expect(readLines.count == 1, "\(combinedLog)")
    }

    /// The file is the shape the documentation gives, so it can be read by
    /// eye after a crash.
    @Test("A record's header is its stream's letter, eight hex digits and a line feed")
    func header() {
        #expect(String(bytes: OutputSpool.header(.standardOutput, count: 12), encoding: .utf8) == "o0000000c\n")
        #expect(String(bytes: OutputSpool.header(.standardError, count: 65_536), encoding: .utf8) == "e00010000\n")
        #expect(OutputSpool.parseHeader(Array("e0000001f\n".utf8)).map { [$0.0 == .standardError, $0.1 == 31] } == [true, true] as [Bool]?)
        #expect(OutputSpool.parseHeader(Array("x0000001f\n".utf8)) == nil)
    }

    /// Replayed, each record goes to its own stream, in the order received:
    /// to one pipe, the streams interleave as they came.
    @Test("Replay writes each record to its stream, interleaved in the order received")
    @MainActor func replayInterleaves() throws {
        let spool = OutputSpool(path: Self.temporaryPath())
        defer { spool.delete() }
        for (stream, text) in [
            (CapturedStream.standardOutput, "1o "), (.standardError, "2e "), (.standardOutput, "3o "),
            (.standardError, "4e "), (.standardError, "5e "), (.standardOutput, "6o"),
        ] {
            spool.append(stream, Array(text.utf8)[...])
        }
        spool.close()
        let output = try ReplayPipe.make(), error = try ReplayPipe.make(), both = try ReplayPipe.make()
        OutputCapture.replay(spool, output: output.write, error: error.write)
        OutputCapture.replay(spool, output: both.write, error: both.write)
        #expect(output.readAll() == "1o 3o 6o")
        #expect(error.readAll() == "2e 4e 5e ")
        #expect(both.readAll() == "1o 2e 3o 4e 5e 6o")
    }

    // MARK: Descriptors 1 and 2, each in a process of its own

    /// What TUI draws goes to its own descriptor at once; what the app prints
    /// is kept, in the order received, and written to the real streams when
    /// the capture finishes, which deletes the file.
    @Test("Output is kept in order while captured, replayed when finished, and the file deleted")
    func captureAndReplay() async throws {
        let result = try #require(
            await #expect(
                processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]
            ) {
                // A step that fails says so on standard output (as the
                // capture leaves it: its own descriptor while capturing), and
                // the child still exits successfully, so that the parent sees
                // what it says (`report(_:on:)`).
                await MainActor.run {
                    let kept = KeptRecords()
                    guard let capture = OutputCapture.start(capturesError: true, observer: kept.observer)
                    else { return report("the capture did not start", on: STDOUT_FILENO) }
                    let terminal = capture.terminalDescriptor
                    Array("FRAME|".utf8).withUnsafeBytes { bytes in
                        _ = unsafe write(terminal, bytes.baseAddress, bytes.count)
                    }
                    print("one")
                    guard kept.next("one", reportingTo: terminal) else { return }
                    FileHandle.standardError.write(Data("two\n".utf8))
                    guard kept.next("two", reportingTo: terminal) else { return }
                    print("three")
                    guard kept.next("three", reportingTo: terminal) else { return }
                    var streams: [CapturedStream] = []
                    capture.spool.forEachRecord { stream, _, _ in
                        streams.append(stream)
                        return true
                    }
                    guard streams == [.standardOutput, .standardError, .standardOutput] else {
                        return report("the records' streams were \(streams)", on: terminal)
                    }
                    let path = capture.spool.path
                    capture.finish()
                    if FileManager.default.fileExists(atPath: path) {
                        report("the file was left", on: STDOUT_FILENO)
                    }
                }
                exit(0)
            })
        #expect(String(bytes: result.standardOutputContent, encoding: .utf8) == "FRAME|one\nthree\n")
        #expect((String(bytes: result.standardErrorContent, encoding: .utf8) ?? "").hasSuffix("two\n"))
    }

    /// A picture's draw points descriptor 2 at `/dev/null` for its length, on
    /// another thread, and a quit does not cancel it. The replay wrote standard
    /// error's records to 2, so they went to `/dev/null` and the file was deleted.
    @Test("Standard error is replayed to its own descriptor, though a picture's draw has 2 on /dev/null at the quit")
    func replayWhileAPictureIsDrawn() async throws {
        let result = try #require(
            await #expect(processExitsWith: .success, observing: [\.standardErrorContent]) {
                await MainActor.run {
                    let kept = KeptRecords()
                    guard let capture = OutputCapture.start(capturesError: true, observer: kept.observer)
                    else { return report("the capture did not start", on: STDOUT_FILENO) }
                    FileHandle.standardError.write(Data("two\n".utf8))
                    guard kept.next("two", reportingTo: capture.terminalDescriptor) else { return }
                    // A draw's redirect, by its own steps
                    // (`PlatformImageLoader.suppressingStandardError`), left in
                    // place as a draw still under way leaves it.
                    StandardError.lock.withLock { redirect in
                        redirect.discards += 1
                        let devNull = unsafe open("/dev/null", O_WRONLY)
                        redirect.setAside = dup(STDERR_FILENO)
                        dup2(devNull, STDERR_FILENO)
                        close(devNull)
                    }
                    capture.finish()
                }
                exit(0)
            })
        #expect((String(bytes: result.standardErrorContent, encoding: .utf8) ?? "").hasSuffix("two\n"))
    }

    /// More than a pipe holds, written in one go: the drain keeps up, so the
    /// write returns, and every byte is replayed.
    @Test("Output larger than a pipe's buffer neither blocks the app nor is lost")
    func largeOutput() async throws {
        let size = 2 * 1024 * 1024  // the child's own copy below: an exit test captures nothing
        let result = try #require(
            await #expect(
                processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]
            ) {
                // A drain that stopped would block the write for ever: the
                // alarm ends the child instead, saying so on standard error,
                // which is not captured here, and exiting successfully, so
                // that the parent sees it (`report(_:on:)`). Five minutes, not
                // one: beside a busy machine (a test run among builds) one run
                // of 40 took 42 s where 1 to 2 s is usual, and one in a full
                // suite passed 60.
                signal(SIGALRM) { _ in
                    let said = Array("\n[FAILED: the write and the replay took more than 300 s]\n".utf8)
                    said.withUnsafeBytes { _ = unsafe write(STDERR_FILENO, $0.baseAddress, $0.count) }
                    _exit(0)
                }
                alarm(300)
                await MainActor.run {
                    guard let capture = OutputCapture.start(capturesError: false)
                    else { return report("the capture did not start", on: STDERR_FILENO) }
                    let bytes = (0..<(2 * 1024 * 1024)).map { UInt8(truncatingIfNeeded: $0 % 251) }
                    bytes.withUnsafeBufferPointer { buffer in
                        _ = unsafe Terminal.writeAll(
                            buffer.baseAddress!, buffer.count, through: { unsafe write(1, $0, $1) })
                    }
                    capture.finish()
                }
                exit(0)
            })
        // Not all UTF-8: the testing library's own writes are there too. Latin-1
        // reads any bytes, and the mark is ASCII.
        let errors = String(bytes: result.standardErrorContent, encoding: .isoLatin1) ?? ""
        #expect(!errors.contains("[FAILED:"), "\(errors)")
        let output = result.standardOutputContent
        #expect(output.count == size)
        #expect(output.enumerated().allSatisfy { $0.element == UInt8(truncatingIfNeeded: $0.offset % 251) })
    }

    /// A hand-off (a suspend, an editor) gives the program the real streams
    /// for its duration, and capturing begins again after.
    @Test("A hand-off puts the streams back for its duration, and captures again after")
    func handOff() async throws {
        let result = try #require(
            await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
                await MainActor.run {
                    guard let capture = OutputCapture.start(capturesError: false)
                    else { return report("the capture did not start", on: STDOUT_FILENO) }
                    print("before")
                    capture.suspend()
                    print("during")
                    capture.resume()
                    print("after")
                    capture.finish()
                }
                exit(0)
            })
        #expect(String(bytes: result.standardOutputContent, encoding: .utf8) == "during\nbefore\nafter\n")
    }

    /// An app's own `exit()` mid-run is a normal end: the `atexit` handler
    /// restores the terminal, then writes out what was kept, in order,
    /// including what the C library still held, and deletes the file. The
    /// child says where its file is, on standard output, before capturing.
    @Test("An app's own exit() restores the terminal, then writes out what was kept and deletes the file")
    func exitReplays() async throws {
        let result = try #require(
            await #expect(
                processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]
            ) {
                await MainActor.run {
                    let path = OutputSpool.newPath()
                    print("SPOOL \(path)")
                    let kept = KeptRecords()
                    guard
                        let capture = OutputCapture.start(
                            spoolPath: path, capturesError: true, observer: kept.observer)
                    else { return report("the capture did not start", on: STDOUT_FILENO) }
                    FatalSignalTerminalRestore.arm(
                        owing: "", onQuit: "RESTORED|", restoring: nil, writingTo: capture.terminalDescriptor)
                    print("one")
                    FileHandle.standardError.write(Data("two\n".utf8))
                    // A wait that fails says so, and the exit goes on: the
                    // parent sees what it says (`report(_:on:)`).
                    guard kept.next("one and two", reportingTo: capture.terminalDescriptor) else { return }
                    // Held by the C library at the exit: no line feed.
                    print("three", terminator: "")
                }
                exit(0)
            })
        let output = String(bytes: result.standardOutputContent, encoding: .utf8) ?? ""
        let lines = output.split(separator: "\n", maxSplits: 1)
        let path = try #require(lines.first.map { String($0.dropFirst("SPOOL ".count)) })
        #expect(lines.last == "RESTORED|one\nthree")
        #expect((String(bytes: result.standardErrorContent, encoding: .utf8) ?? "").hasSuffix("two\n"))
        #expect(!FileManager.default.fileExists(atPath: path), "the file is deleted")
    }

    /// A crash can't replay: the handler says where the file is, and leaves
    /// the file, whose records are what was printed.
    @Test("A crash names the spool, which keeps what was printed")
    func crashNamesTheSpool() async throws {
        let result = try #require(
            await #expect(processExitsWith: .failure, observing: [\.standardOutputContent]) {
                await MainActor.run {
                    FatalSignalTerminalRestore.arm(owing: "", onQuit: "", restoring: nil)
                    let kept = KeptRecords()
                    guard let capture = OutputCapture.start(capturesError: false, observer: kept.observer)
                    else { exit(10) }
                    print("kept before the crash")
                    guard kept.next("the line", reportingTo: capture.terminalDescriptor) else { exit(11) }
                }
                abort()
            })
        let said = String(bytes: result.standardOutputContent, encoding: .utf8) ?? ""
        let path = try #require(
            said.split(separator: "\n").lazy.compactMap { (line: Substring) -> String? in
                line.split(separator: " ").last.map(String.init).flatMap { (word: String) -> String? in word.hasSuffix(".log") ? word : nil }
            }.first,
            "the handler names the file: \(said)")
        defer { try? FileManager.default.removeItem(atPath: path) }
        var kept = ""
        OutputSpool(path: path).forEachRecord { _, payload, _ in
            kept += String(bytes: payload, encoding: .utf8) ?? ""
            return true
        }
        #expect(kept == "kept before the crash\n")
    }

    // MARK: Helpers

    /// A path for a spool in the temporary folder.
    static func temporaryPath() -> String {
        OutputSpool.newPath()
    }
}

/// Says in an exit test's child what went wrong, on `descriptor`, for the
/// parent's check of the output to show. Not an exit status: a child that ends
/// other than as `#expect(processExitsWith:)` asks hands the parent nothing,
/// neither its status nor its output, so the failure would say only that it
/// was not a success.
private func report(_ what: String, on descriptor: Int32) {
    let said = Array("\n[FAILED: \(what)]\n".utf8)
    said.withUnsafeBytes { _ = unsafe write(descriptor, $0.baseAddress, $0.count) }
}

/// The records the drain keeps, each a signal: a test waits for the next one
/// where it wants the drain to have kept what was printed, rather than
/// sleeping and looking.
private struct KeptRecords {
    private let semaphore = DispatchSemaphore(value: 0)

    /// The capture's observer, called on the drain's thread once a record is
    /// in the file.
    var observer: @Sendable (CapturedStream, Data) -> Void {
        let semaphore = semaphore
        return { _, _ in semaphore.signal() }
    }

    // Measured (OC-STALL, 2026-12-14): beside two writers syncing 1 GB files,
    // 64 waits of 65 took under a millisecond and the slowest 0.9 s, the
    // first record's, which makes the file; a test whose waits came to 0.9 s
    // took 9.6 s, the rest in the child starting, its code read from the busy
    // disk. CPU load changed nothing. Gate 233's failures, two at once in a
    // suite beside two builds, fit a disk stall in the child, not the drain.
    /// Waits up to a minute for the next record: whether it was kept. A wait
    /// that fails says so on `descriptor`, naming `step` and how long it
    /// waited (``report(_:on:)``). A minute, where a record takes well under
    /// a second: what the child does first on a busy disk reads its code from
    /// it, and that is what was slow, not the capture.
    func next(_ step: String, reportingTo descriptor: Int32) -> Bool {
        let started = ContinuousClock.now
        guard semaphore.wait(timeout: .now() + 60) != .success else { return true }
        report("no record of \(step) kept after \(ContinuousClock.now - started)", on: descriptor)
        return false
    }
}

/// Both ends of a pipe, for a replay to write into.
private struct ReplayPipe {
    let read: Int32
    let write: Int32

    static func make() throws -> Self {
        var ends: [Int32] = [-1, -1]
        try unsafe #require(pipe(&ends) == 0)
        return Self(read: ends[0], write: ends[1])
    }

    /// Closes the write end and reads everything written.
    func readAll() -> String {
        close(write)
        defer { close(read) }
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = unsafe Foundation.read(read, &chunk, chunk.count)
            guard count > 0 else { break }
            bytes += chunk[0..<count]
        }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }
}

#endif
