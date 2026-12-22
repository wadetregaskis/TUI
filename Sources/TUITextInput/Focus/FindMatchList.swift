//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchList.swift
//
//  The find bar's matches, held as its text is: a `String`'s in an array, a
//  `TextBuffer`'s in a `SummedTree` (B-CHUNK-4) whose leaves are runs of
//  matches, each match placed from its run's start, so an edit changes the
//  run it is in and moves none of the matches after it.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The matches in a stretch of a text, placed from the stretch's start: a
/// leaf of the tree a ``TextBuffer``'s matches are held in
/// (``FindMatchList``). No match lies across two runs.
struct FindMatchRun: SummedTreeLeaf {
    /// What the tree adds up: the bytes of text covered, which a run is
    /// sliced by, and the matches in them.
    struct Summary: SummedTreeSummary {
        /// The bytes of text covered: the tree's base measure.
        var bytes = 0
        /// The matches in them.
        var matches = 0

        static let zero = Self()

        var length: Int { bytes }

        static func + (lhs: Self, rhs: Self) -> Self {
            Self(bytes: lhs.bytes + rhs.bytes, matches: lhs.matches + rhs.matches)
        }

        static func - (lhs: Self, rhs: Self) -> Self {
            Self(bytes: lhs.bytes - rhs.bytes, matches: lhs.matches - rhs.matches)
        }

        static func += (lhs: inout Self, rhs: Self) { lhs = lhs + rhs }
    }

    /// With fewer matches than this, a run is merged with a neighbour,
    /// however much text it covers.
    static let minimumMatches = 64
    /// With more matches than this, a run is split.
    static let maximumMatches = 256
    /// How many matches a run is made with when many are found at once.
    static let filledMatches = 192

    /// The matches, in order and apart, as UTF-8 offsets from the run's
    /// start.
    private(set) var matches: [Range<Int>]
    /// The bytes of text the run covers, and how many matches it has.
    private(set) var summary: Summary

    init() { self.init([], covering: 0) }

    /// `matches`, in `bytes` bytes of text.
    init(_ matches: [Range<Int>], covering bytes: Int) {
        self.matches = matches
        summary = Summary(bytes: bytes, matches: matches.count)
    }

    var isWellFilled: Bool { matches.count >= Self.minimumMatches }

    var isOverfull: Bool { matches.count > Self.maximumMatches }

    /// Which of the matches are in `range`, whose ends lie in no match.
    func indices(in range: Range<Int>) -> Range<Int> {
        let lower = FindMatchSet.firstIndex(in: matches, startingAtOrAfter: range.lowerBound)
        return lower..<max(lower, FindMatchSet.firstIndex(in: matches, startingAtOrAfter: range.upperBound))
    }

    /// The matches in `range`, whose ends lie in no match.
    func slice(_ range: Range<Int>) -> Self {
        Self(Self.moved(matches[indices(in: range)], by: -range.lowerBound), covering: range.count)
    }

    mutating func absorb(_ next: Self) -> Self? {
        matches += Self.moved(next.matches[...], by: summary.bytes)
        summary += next.summary
        guard isOverfull else { return nil }
        // Cut where a match starts, so none lies across the two.
        let cut = matches[matches.count / 2].lowerBound
        let rest = slice(cut..<summary.bytes)
        self = slice(0..<cut)
        return rest
    }

    mutating func splitOverfull() -> [Self] {
        var runs = Self.runs(of: matches, in: 0..<summary.bytes, atMost: Self.maximumMatches)
        self = runs.removeFirst()
        return runs
    }

    /// The run's text in `range`, whose ends lie in no match, given way to
    /// `bytes` bytes holding `found`, placed from the run's start.
    mutating func replace(_ range: Range<Int>, with found: [Range<Int>], covering bytes: Int) {
        let given = indices(in: range)
        let shift = bytes - range.count
        if shift != 0 {
            for index in given.upperBound..<matches.count { matches[index] = Self.moved(matches[index], by: shift) }
        }
        matches.replaceSubrange(given, with: found)
        summary = Summary(bytes: summary.bytes + shift, matches: matches.count)
    }

    private static func moved(_ match: Range<Int>, by shift: Int) -> Range<Int> {
        (match.lowerBound + shift)..<(match.upperBound + shift)
    }

    private static func moved(_ matches: ArraySlice<Range<Int>>, by shift: Int) -> [Range<Int>] {
        matches.map { moved($0, by: shift) }
    }

    /// `matches`, all in the text `bytes`, in as few runs of at most `count`
    /// matches as hold them, as even as they can be: together they cover
    /// `bytes`, each from its first match's start to the next run's.
    static func runs(of matches: [Range<Int>], in bytes: Range<Int>, atMost count: Int = filledMatches) -> [Self] {
        let runs = max(1, (matches.count + count - 1) / count)
        var start = bytes.lowerBound
        return (0..<runs).map { run in
            let (lower, upper) = (matches.count * run / runs, matches.count * (run + 1) / runs)
            let end = run + 1 < runs ? matches[upper].lowerBound : bytes.upperBound
            defer { start = end }
            return Self(moved(matches[lower..<upper], by: -start), covering: end - start)
        }
    }
}

// The owner's ruling TEXT-BINDING-3 (a): a `String` editor keeps today's
// storage and cost, so its matches stay an array.
/// A find bar's matches in a text, as UTF-8 offsets, in order and never
/// overlapping: in an array for a `String`'s, and for a ``TextBuffer``'s in a
/// tree, which an edit changes where it lies and a match is found in by its
/// number or its place.
enum FindMatchList {
    /// Every match, placed from the text's start.
    case array([Range<Int>])
    /// Runs of matches, which cover the text searched.
    case tree(SummedTree<FindMatchRun>)

    /// How many matches there are.
    var count: Int {
        switch self {
        case .array(let matches): matches.count
        case .tree(let tree): tree.summary.matches
        }
    }

    /// Every match, in order: an array's own; a tree's made, as long as
    /// they are many.
    var all: [Range<Int>] {
        switch self {
        case .array(let matches): return matches
        case .tree(let tree):
            var matches: [Range<Int>] = []
            matches.reserveCapacity(tree.summary.matches)
            var cursor = SummedTree<FindMatchRun>.LeafCursor(root: tree.root, at: 0)
            while let (run, start) = cursor.next() {
                for match in run.matches { matches.append((match.lowerBound + start)..<(match.upperBound + start)) }
            }
            return matches
        }
    }

    /// Match `index`.
    subscript(index: Int) -> Range<Int> {
        switch self {
        case .array(let matches): return matches[index]
        case .tree(let tree):
            let (run, before) = tree.leaf { $0.matches > index }
            let match = run.matches[index - before.matches]
            return (match.lowerBound + before.bytes)..<(match.upperBound + before.bytes)
        }
    }

    /// The first match that starts at or after `offset`, or the count.
    func firstIndex(startingAtOrAfter offset: Int) -> Int {
        switch self {
        case .array(let matches): return FindMatchSet.firstIndex(in: matches, startingAtOrAfter: offset)
        case .tree(let tree):
            let (run, before) = tree.leaf { $0.bytes > offset }
            return before.matches + FindMatchSet.firstIndex(in: run.matches, startingAtOrAfter: offset - before.bytes)
        }
    }

    /// The matches that reach into `bytes`.
    func touching(_ bytes: Range<Int>) -> ArraySlice<Range<Int>> {
        switch self {
        case .array(let matches):
            let lower = FindMatchSet.firstIndex(in: matches, endingAfter: bytes.lowerBound)
            var upper = lower
            while upper < matches.count, matches[upper].lowerBound < bytes.upperBound { upper += 1 }
            return matches[lower..<upper]
        case .tree(let tree):
            var touching: ArraySlice<Range<Int>> = []
            var cursor = SummedTree<FindMatchRun>.LeafCursor(root: tree.root, at: bytes.lowerBound)
            while let (run, start) = cursor.next(), start < bytes.upperBound {
                var index = FindMatchSet.firstIndex(in: run.matches, endingAfter: bytes.lowerBound - start)
                while index < run.matches.count, run.matches[index].lowerBound + start < bytes.upperBound {
                    touching.append((run.matches[index].lowerBound + start)..<(run.matches[index].upperBound + start))
                    index += 1
                }
            }
            return touching
        }
    }
}

extension SummedTree<FindMatchRun> {
    /// Adds `bytes` bytes of text after the last, holding `matches`, placed
    /// from the text's start.
    mutating func append(_ matches: [Range<Int>], covering bytes: Int) {
        let end = summary.bytes
        replace(end..<end, with: Self(leaves: FindMatchRun.runs(of: matches, in: end..<(end + bytes))))
    }

    /// The text `range`, whose ends lie in no match, given way to `bytes`
    /// bytes holding `matches`, placed from the text's start: in the run that
    /// holds it all, where one does and is left enough matches to stand.
    mutating func replaceMatches(in range: Range<Int>, with matches: [Range<Int>], covering bytes: Int) {
        let isOnlyRun = root.height == 0
        let lower = range.lowerBound
        let edit = { (run: inout FindMatchRun, before: FindMatchRun.Summary) -> Bool in
            let local = (range.lowerBound - before.bytes)..<(range.upperBound - before.bytes)
            guard local.upperBound <= run.summary.bytes else { return false }
            let kept = run.matches.count - run.indices(in: local).count
            guard isOnlyRun || kept + matches.count >= FindMatchRun.minimumMatches else { return false }
            let found = matches.map { ($0.lowerBound - before.bytes)..<($0.upperBound - before.bytes) }
            run.replace(local, with: found, covering: bytes)
            return true
        }
        guard !modifyLeaf(where: { $0.bytes > lower }, edit) else { return }
        replace(range, with: Self(leaves: FindMatchRun.runs(of: matches, in: lower..<(lower + bytes))))
    }
}
