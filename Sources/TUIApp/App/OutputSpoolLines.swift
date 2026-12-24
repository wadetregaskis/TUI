//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputSpoolLines.swift
//
//  The spool's records as lines, for the Message Log sheet: found by a sparse index
//  and read a window at a time, so the sheet never holds the file.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if !canImport(WASILibc)

/// One line of captured output, and the stream it came from.
struct CapturedLine: Equatable, Sendable {
    let stream: CapturedStream
    let text: String
}

/// The captured output's lines, read from the spool a window at a time.
///
/// A line ends at a line feed, or where the next record is the other stream's:
/// output from both on one line is shown as two, each marked with its own.
///
/// Memory stays small however long the spool grows: an index of one place in
/// the file every ``stride`` lines, built as the file grows (``refresh()``
/// reads only what is new), and the lines of the window last read. Reading
/// line `n` seeks to the place before it and reads at most ``stride`` lines.
@MainActor
final class OutputSpoolLines {
    /// How many lines apart the index's places are.
    static let stride = 256

    /// The most bytes of one line kept for showing: a longer line is cut.
    static let longestLine = 4096

    let spool: OutputSpool

    /// Where every ``stride``th line starts: the record's offset in the file,
    /// and how far into its payload.
    private var places: [(record: Int, within: Int)] = []

    /// How many whole lines there are, and whether a line is under way at the
    /// end of what has been read: it counts as a line too.
    private(set) var count = 0

    /// Where the scan has got to: the record after the last one scanned, and
    /// the stream of a line still open there.
    private var scannedTo = 0
    private var openLine: CapturedStream?

    /// The lines last read, and the index of the first of them.
    private var window: [CapturedLine] = []
    private var windowStart = 0

    /// How many records have been read from the file, in all: for a test that
    /// the sheet reads a window and not the file.
    private(set) var recordsRead = 0

    init(spool: OutputSpool) {
        self.spool = spool
    }

    /// Reads what the spool has gained since the last call, adding to the
    /// index. Returns whether anything was: more lines, or more of the last
    /// one, which forgets the window read, as it may hold that line.
    @discardableResult
    func refresh() -> Bool {
        let before = scannedTo
        scannedTo = spool.forEachRecord(from: scannedTo) { stream, payload, offset in
            recordsRead += 1
            if let open = openLine, open != stream {
                count += 1
                openLine = nil
            }
            var index = payload.startIndex
            while index < payload.endIndex {
                if openLine == nil {
                    if count.isMultiple(of: Self.stride), places.count == count / Self.stride {
                        places.append((offset, index - payload.startIndex))
                    }
                    openLine = stream
                }
                guard let newline = payload[index...].firstIndex(of: 0x0A) else { break }
                count += 1
                openLine = nil
                index = newline + 1
            }
            return true
        }
        guard scannedTo != before else { return false }
        window = []
        return true
    }

    /// The number of lines, the one still open at the end included.
    var lineCount: Int { count + (openLine == nil ? 0 : 1) }

    /// How many lines one read around a line asked for takes: a screenful
    /// either side, so scrolling reads the file once a window.
    static let windowSize = 128

    /// Line `index`, from the window last read, or from a window read around
    /// it; `nil` past the end.
    func line(at index: Int) -> CapturedLine? {
        guard index >= 0, index < lineCount else { return nil }
        if windowStart <= index, index < windowStart + window.count { return window[index - windowStart] }
        let start = max(0, index - Self.windowSize / 2)
        let read = lines(start..<min(lineCount, start + Self.windowSize))
        let offset = index - start
        return offset < read.count ? read[offset] : nil
    }

    /// The lines `range` covers, read from the file from the index's place
    /// before them: never more than ``stride`` lines past what is asked.
    func lines(_ range: Range<Int>) -> [CapturedLine] {
        let range = range.clamped(to: 0..<lineCount)
        guard !range.isEmpty else { return [] }
        if windowStart <= range.lowerBound, range.upperBound <= windowStart + window.count {
            return Array(window[(range.lowerBound - windowStart)..<(range.upperBound - windowStart)])
        }
        let placeIndex = min(range.lowerBound / Self.stride, places.count - 1)
        let place = places[placeIndex]
        var lineNumber = placeIndex * Self.stride
        var read: [CapturedLine] = []
        var current: [UInt8] = []
        var currentStream: CapturedStream?
        func endLine() {
            if let stream = currentStream, lineNumber >= range.lowerBound {
                // What a program prints need not be UTF-8: shown with
                // replacement characters where it is not, never dropped.
                // swiftlint:disable:next optional_data_string_conversion
                read.append(CapturedLine(stream: stream, text: String(decoding: current, as: UTF8.self)))
            }
            lineNumber += 1
            current.removeAll(keepingCapacity: true)
            currentStream = nil
        }
        var first = true
        spool.forEachRecord(from: place.record) { stream, payload, _ in
            recordsRead += 1
            var index = payload.startIndex
            if first {
                index += place.within
                first = false
            }
            if let open = currentStream, open != stream { endLine() }
            while index < payload.endIndex, lineNumber < range.upperBound {
                currentStream = stream
                let end = payload[index...].firstIndex(of: 0x0A)
                let piece = payload[index..<(end ?? payload.endIndex)]
                if current.count < Self.longestLine {
                    current += piece.prefix(Self.longestLine - current.count)
                }
                guard let end else { break }
                endLine()
                index = end + 1
            }
            return lineNumber < range.upperBound
        }
        if lineNumber < range.upperBound, currentStream != nil { endLine() }
        windowStart = range.lowerBound
        window = read
        return read
    }
}

#endif
