//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferValueTests.swift
//
//  A `TextBuffer` is a value whose copies share their chunks: a changed
//  copy leaves the original as it was and shares all but the path to the
//  chunk it changed; equality is of bytes, and skips what two versions
//  share; and a buffer crosses to another task and back intact.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@_spi(TextBuffer) @testable import TUITextInput

@Suite("TextBuffer: a value that shares its chunks")
struct TextBufferValueTests {
    /// About `lines` lines of numbered text, some of it not ASCII.
    static func document(lines: Int) -> String {
        (0..<lines).map { "line \($0): naïve café text, with some words in it\n" }.joined()
    }

    /// The nodes of `buffer`'s tree, by identity.
    static func nodes(_ buffer: TextBuffer) -> [ObjectIdentifier] {
        var found: [ObjectIdentifier] = []
        var pending = [buffer.tree.root]
        while let node = pending.popLast() {
            found.append(ObjectIdentifier(node))
            pending += node.children.map(\.node)
        }
        return found
    }

    @Test("A changed copy leaves the original intact, sharing all but one path")
    func changedCopy() {
        let text = Self.document(lines: 20_000)
        let original = TextBuffer(text)
        #expect(original.tree.root.height >= 2, "deep enough to share whole subtrees")
        var copy = original
        let middle = copy.index(ofLine: 10_000)
        copy.insert(contentsOf: "typed", at: middle)
        copy.removeSubrange(copy.lineRange(30))
        #expect(original.string == text)
        TextBufferChecks.expectSound(original)
        #expect(copy.string == text.replacingLine(30, inserting: "typed", atLine: 10_000))
        let originalNodes = Set(Self.nodes(original))
        let copyNodes = Self.nodes(copy)
        let unshared = copyNodes.filter { !originalNodes.contains($0) }
        // Two edits, each copying at most its path: one node a level.
        #expect(unshared.count <= 2 * (original.tree.root.height + 1), "\(unshared.count) of \(copyNodes.count) nodes copied")
        #expect(original != copy)
    }

    @Test("A large paste is cut into chunks of about one length, whatever its scalars' lengths")
    func evenChunks() {
        for scalar in ["a", "é", "日", "😀"] {
            for count in [4_097, 8_176, 24_529, 100_003] {
                var buffer = TextBuffer()
                buffer.append(contentsOf: String(repeating: scalar, count: count))
                TextBufferChecks.expectSound(buffer, "\(count) of \(scalar)")
            }
        }
    }

    @Test("An unshared buffer is edited in place")
    func unsharedInPlace() {
        var buffer = TextBuffer(Self.document(lines: 5_000))
        let before = Set(Self.nodes(buffer))
        buffer.insert(contentsOf: "x", at: buffer.index(ofLine: 2_500))
        #expect(Set(Self.nodes(buffer)) == before, "no node copied")
    }

    @Test("Every held version keeps its text through later edits")
    func heldVersions() {
        var buffer = TextBuffer(Self.document(lines: 3_000))
        var versions: [(TextBuffer, String)] = []
        for step in 0..<200 {
            versions.append((buffer, buffer.string))
            let line = (step * 7_919) % buffer.lineCount
            if step.isMultiple(of: 3) {
                buffer.removeSubrange(buffer.lineRange(line))
            } else {
                buffer.insert(contentsOf: "edit \(step)\r\n", at: buffer.index(ofLine: line))
            }
        }
        for (index, (version, text)) in versions.enumerated() {
            #expect(version.string == text, "version \(index)")
        }
    }

    @Test("Equal means the same bytes, whatever the chunks")
    func equality() {
        let text = Self.document(lines: 4_000)
        let whole = TextBuffer(text)
        var built = TextBuffer()
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
            built.append(contentsOf: line)
            built.append(contentsOf: "\n")
        }
        #expect(
            TextBufferDifferentialTests.chunkEdges(whole) != TextBufferDifferentialTests.chunkEdges(built),
            "chunks cut in other places")
        #expect(whole == built, "the same bytes in other chunks")
        var changed = whole
        // The "n" of "line" at the start of line 2,000.
        let letter = changed.utf8Offset(of: changed.index(ofLine: 2_000)) + 2
        changed.replaceSubrange(changed.index(atUTF8Offset: letter)..<changed.index(atUTF8Offset: letter + 1), with: "#")
        #expect(changed != whole, "a byte apart, the same length and lines")
        #expect(changed.utf8Count == whole.utf8Count && changed.lineCount == whole.lineCount)
        #expect(TextBuffer("e\u{301}") != TextBuffer("\u{E9}"), "canonically equivalent, but other bytes")
        #expect(TextBuffer() == TextBuffer(""))
        #expect(TextBuffer("a\r\nb") != TextBuffer("a\n\rb"))
    }

    @Test("Text, description and chunks read the whole; debugDescription doesn't")
    func readingWhole() {
        let text = Self.document(lines: 1_000)
        let buffer = TextBuffer(text)
        #expect(buffer.description == text)
        #expect(buffer.chunks.joined() == text)
        #expect(buffer.chunks.allSatisfy { $0.utf8.count <= TextChunk.maximumLength })
        #expect(buffer.debugDescription == "TextBuffer: \(text.utf8.count) bytes, 1001 lines")
        #expect(TextBuffer().lineCount == 1 && TextBuffer().isEmpty && TextBuffer().string.isEmpty)
        #expect(Array(TextBuffer().chunks).isEmpty)
    }

    @Test("A buffer goes to another task and back intact")
    func acrossTasks() async {
        let buffer = TextBuffer(Self.document(lines: 2_000))
        let edited = await Task.detached {
            var copy = buffer
            copy.append(contentsOf: "from a task\n")
            return copy
        }.value
        #expect(edited.string == buffer.string + "from a task\n")
        #expect(buffer.lineCount == 2_001 && edited.lineCount == 2_002)
    }
}

extension String {
    /// The text with line `removed`'s text taken out (its break kept), after
    /// `inserted` was put at the start of line `line`.
    fileprivate func replacingLine(_ removed: Int, inserting inserted: String, atLine line: Int) -> String {
        var lines = split(separator: "\n", omittingEmptySubsequences: false).map(Self.init)
        lines[line] = inserted + lines[line]
        lines[removed] = ""
        return lines.joined(separator: "\n")
    }
}
