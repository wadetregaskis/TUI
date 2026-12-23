//  🖥️ TUI — A Terminal UI framework for Swift
//  TextChunk.swift
//
//  A leaf of a `TextBuffer`'s tree: a native `String` of 1 to 4 KB of UTF-8,
//  cut between scalars and never between a CR and its LF, so every line
//  break lies whole in one chunk (B-CHUNK-4), with its counts beside it.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A piece of a ``TextBuffer``'s text, and its counts.
struct TextChunk: SummedTreeLeaf {
    /// Shorter than this, a chunk is merged with a neighbour: 1 KB.
    static let minimumLength = 1_024
    /// Longer than this, a chunk is split: 4 KB.
    static let maximumLength = 4_096
    /// How full a chunk is made when a text is cut into chunks: about 3 KB,
    /// so that typing into one splits it only after a kilobyte. Less 41
    /// bytes, so that the string's storage (its header, its terminating NUL
    /// and the text) takes 3 KB exactly: on macOS 15, 3,031 bytes of text
    /// took 3,072 and 3,032 took 3,584, so a chunk of 3,072 wasted 14%.
    static let filledLength = 3_072 - 41

    /// The text: always native UTF-8, so its `utf8` offsets are `O(1)`.
    private(set) var string: String
    /// The counts of ``string``.
    private(set) var summary: TextSummary

    init() {
        string = ""
        summary = .zero
    }

    /// A chunk of `string`, which must be native UTF-8.
    init(_ string: String) {
        var string = string
        self.summary = string.withUTF8 { unsafe TextBytes.summary(of: UnsafeRawBufferPointer($0)) }
        self.string = string
    }

    var isWellFilled: Bool { summary.bytes >= Self.minimumLength }

    var isOverfull: Bool { summary.bytes > Self.maximumLength }

    /// The index of the byte at `offset`.
    func index(atOffset offset: Int) -> String.Index {
        string.utf8.index(string.utf8.startIndex, offsetBy: offset)
    }

    /// The byte at `offset`.
    func byte(at offset: Int) -> UInt8 {
        string.utf8[index(atOffset: offset)]
    }

    /// The text from `range`'s bytes, which lie between scalars: no copy.
    func substring(_ range: Range<Int>) -> Substring {
        Substring(string.unicodeScalars[index(atOffset: range.lowerBound)..<index(atOffset: range.upperBound)])
    }

    func slice(_ range: Range<Int>) -> Self {
        guard range != 0..<summary.bytes else { return self }
        return Self(String(substring(range)))
    }

    /// Calls `body` with the chunk's bytes.
    func withBytes<R>(_ body: (UnsafeRawBufferPointer) -> R) -> R {
        var string = string
        return string.withUTF8 { unsafe body(UnsafeRawBufferPointer($0)) }
    }

    mutating func absorb(_ next: Self) -> Self? {
        string.append(next.string)
        guard summary.bytes + next.summary.bytes > Self.maximumLength else {
            // The counts add up: no CR and LF meet here, as none lie either
            // side of an edit's edges (`TextBuffer.replace(_:with:)`).
            summary += next.summary
            return nil
        }
        let pieces = Self.pieces(of: string[...], size: (summary.bytes + next.summary.bytes + 1) / 2)
        self = pieces[0]
        return pieces[1]
    }

    mutating func splitOverfull() -> [Self] {
        let total = summary.bytes
        // As few pieces as hold it, each as long as the others, a little
        // under the maximum so a cut moved back to a scalar still fits.
        let count = (total + Self.maximumLength - 9) / (Self.maximumLength - 8)
        var pieces = Self.pieces(of: string[...], size: (total + count - 1) / count)
        self = pieces.removeFirst()
        return pieces
    }

    // MARK: - Editing in place

    /// Replaces the bytes in `range` with `text`, keeping the counts by what
    /// went and what came: no rescan of the chunk. The bytes either side of
    /// the chunk must not pair a CR with an LF across its edges; the
    /// buffer's edit sees to that.
    mutating func replace(_ range: Range<Int>, with text: Substring) {
        let removed = unsafe withBytes { bytes in
            unsafe Self.contribution(of: range, in: bytes)
        }
        let before = range.lowerBound > 0 ? byte(at: range.lowerBound - 1) : nil
        let after = range.upperBound < summary.bytes ? byte(at: range.upperBound) : nil
        var text = text
        let added = text.withUTF8 { inserted in
            unsafe Self.contribution(of: UnsafeRawBufferPointer(inserted), between: before, and: after)
        }
        let bounds = index(atOffset: range.lowerBound)..<index(atOffset: range.upperBound)
        string.replaceSubrange(bounds, with: text)
        summary = summary - removed + added
    }

    /// What the bytes in `range` of `bytes` add to the counts of the whole:
    /// their own, less a break each edge joins with its neighbour.
    private static func contribution(of range: Range<Int>, in bytes: UnsafeRawBufferPointer) -> TextSummary {
        let before = range.lowerBound > 0 ? unsafe bytes[range.lowerBound - 1] : nil
        let after = range.upperBound < bytes.count ? unsafe bytes[range.upperBound] : nil
        let inner = unsafe UnsafeRawBufferPointer(rebasing: bytes[range])
        return unsafe contribution(of: inner, between: before, and: after)
    }

    /// What `bytes` add to the counts of a text where `before` comes just
    /// before them and `after` just after: where they are empty, the break a
    /// CR before and an LF after would no longer make apart.
    private static func contribution(of bytes: UnsafeRawBufferPointer, between before: UInt8?, and after: UInt8?) -> TextSummary {
        let cr = TextBytes.carriageReturn
        let lf = TextBytes.lineFeed
        guard unsafe !bytes.isEmpty else {
            return TextSummary(lineBreaks: before == cr && after == lf ? -1 : 0)
        }
        var summary = unsafe TextBytes.summary(of: bytes)
        if before == cr, unsafe bytes[0] == lf { summary.lineBreaks -= 1 }
        if unsafe bytes[bytes.count - 1] == cr, after == lf { summary.lineBreaks -= 1 }
        return summary
    }

    // MARK: - Cutting a text into chunks

    /// `text`, native UTF-8, cut into chunks `size` bytes long (less a few
    /// to end each between scalars), the last up to `maximumLength`: one
    /// chunk where it is no longer.
    static func pieces(of text: Substring, size: Int = filledLength) -> [Self] {
        var text = text
        let total = text.utf8.count
        guard total > maximumLength else { return total == 0 ? [] : [Self(String(text))] }
        let cuts = text.withUTF8 { bytes in
            var cuts: [Int] = []
            var start = 0
            while total - start > maximumLength {
                // Placed from the text's start, so the bytes a cut moves back
                // are the next chunk's: placed from the cut before, they
                // added up, and could leave a last chunk of a few bytes.
                let place = size * (cuts.count + 1)
                let cut = unsafe TextBytes.cut(atOrBefore: place, in: UnsafeRawBufferPointer(bytes))
                cuts.append(cut)
                start = cut
            }
            return cuts
        }
        var pieces: [Self] = []
        pieces.reserveCapacity(cuts.count + 1)
        var start = text.utf8.startIndex
        for cut in cuts + [total] {
            let end = text.utf8.index(text.utf8.startIndex, offsetBy: cut)
            pieces.append(Self(String(Substring(text.unicodeScalars[start..<end]))))
            start = end
        }
        return pieces
    }
}
