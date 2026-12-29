//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+ReplaceAll.swift
//
//  Replace All's edit, made from the matches' bytes: the lines with a match in
//  them are counted again, and those between are taken as they were, moved.
//
//  Created by Wade Tregaskis
//  License: MIT

extension EditorLayout {
    /// The edit that gives each of `matches`, UTF-8 offsets into the text in
    /// order and apart, way to `replacement`: the one ``replacing(_:)`` makes
    /// of the same replacements made in the lines, but from the bytes, so no
    /// line without a match is made. Two matches a long text apart made every
    /// line between them, twice, only to find each as it was.
    ///
    /// - Returns: `nil` where the lines have to be made: in a buffer's text,
    ///   whose own edits share its tree; in one with more than one kind of line
    ///   break, written with one; and where a match or `replacement` holds a
    ///   line break, so the lines are not the same lines after it.
    func edit(replacing matches: [Range<Int>], with replacement: String) -> Edit? {
        guard hasOneLineEnding, case .string = storage,
            !replacement.utf8.contains(where: { $0 == TextBytes.lineFeed || $0 == TextBytes.carriageReturn }),
            let touched = linesTouched(by: matches)
        else { return nil }
        // The first and the last line it changes: a match may be given way to
        // what it was.
        guard let first = touched.firstIndex(where: { changes($0, matches, to: replacement) }),
            let last = touched.lastIndex(where: { changes($0, matches, to: replacement) })
        else { return unchangedEdit() }
        let replaced = touched[first].line..<(touched[last].line + 1)
        let text = storage.replacing(matches, with: replacement)
        let inserted = replacement.utf8.count

        var lineStarts: [Int] = []
        var characterStarts: [Int] = []
        lineStarts.reserveCapacity(replaced.count)
        characterStarts.reserveCapacity(replaced.count)
        // How far the lines so far have moved the next.
        var (bytes, characters) = (0, 0)
        var next = replaced.lowerBound
        for touch in touched[first...last] {
            for line in next...touch.line {
                lineStarts.append(lineStart(line) + bytes)
                characterStarts.append(self.characterStarts[line] + characters)
            }
            let start = lineStart(touch.line) + bytes
            for match in matches[touch.matches] { bytes += inserted - match.count }
            let end = lines.bytes(ofLine: touch.line).upperBound + bytes
            characters += Self.characterCount(of: start..<end, in: text) - characterCount(ofLine: touch.line)
            next = touch.line + 1
        }
        // Nothing follows the replaced lines unless some were kept after them.
        let isFollowed = replaced.upperBound < lines.count
        return Edit(
            storage: text, replaced: replaced, replacement: replaced, made: nil, lineStarts: lineStarts,
            characterStarts: characterStarts, endingLength: lineEnding.utf8.count,
            end: lines.bytes(ofLine: replaced.upperBound - 1).upperBound + bytes,
            byteShift: isFollowed ? bytes : 0, characterShift: isFollowed ? characters : 0)
    }

    /// The edit that changes nothing.
    func unchangedEdit(leaving text: EditorStorage? = nil) -> Edit {
        Edit(
            storage: text ?? storage, replaced: lines.count..<lines.count, replacement: lines.count..<lines.count, made: [],
            lineStarts: [], characterStarts: [], endingLength: 0, end: 0, byteShift: 0, characterShift: 0)
    }

    /// The lines `matches` are in, in order, each with which of them it holds;
    /// or `nil` where one reaches a line's break.
    private func linesTouched(by matches: [Range<Int>]) -> [(line: Int, matches: Range<Int>)]? {
        var touched: [(line: Int, matches: Range<Int>)] = []
        // The last line found, its break left out.
        var bytes = 0..<0
        for (index, match) in matches.enumerated() {
            if let last = touched.last, match.lowerBound <= bytes.upperBound {
                touched[touched.count - 1].matches = last.matches.lowerBound..<(index + 1)
            } else {
                let line = line(containingUTF8Offset: match.lowerBound)
                bytes = lines.bytes(ofLine: line)
                touched.append((line, index..<(index + 1)))
            }
            guard match.upperBound <= bytes.upperBound else { return nil }
        }
        return touched
    }

    /// Whether the line `touched`, its matches among `matches` given way to
    /// `replacement`, is other bytes than it was.
    private func changes(
        _ touched: (line: Int, matches: Range<Int>), _ matches: [Range<Int>], to replacement: String
    ) -> Bool {
        let line = lines.bytes(ofLine: touched.line)
        var after: [UInt8] = []
        var taken = line.lowerBound
        for match in matches[touched.matches] {
            storage.appendBytes(in: taken..<match.lowerBound, to: &after)
            after += replacement.utf8
            taken = match.upperBound
        }
        storage.appendBytes(in: taken..<line.upperBound, to: &after)
        return after != storage.bytes(in: line)
    }

    /// How many characters line `line` is.
    private func characterCount(ofLine line: Int) -> Int {
        line + 1 < lines.count
            ? characterStarts[line + 1] - characterStarts[line] - 1 : Self.characterCount(of: lines.bytes(ofLine: line), in: storage)
    }

    /// How many characters the bytes `line` of `text` are, a line's without
    /// its break: a byte each where they are ASCII.
    private static func characterCount(of line: Range<Int>, in text: EditorStorage) -> Int {
        let isASCII = unsafe text.withContiguousBytes { bytes in
            let line = unsafe UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(bytes)[line])
            return unsafe TextBytes.firstNonASCII(in: line, from: 0) >= line.count
        }
        return isASCII == true ? line.count : text.characters(in: line).count
    }
}
