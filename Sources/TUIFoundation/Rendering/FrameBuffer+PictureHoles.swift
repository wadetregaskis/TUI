//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+PictureHoles.swift
//
//  A canvas's picture with its clear cells handed back to what is behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension FrameBuffer {
    // Profiled (remora's flame graph as a picture): one composite a hole read
    // and rewrote the hole's row, for each gap between two bars. And (Stress's
    // app-shapes/pixel-timeline-hover as a picture, release): one composite of
    // every hole was still 123 of a frame's 1,944 samples, reading each row to
    // split it, and a buffer a hole to lay 57.
    /// A picture's cells, `lines` of `columns` each, with those `clear` marks,
    /// row by row, made blank and handed back to what is behind: a picture's
    /// cell hides any glyph beneath it, however clear its pixels.
    ///
    /// A row of the picture's cells is written out with its holes in it. One of
    /// any other shape has them laid over it (``composite(rowOverlays:)``).
    init(picture lines: [String], punchingClear clear: [Bool], columns: Int) {
        var lines = lines
        var holes: [RowOverlay] = []
        // Every hole's claims, in the order laying each would add them.
        var claims: [OpacityRegion] = []
        for row in lines.indices {
            var runs: [Range<Int>] = []
            var column = 0
            while column < columns {
                guard clear[row * columns + column] else {
                    column += 1
                    continue
                }
                var end = column + 1
                while end < columns, clear[row * columns + end] { end += 1 }
                runs.append(column..<end)
                column = end
            }
            guard !runs.isEmpty else { continue }
            let claimed = runs.compactMap {
                OpacityRegion.claim(offsetX: $0.lowerBound, offsetY: row, width: $0.count, height: 1, inkAlpha: .max, fieldAlpha: 0)
            }
            claims += claimed
            if let line = Self.pictureRow(lines[row], punching: runs, columns: columns) {
                lines[row] = line
            } else {
                holes += zip(runs, claimed).map { run, claim in
                    RowOverlay(
                        row: row, column: run.lowerBound, line: String(repeating: " ", count: run.count), width: run.count,
                        opacityRegions: [claim.shifted(byX: -run.lowerBound, y: -row)])
                }
            }
        }
        self.init(lines: lines, width: columns, uniformWidth: true, lineWidths: Array(repeating: columns, count: lines.count))
        if !holes.isEmpty { composite(rowOverlays: holes) }
        opacityRegions = claims
    }

    /// `line` with its cells in `holes` made blank, or `nil` where it isn't what
    /// ``KittyGraphics/placeholderRows(id:columns:rows:placement:)`` writes: what
    /// states the picture, `columns` cells of it, and what ends that.
    private static func pictureRow(_ line: String, punching holes: [Range<Int>], columns: Int) -> String? {
        if holes == [0..<columns] { return String(repeating: " ", count: columns) }
        let bytes = Array(line.utf8)
        // Where each cell begins, and where the last ends.
        var starts: [Int] = []
        starts.reserveCapacity(columns + 1)
        var index = 0
        while index < bytes.count, bytes[index] < 0x80 { index += 1 }
        while index < bytes.count, bytes[index] >= 0x80 {
            // A cell is the placeholder, U+10EEEE, and the marks on it, none of
            // which begins as it does.
            if bytes[index] == 0xF4 {
                starts.append(index)
            } else if starts.isEmpty {
                return nil
            }
            index += 1
        }
        guard starts.count == columns, bytes[index...].allSatisfy({ $0 < 0x80 }) else { return nil }
        starts.append(index)

        let opening = bytes[..<starts[0]]
        let closing = bytes[index...]
        var punched: [UInt8] = []
        punched.reserveCapacity(bytes.count + holes.count * (opening.count + closing.count))
        func write(_ cells: Range<Int>) {
            guard !cells.isEmpty else { return }
            punched += opening
            punched += bytes[starts[cells.lowerBound]..<starts[cells.upperBound]]
            punched += closing
        }
        var column = 0
        for hole in holes {
            write(column..<hole.lowerBound)
            punched.append(contentsOf: repeatElement(0x20, count: hole.count))
            column = hole.upperBound
        }
        write(column..<columns)
        // swiftlint:disable:next optional_data_string_conversion - no `Data`; whole scalars of valid UTF-8
        return String(decoding: punched, as: UTF8.self)
    }
}
