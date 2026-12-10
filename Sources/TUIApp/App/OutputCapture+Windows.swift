//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputCapture+Windows.swift
//
//  The Windows half of OutputCapture.swift: the C library's descriptors 1 and 2
//  pointed at pipes, while the console's own output handle stays the console's,
//  for TUI to draw through.
//
//  Created by Wade Tregaskis
//  License: MIT

#if os(Windows)

import Foundation
import Synchronization
import TUICore
import ucrt
import WinSDK

/// Catches what the app writes to standard output and standard error while TUI
/// draws on the console: the Windows half of `OutputCapture.swift`, whose type
/// documentation says what is captured and when it is written out.
///
/// What differs is where TUI's own descriptor is. Windows keeps two sets of
/// standard handles: the C library's descriptors 1 and 2, which `print`, the
/// C library's `stdout` and `stderr` and Foundation's `FileHandle` of a
/// descriptor write to, and the process's standard handles
/// (`GetStdHandle`), which TUI draws through (`StandardHandle`) and asks the
/// console's modes and size of. `_dup2` points a descriptor at a pipe and
/// sets the matching standard handle with it. So standard output's handle is
/// set back to the console straight after, and TUI keeps drawing there;
/// standard error's stays the pipe, so a library that writes to that handle is
/// caught too. A child process given the console's output handle by default
/// writes to the console: Windows has no descriptor 1 to give it.
///
/// A thread per pipe reads it, as a pipe on Windows can't be waited on with
/// another; the spool's lock keeps their records in the order they were read.
@MainActor
final class OutputCapture {
    /// The file the pipes are drained into.
    nonisolated let spool: OutputSpool

    /// Descriptors 1 and 2 as they were, to put back; standard error's `-1`
    /// where it is not captured.
    private let savedOutput: Int32
    private let savedError: Int32

    /// The process's standard handles as they were, kept as `Int` bit patterns
    /// so `OutputCapture` holds no unsafe pointer storage: the console's,
    /// which TUI draws through.
    private let consoleOutput: Int
    private let consoleError: Int

    /// The pipes' write ends, kept so ``resume()`` can point descriptors at
    /// them again: standard error's `-1` where it is not captured.
    private let outputWrite: Int32
    private let errorWrite: Int32

    /// Signalled as each reading thread ends.
    private let drained: [DispatchSemaphore]

    /// Whether descriptors 1 and 2 are the pipes now.
    private(set) var isCapturing = false

    /// Whether ``finish()`` has run.
    private var finished = false

    /// Starts capturing, or returns `nil` where a descriptor or a pipe could
    /// not be made, leaving everything as it was. The parameters are
    /// `OutputCapture.swift`'s.
    static func start(
        spoolPath: String = OutputSpool.newPath(), capturesError: Bool = isatty(2) == 1,
        observer: (@Sendable (CapturedStream, Data) -> Void)? = nil
    ) -> OutputCapture? {
        // Every C stream flushed, as `OutputCapture.swift` does: `nil` there
        // because glibc's `stdout` is a global Swift 6 won't name, and here
        // to match.
        _ = fflush(nil)
        let consoleOutput = unsafe Int(bitPattern: GetStdHandle(STD_OUTPUT_HANDLE))
        let consoleError = unsafe Int(bitPattern: GetStdHandle(STD_ERROR_HANDLE))
        let savedOutput = _dup(1)
        guard savedOutput >= 0 else { return nil }
        var made: [Int32] = [savedOutput]
        func giveUp() -> OutputCapture? {
            for descriptor in made { _ = _close(descriptor) }
            return nil
        }
        // Binary, so a line feed is kept as one, and not inherited: a child
        // gets descriptors 1 and 2, never these.
        let mode = Int32(_O_BINARY | _O_NOINHERIT)
        var output: [Int32] = [-1, -1]
        guard unsafe _pipe(&output, UInt32(OutputSpool.maximumPayload), mode) == 0 else { return giveUp() }
        made += output
        var savedError: Int32 = -1
        var error: [Int32] = [-1, -1]
        if capturesError {
            savedError = _dup(2)
            guard savedError >= 0 else { return giveUp() }
            made.append(savedError)
            guard unsafe _pipe(&error, UInt32(OutputSpool.maximumPayload), mode) == 0 else { return giveUp() }
            made += error
        }
        let spool = OutputSpool(
            path: spoolPath, observer: observer,
            created: { FatalSignalTerminalRestore.noteSpool(path: $0) })
        var sources: [(Int32, CapturedStream)] = [(output[0], .standardOutput)]
        if capturesError { sources.append((error[0], .standardError)) }
        let drained = sources.map { _ in DispatchSemaphore(value: 0) }
        let capture = OutputCapture(
            spool: spool, savedOutput: savedOutput, savedError: savedError, consoleOutput: consoleOutput,
            consoleError: consoleError, outputWrite: output[1], errorWrite: error[1], drained: drained)
        for ((descriptor, stream), done) in zip(sources, drained) {
            let thread = Thread {
                Self.drain(descriptor, stream, into: spool)
                done.signal()
            }
            thread.name = "TUI output capture"
            thread.start()
        }
        FatalSignalTerminalRestore.noteCapture(
            output: savedOutput, error: savedError, consoleOutput: consoleOutput, consoleError: consoleError)
        let writeEnds = [output[1], error[1]].filter { $0 >= 0 }
        FatalSignalTerminalRestore.noteExitEnding {
            // An app's own `exit()`, once the console is restored and the
            // descriptors put back: as `finish`, on the exiting thread.
            for end in writeEnds { _ = _close(end) }
            guard drained.allSatisfy({ $0.wait(timeout: .now() + 1) == .success }) else { return }
            spool.close()
            Self.replay(spool)
            spool.delete()
        }
        capture.resume()
        return capture
    }

    private init(
        spool: OutputSpool, savedOutput: Int32, savedError: Int32, consoleOutput: Int, consoleError: Int,
        outputWrite: Int32, errorWrite: Int32, drained: [DispatchSemaphore]
    ) {
        self.spool = spool
        self.savedOutput = savedOutput
        self.savedError = savedError
        self.consoleOutput = consoleOutput
        self.consoleError = consoleError
        self.outputWrite = outputWrite
        self.errorWrite = errorWrite
        self.drained = drained
    }

    /// Reads `descriptor` until its end, keeping each read: on a thread of its
    /// own.
    nonisolated private static func drain(_ descriptor: Int32, _ stream: CapturedStream, into spool: OutputSpool) {
        var buffer = [UInt8](repeating: 0, count: OutputSpool.maximumPayload)
        defer { _ = _close(descriptor) }
        while true {
            let count = buffer.withUnsafeMutableBytes { unsafe _read(descriptor, $0.baseAddress, UInt32($0.count)) }
            guard count > 0 else { return }
            spool.append(stream, buffer[0..<Int(count)])
        }
    }

    /// Points descriptors 1 and 2, and the standard handles, back at what they
    /// were: for a hand-off of the console, until ``resume()``.
    func suspend() {
        guard isCapturing else { return }
        _ = fflush(nil)
        StandardError.lock.withLock { _ in
            _ = _dup2(savedOutput, 1)
            if savedError >= 0 { _ = _dup2(savedError, 2) }
            _ = unsafe SetStdHandle(STD_OUTPUT_HANDLE, HANDLE(bitPattern: consoleOutput))
            _ = unsafe SetStdHandle(STD_ERROR_HANDLE, HANDLE(bitPattern: consoleError))
        }
        isCapturing = false
    }

    /// Points descriptors 1 and 2 at the pipes again, standard error's handle
    /// with them, and standard output's handle back at the console, which TUI
    /// draws through. Standard output unbuffered: the C library buffers a pipe
    /// in blocks, and on Windows asks for lines as blocks too.
    func resume() {
        guard !isCapturing, !finished else { return }
        _ = fflush(nil)
        StandardError.lock.withLock { _ in
            _ = _dup2(outputWrite, 1)
            _ = unsafe SetStdHandle(STD_OUTPUT_HANDLE, HANDLE(bitPattern: consoleOutput))
            if errorWrite >= 0 {
                _ = _dup2(errorWrite, 2)
                _ = unsafe SetStdHandle(STD_ERROR_HANDLE, HANDLE(bitPattern: _get_osfhandle(2)))
            }
        }
        _ = unsafe setvbuf(stdout, nil, _IONBF, 0)
        isCapturing = true
    }

    /// Stops capturing for good and writes out what was kept: as
    /// `OutputCapture.swift`'s. The pipes' last write ends are closed, so each
    /// reading thread reaches the end of what was written and ends; one held
    /// open by a child still running is given up on after a second.
    func finish(replays: Bool = true) {
        guard !finished else { return }
        FatalSignalTerminalRestore.noteExitEnding(nil)
        suspend()
        finished = true
        _ = _close(outputWrite)
        if errorWrite >= 0 { _ = _close(errorWrite) }
        for done in drained { _ = done.wait(timeout: .now() + 1) }
        FatalSignalTerminalRestore.noteCapture(output: -1, error: -1, consoleOutput: 0, consoleError: 0)
        FatalSignalTerminalRestore.noteSpool(path: nil)
        spool.close()
        if replays {
            Self.replay(spool)
            spool.delete()
        }
        _ = _close(savedOutput)
        if savedError >= 0 { _ = _close(savedError) }
    }

    /// Writes every record in `spool` to standard output's or standard
    /// error's handle, by its stream, in order.
    nonisolated private static func replay(_ spool: OutputSpool) {
        let output = unsafe Int(bitPattern: GetStdHandle(STD_OUTPUT_HANDLE))
        let error = unsafe Int(bitPattern: GetStdHandle(STD_ERROR_HANDLE))
        spool.forEachRecord { stream, payload, _ in
            unsafe payload.withUnsafeBytes { bytes in
                guard var base = unsafe bytes.bindMemory(to: UInt8.self).baseAddress else { return }
                var left = bytes.count
                while left > 0 {
                    let handle = unsafe HANDLE(bitPattern: stream == .standardOutput ? output : error)
                    let written = unsafe StandardHandle.write(to: handle, base, left)
                    guard written > 0 else { return }
                    unsafe base += written
                    left -= written
                }
            }
            return true
        }
    }
}

#endif
