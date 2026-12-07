//  🖥️ TUI — A Terminal UI framework for Swift
//  Terminal+Writing.swift
//
//  The writes beneath every frame: all of a buffer, through a signal or a full
//  non-blocking descriptor, and a frame whose end marker must not be lost.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#elseif canImport(WASILibc)
    import WASILibc
#endif

// MARK: - Writing

extension Terminal {
    /// Writes all `count` bytes at `base` to `STDOUT_FILENO`, in as few syscalls
    /// as possible.
    ///
    /// Retries the unwritten tail on a partial write **and on `EINTR`** — a
    /// signal (SIGWINCH resize, SIGCONT, SIGTSTP) interrupting the blocking
    /// `write` returns `-1`/`EINTR` without having transferred the rest of the
    /// frame. The previous `if result <= 0 { break }` treated that the same as a
    /// hard error and abandoned the remainder, so a signal landing mid-flush
    /// dropped the frame tail (a corrupted/truncated frame) or left the terminal
    /// half-restored mid-teardown. `errno` is read immediately after the failed
    /// `write`, before any other call, since it is thread-local and transient.
    ///
    /// **And on `EAGAIN`, once there is room.** The terminal's file description
    /// is shared with the shell and whatever ran before, and a program that
    /// set it non-blocking and crashed (a Node CLI is the known case) leaves it
    /// so. TUI never sets it (a dispatch read source does not either,
    /// checked on macOS 15), but on such a descriptor a frame larger than the
    /// pty's buffer used to stop at the first `EAGAIN`: torn, and, for a frame
    /// that holds the display (``writeFrame(_:omitting:holdsDisplay:through:waitingForRoom:)``),
    /// with its end marker's retry failing the same way, so the terminal went
    /// on holding until the next multi-row frame. Now it waits for room as a
    /// blocking write would, for as long as one would.
    ///
    /// - Parameters:
    ///   - write: `write(2)` on standard output, unless a test hands in
    ///     another that fails on cue.
    ///   - waitForRoom: Waits until the descriptor can take more, after an
    ///     `EAGAIN`: ``waitForRoom(on:until:)`` on standard output, unless a
    ///     test hands in another. `false` gives up on the rest.
    /// - Returns: Whether every byte was written: `false` when a hard error,
    ///   or a write that took nothing, gave up on the rest.
    @discardableResult
    nonisolated static func writeAll(
        _ base: UnsafePointer<UInt8>, _ count: Int,
        through write: (UnsafePointer<UInt8>, Int) -> Int = unsafe writeToStandardOutput,
        waitingForRoom waitForRoom: () -> Bool = { Terminal.waitForRoom() }
    ) -> Bool {
        var written = 0
        while written < count {
            let result = unsafe write(base + written, count - written)
            if result < 0 {
                let error = errno
                if error == EINTR { continue }  // interrupted by a signal — retry the rest
                // A non-blocking descriptor that is full — wait, then retry the rest.
                if error == EAGAIN || error == EWOULDBLOCK, waitForRoom() { continue }
                return false                     // real write error — give up on the remainder
            }
            if result == 0 { return false }      // wrote nothing — avoid an infinite spin
            written += result
        }
        return true
    }

    /// `write(2)` to standard output: what ``writeAll(_:_:through:waitingForRoom:)``
    /// writes through unless a test hands it another.
    nonisolated static func writeToStandardOutput(_ base: UnsafePointer<UInt8>, _ count: Int) -> Int {
        #if os(Windows)
            unsafe StandardHandle.write(base, count)
        #else
            unsafe Foundation.write(STDOUT_FILENO, base, count)
        #endif
    }

    /// Waits until `descriptor` can take more bytes, or `deadline` passes:
    /// what a blocking `write` does inside the kernel, for a descriptor left
    /// non-blocking (see ``writeAll(_:_:through:waitingForRoom:)``).
    ///
    /// An `EINTR` resumes the wait against the same deadline, as
    /// ``waitForInput(on:until:)``'s does, for its reasons.
    ///
    /// - Parameters:
    ///   - descriptor: Standard output, unless a test drives a pipe.
    ///   - deadline: When to give up; `nil`, the frame writer's, waits as long
    ///     as a blocking write would.
    /// - Returns: `true` once the descriptor reports room; `false` on the
    ///   deadline, on any error that is not `EINTR`, or when the descriptor
    ///   reports a hang-up or an error instead of room.
    nonisolated static func waitForRoom(on descriptor: Int32 = STDOUT_FILENO, until deadline: Date? = nil) -> Bool {
        #if os(Windows)
            // A console's handle blocks until it has taken a write, so it is
            // never full; nothing on Windows makes it non-blocking.
            return false
        #else
        while true {
            var timeout: Int32 = -1
            if let deadline {
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else { return false }
                timeout = Int32(remaining * 1000)
            }
            var target = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            let ready = unsafe poll(&target, 1, timeout)
            if ready > 0 { return target.revents & Int16(POLLOUT) != 0 }
            // `errno` is thread-local and transient, so it is read here, before
            // anything else can overwrite it.
            guard ready < 0, errno == EINTR else { return false }
        }
        #endif
    }

    /// Writes a finished frame: all of it, or the parts either side of an
    /// `omitted` begin marker that it turned out not to need.
    ///
    /// A frame that holds the display carries its end marker as its last
    /// bytes, so a write that gives up partway would leave the terminal
    /// holding: Ghostty for a second, other hosts unmeasured. So then the end
    /// marker is tried again on its own. Only a hard error gives up now — a
    /// full non-blocking descriptor is waited on (``writeAll(_:_:through:waitingForRoom:)``)
    /// — and one will likely fail again, which costs nothing; a terminal
    /// still reading is let go at once.
    ///
    /// - Parameters:
    ///   - frame: The frame's bytes.
    ///   - omitted: An unused begin marker's bytes, or `nil`.
    ///   - holdsDisplay: Whether the frame began a synchronized update it
    ///     kept.
    ///   - write: `write(2)` on standard output, unless a test hands in
    ///     another.
    ///   - waitForRoom: How a full non-blocking descriptor is waited on:
    ///     ``waitForRoom(on:until:)`` on standard output, unless a test hands
    ///     in another.
    static func writeFrame(
        _ frame: UnsafeBufferPointer<UInt8>, omitting omitted: Range<Int>?, holdsDisplay: Bool,
        through write: (UnsafePointer<UInt8>, Int) -> Int = unsafe writeToStandardOutput,
        waitingForRoom waitForRoom: () -> Bool = { Terminal.waitForRoom() }
    ) {
        guard let base = frame.baseAddress else { return }
        let complete =
            if let omitted {
                unsafe writeAll(base, omitted.lowerBound, through: write, waitingForRoom: waitForRoom)
                    && writeAll(
                        base + omitted.upperBound, frame.count - omitted.upperBound,
                        through: write, waitingForRoom: waitForRoom)
            } else {
                unsafe writeAll(base, frame.count, through: write, waitingForRoom: waitForRoom)
            }
        guard !complete, holdsDisplay else { return }
        Self.synchronizedUpdateEndBytes.withUnsafeBufferPointer { end in
            guard let endBase = end.baseAddress else { return }
            unsafe writeAll(endBase, end.count, through: write, waitingForRoom: waitForRoom)
        }
    }

    /// ``synchronizedUpdateEnd``'s bytes, for the write that retries it.
    private static let synchronizedUpdateEndBytes = Array(synchronizedUpdateEnd.utf8)
}
