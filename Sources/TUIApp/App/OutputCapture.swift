//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputCapture.swift
//
//  What the app writes to standard output and standard error while TUI draws on
//  the terminal: caught in pipes, kept in a file, and written out once the
//  terminal is the shell's again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

// wasip1 has no pipes to point descriptors at, and no `dup2`: a wasm program's
// output is its host's to show, and TUI captures nothing there. Windows has its
// own half: OutputCapture+Windows.swift.
#if !canImport(WASILibc) && !os(Windows)

/// Catches what the app writes to standard output and standard error while TUI
/// draws on the terminal — a `print` in an action, a library's log — which
/// would otherwise land in the middle of the frame and stay there until the
/// next full redraw.
///
/// While it captures, descriptors 1 and 2 are the write ends of two pipes, and
/// TUI draws through a descriptor of its own (``terminalDescriptor``), a
/// duplicate of standard output made before it was redirected. A thread drains
/// both pipes into one file (``OutputSpool``), a record per read tagged with
/// its stream, in the order the reads came back, so memory stays flat however
/// much is printed. Once the terminal is handed back for good, ``finish()``
/// puts the descriptors back and writes everything captured to them,
/// interleaved as it was received — standard output's records to standard
/// output, standard error's to standard error — and deletes the file.
///
/// A hand-off of the terminal (a suspend, another program run in it) puts the
/// descriptors back for its duration (``suspend()``) and captures again after
/// (``resume()``). An app's own `exit()` ends the capture as the quit does,
/// from the `atexit` handler once the terminal is restored
/// (``endAtExit(_:waking:drained:)``). A crash can't replay: it puts the
/// descriptors back and says where the file is (`FatalSignalTerminalRestore`).
///
/// Standard error is captured only where it is a terminal: one redirected to a
/// file can't reach the screen, and goes on getting what is written to it as
/// it is written.
@MainActor
final class OutputCapture {
    /// The descriptor TUI draws on: standard output's terminal, duplicated
    /// before standard output was redirected.
    let terminalDescriptor: Int32

    /// Standard error as it was before it was redirected, or `-1` where it is
    /// not captured.
    private let savedError: Int32

    /// The file the pipes are drained into.
    nonisolated let spool: OutputSpool

    /// The write ends of the pipes, kept so ``resume()`` can point descriptors
    /// 1 and 2 at them again: standard error's `-1` where it is not captured.
    private let outputWrite: Int32
    private let errorWrite: Int32

    /// Wakes the drain to read what is left and end.
    private let wakeWrite: Int32

    /// Signalled when the drain has ended.
    private let drained = DispatchSemaphore(value: 0)

    /// Whether descriptors 1 and 2 are the pipes now.
    private(set) var isCapturing = false

    /// Whether ``finish()`` has run.
    private var finished = false

    /// Starts capturing, or returns `nil` where a descriptor or a pipe could
    /// not be made, leaving everything as it was.
    ///
    /// - Parameters:
    ///   - spoolPath: Where the file is made, once there is something to keep.
    ///   - capturesError: Whether standard error is captured too: by default,
    ///     where it is a terminal.
    ///   - observer: Called with each record as it is kept, on the drain's
    ///     thread.
    static func start(
        spoolPath: String = OutputSpool.newPath(),
        capturesError: Bool = StandardError.lock.withLock { isatty($0.descriptor) == 1 },
        observer: (@Sendable (CapturedStream, Data) -> Void)? = nil
    ) -> OutputCapture? {
        // Every C stream flushed, so what was written goes where it was meant
        // before the descriptors move. `nil` rather than `stdout` and
        // `stderr`: glibc declares those mutable globals, which Swift 6 won't
        // name.
        _ = fflush(nil)
        guard let terminal = Self.duplicate(1) else { return nil }
        var output: [Int32] = [-1, -1]
        var error: [Int32] = [-1, -1]
        var wake: [Int32] = [-1, -1]
        var savedError: Int32 = -1
        var made: [Int32] = [terminal]
        func giveUp() -> OutputCapture? {
            for descriptor in made { close(descriptor) }
            return nil
        }
        guard unsafe pipe(&output) == 0 else { return giveUp() }
        made += output
        if capturesError {
            // Standard error's own, which 2 isn't while a picture is drawn.
            guard let saved = StandardError.lock.withLock({ Self.duplicate($0.descriptor) }) else { return giveUp() }
            savedError = saved
            made.append(saved)
            guard unsafe pipe(&error) == 0 else { return giveUp() }
            made += error
        }
        guard unsafe pipe(&wake) == 0 else { return giveUp() }
        made += wake
        // Nothing TUI starts inherits these; a child inherits descriptors 1
        // and 2, which are the pipes' write ends while capturing.
        for descriptor in made { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        let spool = OutputSpool(
            path: spoolPath, observer: observer,
            created: { FatalSignalTerminalRestore.noteSpool(path: $0) })
        let capture = OutputCapture(
            terminal: terminal, savedError: savedError, spool: spool, outputWrite: output[1],
            errorWrite: error[1], wakeWrite: wake[1])
        let drain = Drain(output: output[0], error: error[0], wake: wake[0], spool: spool)
        let done = capture.drained
        let thread = Thread {
            drain.run()
            done.signal()
        }
        thread.name = "TUI output capture"
        thread.start()
        FatalSignalTerminalRestore.noteCapture(terminal: terminal, error: savedError)
        let wakeWrite = wake[1]
        let ownError = savedError
        FatalSignalTerminalRestore.noteExitEnding {
            Self.endAtExit(spool, waking: wakeWrite, drained: done, error: ownError)
        }
        capture.resume()
        return capture
    }

    private init(
        terminal: Int32, savedError: Int32, spool: OutputSpool, outputWrite: Int32, errorWrite: Int32,
        wakeWrite: Int32
    ) {
        terminalDescriptor = terminal
        self.savedError = savedError
        self.spool = spool
        self.outputWrite = outputWrite
        self.errorWrite = errorWrite
        self.wakeWrite = wakeWrite
    }

    /// A duplicate of `descriptor` above the standard three, or `nil`.
    private static func duplicate(_ descriptor: Int32) -> Int32? {
        let copy = fcntl(descriptor, F_DUPFD, 3)
        return copy >= 0 ? copy : nil
    }

    /// Points descriptors 1 and 2 back at what they were: for a hand-off of the
    /// terminal, until ``resume()``. What the app buffered goes into the pipes
    /// first. Does nothing where they are not the pipes.
    func suspend() {
        guard isCapturing else { return }
        _ = fflush(nil)
        // Under standard error's lock: Darwin's `dup2` is not atomic for
        // another thread's write to the descriptor (`StandardError`).
        StandardError.lock.withLock { redirect in
            _ = dup2(terminalDescriptor, 1)
            if savedError >= 0 { _ = dup2(savedError, redirect.descriptor) }
        }
        isCapturing = false
    }

    /// Points descriptors 1 and 2 at the pipes again, after ``suspend()``, or
    /// first. Standard output line-buffered: the C library buffers a pipe in
    /// blocks, which would hold a `print` back until a block filled. Does
    /// nothing while capturing or once finished.
    func resume() {
        guard !isCapturing, !finished else { return }
        _ = fflush(nil)
        StandardError.lock.withLock { redirect in
            _ = dup2(outputWrite, 1)
            if errorWrite >= 0 { _ = dup2(errorWrite, redirect.descriptor) }
        }
        Self.lineBufferStandardOutput()
        isCapturing = true
    }

    /// Stops capturing for good: puts descriptors 1 and 2 back, waits for the
    /// drain to keep what is still in the pipes, writes everything kept to
    /// them in the order it was received, and deletes the file. Called once
    /// the terminal is the shell's again, so what is written lands under the
    /// shell's prompt, not on the frame.
    ///
    /// - Parameter replays: Whether to write what was kept: `false` keeps the
    ///   file, for a test to read.
    func finish(replays: Bool = true) {
        guard !finished else { return }
        FatalSignalTerminalRestore.noteExitEnding(nil)
        suspend()
        finished = true
        var byte: UInt8 = 0
        _ = unsafe write(wakeWrite, &byte, 1)
        // The drain reads what is left without waiting, so this is short; a
        // second is for a disk that has stopped answering.
        let ended = drained.wait(timeout: .now() + 1) == .success
        FatalSignalTerminalRestore.noteCapture(terminal: -1, error: -1)
        FatalSignalTerminalRestore.noteSpool(path: nil)
        if ended {
            for descriptor in [outputWrite, errorWrite, wakeWrite] where descriptor >= 0 { close(descriptor) }
        }
        spool.close()
        if replays {
            Self.replay(spool, output: 1, error: Self.replayDescriptor(forError: savedError))
            spool.delete()
        }
        close(terminalDescriptor)
        if savedError >= 0 { close(savedError) }
    }

    /// Where standard error's records are replayed to: the duplicate of
    /// standard error's own descriptor made when capturing began, where there
    /// is one, and descriptor 2 where standard error was not captured (and so
    /// has no records).
    ///
    /// Not descriptor 2 itself: while a picture is drawn on another thread 2 is
    /// `/dev/null` (`StandardError.Redirect`), and a draw is not cancelled by a
    /// quit, so quitting while a picture decoded threw away everything the app
    /// had written to standard error during the run.
    nonisolated private static func replayDescriptor(forError saved: Int32) -> Int32 {
        saved >= 0 ? saved : STDERR_FILENO
    }

    /// Writes every record in `spool` to `output` or `error`, by its stream,
    /// in order: a record at a time, so memory stays flat.
    nonisolated static func replay(_ spool: OutputSpool, output: Int32, error: Int32) {
        spool.forEachRecord { stream, payload, _ in
            writeOut(payload, to: stream == .standardOutput ? output : error)
            return true
        }
    }

    /// What an app's own `exit()` does with the capture, from the `atexit`
    /// handler, once the terminal is restored and descriptors 1 and 2 are put
    /// back (`FatalSignalTerminalRestore`): what ``finish(replays:)`` does,
    /// on whichever thread called `exit`. Nothing here needs the main actor,
    /// whose thread may be the one exiting, and the drain takes no lock the
    /// exiting thread could hold. A drain that has not ended within a second
    /// (a disk that has stopped answering) leaves the file, and says where.
    ///
    /// - Parameter error: The capture's duplicate of standard error's own
    ///   descriptor, or -1 (``replayDescriptor(forError:)``).
    nonisolated private static func endAtExit(
        _ spool: OutputSpool, waking wake: Int32, drained: DispatchSemaphore, error: Int32
    ) {
        var byte: UInt8 = 0
        _ = unsafe Foundation.write(wake, &byte, 1)
        guard drained.wait(timeout: .now() + 1) == .success else {
            if spool.exists {
                writeOut(Data(FatalSignalTerminalRestore.spoolNoticeText(path: spool.path).utf8), to: STDOUT_FILENO)
            }
            return
        }
        spool.close()
        replay(spool, output: STDOUT_FILENO, error: replayDescriptor(forError: error))
        spool.delete()
    }

    /// Writes all of `bytes` to `descriptor`.
    nonisolated private static func writeOut(_ bytes: Data, to descriptor: Int32) {
        unsafe bytes.withUnsafeBytes { buffer in
            guard let base = unsafe buffer.bindMemory(to: UInt8.self).baseAddress else { return }
            unsafe Terminal.writeAll(base, buffer.count, through: { unsafe Foundation.write(descriptor, $0, $1) })
        }
    }
}

/// What the drain's thread runs: reads both pipes as they fill, keeping each
/// read as a record, until woken to finish, then reads what is left without
/// waiting, and ends.
private struct Drain: Sendable {
    let output: Int32
    let error: Int32
    let wake: Int32
    let spool: OutputSpool

    func run() {
        var buffer = [UInt8](repeating: 0, count: OutputSpool.maximumPayload)
        defer {
            for descriptor in [output, error, wake] where descriptor >= 0 { close(descriptor) }
        }
        var sources: [(descriptor: Int32, stream: CapturedStream)] = [(output, .standardOutput)]
        if error >= 0 { sources.append((error, .standardError)) }
        var open = sources.map { _ in true }
        while true {
            var targets = sources.enumerated().map { index, source in
                pollfd(fd: open[index] ? source.descriptor : -1, events: Int16(POLLIN), revents: 0)
            }
            targets.append(pollfd(fd: wake, events: Int16(POLLIN), revents: 0))
            let ready = unsafe poll(&targets, nfds_t(targets.count), -1)
            if ready < 0 {
                if errno == EINTR { continue }
                return
            }
            for index in sources.indices where open[index] && targets[index].revents != 0 {
                open[index] = readOnce(sources[index], into: &buffer)
            }
            if targets[sources.count].revents != 0 {
                drainWhatIsLeft(sources, open: open, into: &buffer)
                return
            }
            if !open.contains(true) { return }
        }
    }

    /// Reads `source` once, keeping what it read. Returns whether it is still
    /// open: `false` at its end or on an error.
    private func readOnce(
        _ source: (descriptor: Int32, stream: CapturedStream), into buffer: inout [UInt8]
    ) -> Bool {
        while true {
            let count = buffer.withUnsafeMutableBytes { unsafe read(source.descriptor, $0.baseAddress, $0.count) }
            if count > 0 {
                spool.append(source.stream, buffer[0..<count])
                return true
            }
            if count < 0, errno == EINTR { continue }
            return false
        }
    }

    /// Reads whatever the pipes hold now, without waiting for more: what was
    /// written before standard output and standard error were put back.
    private func drainWhatIsLeft(
        _ sources: [(descriptor: Int32, stream: CapturedStream)], open: [Bool],
        into buffer: inout [UInt8]
    ) {
        var open = open
        while open.contains(true) {
            var targets = sources.enumerated().map { index, source in
                pollfd(fd: open[index] ? source.descriptor : -1, events: Int16(POLLIN), revents: 0)
            }
            let ready = unsafe poll(&targets, nfds_t(targets.count), 0)
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { return }
            for index in sources.indices where open[index] && targets[index].revents != 0 {
                open[index] = readOnce(sources[index], into: &buffer)
            }
        }
    }
}

#endif
