//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputSpool.swift
//
//  The file what an app writes to standard output and standard error is kept in
//  while TUI draws on the terminal, and replayed from when it hands it back.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore

// No capture on wasip1 (`OutputCapture`), so no spool either.
#if !canImport(WASILibc)

/// Which of the process's standard streams a captured record came from: its
/// letter in the spool's record header (``OutputSpool``).
enum CapturedStream: UInt8, Sendable {
    /// Standard output, descriptor 1: `print`.
    case standardOutput = 0x6F  // "o"
    /// Standard error, descriptor 2: a library's log, a runtime's warning.
    case standardError = 0x65  // "e"
}

/// The file captured output is kept in while an app runs (``OutputCapture``):
/// every record appended in the order it was received, whichever stream it came
/// from, so memory stays the same however much is printed, and what was written
/// survives a crash on disk.
///
/// ## The format
///
/// A run of records, each a header of ``headerLength`` bytes — the stream's
/// letter, `o` or `e`, the length of what follows in eight lowercase
/// hexadecimal digits, and a line feed — and then that many bytes, exactly as
/// they were received. ASCII headers, so the file left behind by a crash can be
/// read by eye: `o0000000c` and a line, then "hello world" and its line feed.
/// A record is at most ``maximumPayload`` bytes, what one read of the pipe
/// takes, and is written with one write, so a crash leaves at most the last
/// record cut short, which reading stops at.
///
/// The file is made with the first record, so a run that prints nothing makes
/// none, and is readable by its owner alone: what an app prints may be
/// private.
final class OutputSpool: Sendable {
    /// Where the file is, or will be once something is appended.
    let path: String

    /// The bytes of a record's header.
    static let headerLength = 10

    /// The most bytes one record holds.
    static let maximumPayload = 65_536

    /// What is appended to, and what has been: under a lock, as on Windows a
    /// thread per stream appends.
    private let state = Mutex(State())

    /// Called with each record's payload as it is appended, on the thread that
    /// appended it: what keeps the running app's count (``OutputCapture``).
    private let observer: (@Sendable (CapturedStream, Data) -> Void)?

    /// Called once, with the file's path, once the file exists: what tells the
    /// crash path where it is.
    private let created: (@Sendable (String) -> Void)?

    /// Where one-shot I/O error diagnostics are written.
    private let diagnosticDestination: String?

    private struct State: ~Copyable {
        var handle: FileHandle?
        /// Whether making the file failed, or ``close()`` was called: nothing
        /// more is appended.
        var closed = false
        /// The file's length.
        var length = 0
        /// Ensures write and read I/O failures emit at most once per spool.
        var reportedWriteError = false
        var reportedReadError = false
    }

    /// - Parameters:
    ///   - path: Where the file is made. It must not exist.
    ///   - handle: An already-open file handle to append to, or `nil` to make the file on first append.
    ///   - diagnosticDestination: Override for where one-shot I/O failure diagnostics are written.
    ///   - observer: Called with each record appended.
    ///   - created: Called once the file exists.
    init(
        path: String, handle: FileHandle? = nil,
        diagnosticDestination: String? = DiagnosticChannel.destination,
        observer: (@Sendable (CapturedStream, Data) -> Void)? = nil,
        created: (@Sendable (String) -> Void)? = nil
    ) {
        self.path = path
        self.diagnosticDestination = diagnosticDestination
        self.observer = observer
        self.created = created
        if let handle { state.withLock { $0.handle = handle } }
    }

    /// A path for a new spool in `directory`, named for this process: the
    /// temporary folder, unless a test names another.
    static func newPath(in directory: URL = FileManager.default.temporaryDirectory) -> String {
        let tag = String(UInt32.random(in: 0...UInt32.max), radix: 16)
        let name = "tui-output-\(ProcessInfo.processInfo.processIdentifier)-\(tag).log"
        return directory.appendingPathComponent(name).path
    }

    /// How long the file is: every record appended so far, headers and all.
    var length: Int { state.withLock { $0.length } }

    /// Whether the file has been made.
    var exists: Bool { state.withLock { $0.handle != nil } }

    /// Appends `bytes` from `stream` as one record, making the file first if
    /// this is the first. Bytes past ``maximumPayload`` go as further records.
    /// Nothing once the file could not be made, or after ``close()``.
    func append(_ stream: CapturedStream, _ bytes: ArraySlice<UInt8>) {
        var rest = bytes
        while !rest.isEmpty {
            let part = rest.prefix(Self.maximumPayload)
            rest = rest.dropFirst(part.count)
            appendRecord(stream, part)
        }
    }

    private func appendRecord(_ stream: CapturedStream, _ payload: ArraySlice<UInt8>) {
        var record = Data(capacity: Self.headerLength + payload.count)
        record.append(contentsOf: Self.header(stream, count: payload.count))
        record.append(contentsOf: payload)
        let (wrote, madeNow, writeError) = state.withLock { state -> (wrote: Bool, madeNow: Bool, writeError: String?) in
            guard !state.closed else { return (false, false, nil) }
            var madeNow = false
            if state.handle == nil {
                guard
                    FileManager.default.createFile(
                        atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]),
                    let handle = FileHandle(forWritingAtPath: path)
                else {
                    state.closed = true
                    return (false, false, nil)
                }
                state.handle = handle
                madeNow = true
            }
            // A failed write (a full disk) loses this record, never the app.
            do {
                try state.handle?.write(contentsOf: record)
            } catch {
                let message = state.reportedWriteError ? nil : "OutputSpool write failed for \(path): \(error)\n"
                state.reportedWriteError = true
                return (false, madeNow, message)
            }
            state.length += record.count
            return (true, madeNow, nil)
        }
        if let writeError { DiagnosticChannel.emit(writeError, to: diagnosticDestination) }
        if madeNow { created?(path) }
        if wrote { observer?(stream, record.dropFirst(Self.headerLength)) }
    }

    /// A record's header: the stream's letter, the length in eight hex digits,
    /// a line feed.
    static func header(_ stream: CapturedStream, count: Int) -> [UInt8] {
        var header = [stream.rawValue]
        let digits = Array("0123456789abcdef".utf8)
        for shift in stride(from: 28, through: 0, by: -4) {
            header.append(digits[(count >> shift) & 0xF])
        }
        header.append(0x0A)
        return header
    }

    /// Reads a header: its stream and the length of what follows, or `nil`
    /// where it is not one.
    static func parseHeader(_ bytes: some Collection<UInt8>) -> (CapturedStream, Int)? {
        guard bytes.count == headerLength, let stream = CapturedStream(rawValue: bytes[bytes.startIndex]),
            bytes[bytes.index(bytes.startIndex, offsetBy: headerLength - 1)] == 0x0A
        else { return nil }
        var count = 0
        for byte in bytes.dropFirst().prefix(8) {
            let digit: Int
            switch byte {
            case 0x30...0x39: digit = Int(byte - 0x30)
            case 0x61...0x66: digit = Int(byte - 0x61 + 10)
            default: return nil
            }
            count = count << 4 | digit
        }
        return count <= maximumPayload ? (stream, count) : nil
    }

    /// Stops appending and closes the file, which stays where it is.
    func close() {
        state.withLock { state in
            try? state.handle?.close()
            state.handle = nil
            state.closed = true
        }
    }

    /// Closes the file and deletes it.
    func delete() {
        close()
        try? FileManager.default.removeItem(atPath: path)
    }

    /// Reads the records from byte `offset` of the file on, a record at a
    /// time, handing each to `body` until it returns `false` or the file
    /// ends: never more than one record in memory. Stops at a record cut
    /// short or a header that is not one.
    ///
    /// - Returns: The offset just past the last record handed to `body`.
    @discardableResult
    func forEachRecord(
        from offset: Int = 0, _ body: (CapturedStream, Data, _ offset: Int) -> Bool
    ) -> Int {
        guard offset >= 0, let reader = FileHandle(forReadingAtPath: path) else { return offset }
        return forEachRecord(from: offset, using: reader, body)
    }

    /// Reads records from `reader` starting at `offset`, closing `reader` when done.
    @discardableResult
    func forEachRecord(
        from offset: Int = 0, using reader: FileHandle,
        _ body: (CapturedStream, Data, _ offset: Int) -> Bool
    ) -> Int {
        guard offset >= 0 else { return offset }
        defer { try? reader.close() }
        var position = offset
        do {
            try reader.seek(toOffset: UInt64(offset))
            while true {
                guard let headerBytes = try reader.read(upToCount: Self.headerLength), !headerBytes.isEmpty else {
                    // Normal EOF on a record boundary.
                    return position
                }
                guard let (stream, count) = Self.parseHeader(headerBytes) else {
                    // Truncated or corrupt header stops at the last complete record.
                    return position
                }
                let payload: Data
                if count == 0 {
                    payload = Data()
                } else {
                    guard let read = try reader.read(upToCount: count), read.count == count else {
                        // Truncated payload stops at the last complete record.
                        return position
                    }
                    payload = read
                }
                let start = position
                position += Self.headerLength + count
                guard body(stream, payload, start) else { return position }
            }
        } catch {
            let shouldReport = state.withLock { state -> Bool in
                guard !state.reportedReadError else { return false }
                state.reportedReadError = true
                return true
            }
            if shouldReport {
                DiagnosticChannel.emit("OutputSpool read failed for \(path): \(error)\n", to: diagnosticDestination)
            }
            // I/O failure stops at the last complete record delivered.
            return position
        }
    }
}

#endif
