//  🖥️ TUI — A Terminal UI framework for Swift
//  TextRunAttributionWalkTests.swift
//
//  Putting the runs back on a text's lines keeps its place in a run by index.
//  It used to count characters from the run's start, for every character of
//  every line. That walk is kept here, for its answers.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Text runs: the walk by index")
struct TextRunAttributionWalkTests {
    /// Runs of words and blanks, wide glyphs, clusters of several scalars and letters that repeat.
    private static func randomRuns(using random: inout ScanRandom) -> [String] {
        let pieces = ["a", "b", "ab ", " ", "  ", "\u{65E5}", "e\u{301}", "\u{1F468}\u{200D}\u{1F469}", "word ", "a\n", "x"]
        return (0..<Int.random(in: 1...5, using: &random)).map { _ in
            (0..<Int.random(in: 0...7, using: &random)).map { _ in pieces.randomElement(using: &random) ?? "" }.joined()
        }
    }

    /// Lines such as a wrap makes of `source`: pieces of it in order, with blanks dropped at the breaks, some cut at
    /// the head, middle or tail, some padded.
    private static func randomLines(of source: String, using random: inout ScanRandom) -> [String] {
        var lines: [String] = []
        var rest = Substring(source)
        while !rest.isEmpty {
            let taken = rest.prefix(Int.random(in: 1...9, using: &random))
            rest = rest.dropFirst(taken.count)
            if Bool.random(using: &random) { rest = rest.drop(while: \.isWhitespace) }
            let line = String(taken)
            switch Int.random(in: 0..<8, using: &random) {
            case 0: lines.append(String(line.prefix(2)) + "…")
            case 1: lines.append("…" + String(line.suffix(2)))
            case 2: lines.append(String(line.prefix(1)) + "…" + String(source.suffix(3)))
            case 3: lines.append("  " + line + " ")
            case 4: lines.append(String(line.dropFirst(2)))
            default: lines.append(line)
            }
        }
        return lines
    }

    @Test("It gives each character the run that counting from the run's start gave it")
    func agreesWithCounting() {
        var random = ScanRandom(seed: 20_261_223)
        var linesOfSeveralRuns = 0
        for round in 0..<3_000 {
            let runs = Self.randomRuns(using: &random)
            let lines = Self.randomLines(of: runs.joined(), using: &random)
            var counted = (run: 0, offset: 0)
            var cursor = TextRunAttribution.Cursor()
            for line in lines {
                let expected = CountingWalk.fragments(of: line, runTexts: runs, cursor: &counted)
                let found = TextRunAttribution.walkedFragments(of: line, runTexts: runs, cursor: &cursor)
                #expect(
                    found.map(\.text) == expected.map(\.text) && found.map(\.run) == expected.map(\.run),
                    "round \(round): \(line.debugDescription) of \(runs) in \(lines)")
                #expect(cursor.run == counted.run, "round \(round)")
                if found.count > 1 { linesOfSeveralRuns += 1 }
            }
        }
        #expect(linesOfSeveralRuns > 1_000, "only \(linesOfSeveralRuns) lines held several runs")
    }
}

/// The walk as it was, its place in a run a count of characters.
private enum CountingWalk {
    static func fragments(
        of line: String, runTexts: [String], cursor: inout (run: Int, offset: Int)
    ) -> [(text: String, run: Int)] {
        var result: [(text: String, run: Int)] = []
        var current = ""
        var currentRun = min(cursor.run, max(0, runTexts.count - 1))

        func flush() {
            if !current.isEmpty {
                result.append((current, currentRun))
                current = ""
            }
        }

        for position in line.indices {
            let character = line[position]
            while cursor.run < runTexts.count {
                let text = runTexts[cursor.run]
                let index = text.index(text.startIndex, offsetBy: cursor.offset)
                if index == text.endIndex {
                    cursor.run += 1
                    cursor.offset = 0
                    continue
                }
                if text[index] == character { break }
                guard text[index].isWhitespace else { break }
                cursor.offset += 1
            }
            guard cursor.run < runTexts.count else {
                current.append(character)
                continue
            }
            let text = runTexts[cursor.run]
            let index = text.index(text.startIndex, offsetBy: cursor.offset)
            if index < text.endIndex, text[index] == character {
                if cursor.run != currentRun {
                    flush()
                    currentRun = cursor.run
                }
                current.append(character)
                cursor.offset += 1
                if cursor.offset == text.count {
                    cursor.run += 1
                    cursor.offset = 0
                }
            } else if character == "…" {
                if let kept = Self.start(ofKept: line[position...].dropFirst(), in: runTexts, from: cursor) {
                    cursor = kept
                    if current.isEmpty, result.isEmpty { currentRun = kept.run }
                }
                current.append(character)
            } else if !character.isWhitespace,
                let resynced = Self.scanAhead(for: character, in: runTexts, from: cursor)
            {
                cursor = resynced
                if cursor.run != currentRun {
                    flush()
                    currentRun = cursor.run
                }
                current.append(character)
                cursor.offset += 1
                if cursor.offset == runTexts[cursor.run].count {
                    cursor.run += 1
                    cursor.offset = 0
                }
            } else {
                current.append(character)
            }
        }
        flush()
        return result
    }

    fileprivate static func start(
        ofKept tail: Substring, in runTexts: [String], from cursor: (run: Int, offset: Int)
    ) -> (run: Int, offset: Int)? {
        var run = runTexts.count - 1
        var index = runTexts[run].endIndex
        var hasMatched = false
        for character in tail.reversed() where !character.isWhitespace {
            repeat {
                while index == runTexts[run].startIndex {
                    guard run > cursor.run else { return nil }
                    run -= 1
                    index = runTexts[run].endIndex
                }
                index = runTexts[run].index(before: index)
            } while runTexts[run][index].isWhitespace
            guard runTexts[run][index] == character else { return nil }
            hasMatched = true
        }
        guard hasMatched else { return nil }
        let offset = runTexts[run].distance(from: runTexts[run].startIndex, to: index)
        return run > cursor.run || offset >= cursor.offset ? (run, offset) : nil
    }

    fileprivate static func scanAhead(
        for character: Character, in runTexts: [String],
        from cursor: (run: Int, offset: Int)
    ) -> (run: Int, offset: Int)? {
        var run = cursor.run
        var offset = cursor.offset
        while run < runTexts.count {
            let text = runTexts[run]
            var index = text.index(text.startIndex, offsetBy: offset)
            while index < text.endIndex {
                if text[index] == character { return (run, offset) }
                offset += 1
                index = text.index(after: index)
            }
            run += 1
            offset = 0
        }
        return nil
    }
}
