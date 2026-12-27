//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchSet.swift
//
//  The find bar's matches in one text, found once for each query, options
//  and text, and carried through the editor's own edits by searching again
//  only the lines an edit touched: so a key with the bar up costs the edit
//  and the screen, not the document (TEXTIN-1).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation

/// The find bar's matches of a query in one text, as UTF-8 offsets into it,
/// in order and never overlapping.
///
/// A match never spans a line break while the query has none, and where in
/// a line the matches fall depends on that line alone: a line's search
/// starts at a break, which no match takes in, and a word's edges are read
/// from the characters beside the match, the break included. So after an
/// edit only the lines it touched are searched again, and the matches either
/// side of them are kept, moved by what the edit put in. A query with a line
/// break in it is searched for whole after every edit of a `String`; a
/// ``TextBuffer``'s matches are carried, and searched for a slice at a time,
/// for every query (`FindMatchSet+Buffer.swift`).
///
/// And so a large text is searched a run of lines at a time
/// (``searchingOn(bytes:)``): the matches of the lines before ``searched``
/// found, and the rest still to search, so a key typed into the find bar
/// costs a slice of the text, not the whole of it, and the matches fill in
/// over the frames after it. 100 MB of Markdown took 0.2 s a key, searched
/// whole, in a debug build.
struct FindMatchSet {
    let query: String
    let options: FindOptions
    /// The text the matches are of.
    let text: EditorStorage
    /// The matches: those before ``searched``, while the search has not
    /// reached the end.
    let matches: FindMatchList
    /// Every match, as UTF-8 offsets into ``text``: made, for a buffer's,
    /// as long as they are many, so for Replace All, not for a key.
    var utf8: [Range<Int>] { matches.all }
    /// How far into ``text`` the search has reached, in bytes: the start of
    /// a line, or the end of a match that reaches past it (of a query with a
    /// line break, in a buffer), or the text's end once every match is found.
    let searched: Int
    /// Made for this set alone: two sets with one identity are the same set,
    /// which is how the editor tells a set it has drawn from a new one
    /// without comparing the matches or the texts.
    let identity = Identity()

    /// What a set is told apart by (``identity``).
    final class Identity: Sendable {}

    /// The matches of `query` in all of `text`.
    init(query: String, options: FindOptions, text: EditorStorage) {
        self.query = query
        self.options = options
        self.text = text
        let found = Self.search(query, options: options, in: text, bytes: 0..<text.utf8Count)
        matches = text.isBuffer
            ? .tree(SummedTree(leaves: FindMatchRun.runs(of: found, in: 0..<text.utf8Count))) : .array(found)
        searched = text.utf8Count
    }

    /// The matches of `query` in all of `text`, an editor's `String`.
    init(query: String, options: FindOptions, text: String) {
        self.init(query: query, options: options, text: .string(text))
    }

    /// The matches of `query` in `text` up to `searched`.
    init(query: String, options: FindOptions, text: EditorStorage, matches: FindMatchList, searched: Int) {
        (self.query, self.options, self.text, self.matches, self.searched) = (query, options, text, matches, searched)
    }

    /// The matches `utf8` of `query` in `text`, a `String`, up to `searched`.
    private init(query: String, options: FindOptions, text: EditorStorage, utf8: [Range<Int>], searched: Int) {
        self.init(query: query, options: options, text: text, matches: .array(utf8), searched: searched)
    }

    /// No match of `query` in `text` found yet, and none of it searched: what
    /// ``searchingOn(bytes:)`` goes on from. An empty query matches nothing,
    /// so its search is over before it begins.
    static func unsearched(_ query: String, options: FindOptions, in text: EditorStorage) -> Self {
        Self(
            query: query, options: options, text: text, matches: text.isBuffer ? .tree(SummedTree()) : .array([]),
            searched: query.isEmpty ? text.utf8Count : 0)
    }

    var count: Int { matches.count }
    var isEmpty: Bool { matches.count == 0 }  // swiftlint:disable:this empty_count

    /// Whether the whole text is searched, and every match found.
    var isComplete: Bool { searched >= text.utf8Count }

    /// These matches with the search gone on from ``searched`` through a
    /// run of whole lines `bytes` long, or a little longer, to the end of the
    /// line it ends in; to the end of a `String` where the query has a line
    /// break in it, which a match may span.
    func searchingOn(bytes: Int) -> Self {
        guard !isComplete else { return self }
        if case .buffer(let buffer) = text, case .tree(let tree) = matches {
            return searchingOn(bytes: bytes, in: buffer, adding: tree)
        }
        guard !query.contains(where: \.isNewline) else {
            return Self(query: query, options: options, text: text)
        }
        let end = Self.lineStart(atOrAfter: searched + max(1, bytes), in: text)
        let found = utf8 + Self.search(query, options: options, in: text, bytes: searched..<end)
        return Self(query: query, options: options, text: text, utf8: found, searched: end)
    }

    /// These matches with the search gone on in slices of `sliceBytes` until
    /// more than `count` matches are found or the text ends: for a `String`'s
    /// array, accumulates into one array rather than copying every match found
    /// so far on each slice (`searchUntil` / `searchToEnd`).
    func searching(untilMoreThan count: Int, sliceBytes: Int) -> Self {
        guard !isComplete, self.count <= count else { return self }
        if case .buffer = text, case .tree = matches {
            var found = self
            while !found.isComplete, found.count <= count {
                found = found.searchingOn(bytes: sliceBytes)
            }
            return found
        }
        guard !query.contains(where: \.isNewline) else {
            return Self(query: query, options: options, text: text)
        }
        var accumulated = utf8
        var cursor = searched
        let total = text.utf8Count
        let step = max(1, sliceBytes)
        if count >= .max - 1 {
            accumulated += Self.search(query, options: options, in: text, bytes: cursor..<total)
            cursor = total
        } else {
            while cursor < total, accumulated.count <= count {
                let end = Self.lineStart(atOrAfter: cursor + step, in: text)
                accumulated += Self.search(query, options: options, in: text, bytes: cursor..<end)
                cursor = end
            }
        }
        return Self(query: query, options: options, text: text, utf8: accumulated, searched: cursor)
    }

    /// The first line's start at or after `offset` in `text`: just after the
    /// next line feed, or the text's end where none follows (a `String` of
    /// lone carriage returns is searched whole; a buffer's tree knows every
    /// line's start).
    static func lineStart(atOrAfter offset: Int, in text: EditorStorage) -> Int {
        let total = text.utf8Count
        guard offset > 0, offset < total else { return min(max(0, offset), total) }
        if case .buffer(let buffer) = text { return buffer.lineStart(atOrAfter: offset) }
        return unsafe text.withContiguousBytes { bytes -> Int in
            guard let base = bytes.baseAddress else { return total }
            // At a line's start already where the byte before is a line feed.
            if unsafe bytes[offset - 1] == 0x0A { return offset }
            guard let found = unsafe memchr(base + offset, 0x0A, total - offset) else { return total }
            return unsafe UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found)) + 1
        } ?? total
    }

    /// Whether these are the matches of `query` under `options` in `text`.
    func answers(_ query: String, options: FindOptions, in text: EditorStorage) -> Bool {
        self.query == query && self.options == options && self.text.isSameText(as: text)
    }

    /// The matches of `query` in the bytes `bytes` of `text`, which start and
    /// end on a character's edge: the search starts there, and a match's
    /// edges as a word are read from `text`'s characters either side.
    static func search(_ query: String, options: FindOptions, in text: EditorStorage, bytes: Range<Int>) -> [Range<Int>] {
        switch text {
        case .string(let text):
            return search(query, options: options, in: text, bytes: bytes)
        case .buffer(let buffer):
            return BufferFind(query, options: options, in: buffer).matches(from: bytes.lowerBound, to: bytes.upperBound).found
        }
    }

    /// ``search(_:options:in:bytes:)`` of a `String`.
    static func search(_ query: String, options: FindOptions, in text: String, bytes: Range<Int>) -> [Range<Int>] {
        asciiSearch(query, options: options, in: text, bytes: bytes)
            ?? foundationSearch(query, options: options, in: text, bytes: bytes)
    }

    /// ``search(_:options:in:bytes:)`` by Foundation's
    /// `range(of:options:range:)`, a character at a time
    /// (``FindMatches/matches(of:in:options:within:)``): what a line that
    /// ``asciiSearch(_:options:in:bytes:)`` cannot search by its bytes is
    /// searched by, and every query it cannot search.
    static func foundationSearch(
        _ query: String, options: FindOptions, in text: String, bytes: Range<Int>
    ) -> [Range<Int>] {
        let utf8 = text.utf8
        let lower = utf8.index(utf8.startIndex, offsetBy: bytes.lowerBound)
        let upper = utf8.index(utf8.startIndex, offsetBy: bytes.upperBound)
        return FindMatches.matches(of: query, in: text, options: options, within: lower..<upper).map {
            utf8.distance(from: utf8.startIndex, to: $0.lowerBound)..<utf8.distance(from: utf8.startIndex, to: $0.upperBound)
        }
    }

    /// These matches carried through `edit`, made to ``text``, which left
    /// `layout`'s text: the lines the edit put in are searched again and the
    /// rest moved by it.
    ///
    /// Matches still to find stay so: an edit past ``searched`` leaves the
    /// matches before it as they are, and one that reaches across it is
    /// searched as far as the lines it touched, where the search goes on.
    func carried(through edit: EditorMarkEdit, to layout: EditorLayout) -> Self {
        let after = layout.storage
        if case .buffer(let buffer) = after, case .tree(let tree) = matches {
            return carried(through: edit, to: layout, buffer, in: tree)
        }
        let utf8 = self.utf8
        guard !query.contains(where: \.isNewline) else {
            return Self(query: query, options: options, text: after)
        }
        guard isComplete else { return carriedPartly(through: edit, to: layout) }
        let total = after.utf8Count
        // Every line the edit's new bytes touch, whole, breaks included.
        let region = Self.lines(touchedBy: edit, in: layout)
        let shift = edit.newEnd - edit.oldEnd
        // The same lines in the text before: they start where they did, and
        // end where they did, moved by what the edit put in.
        let oldEnd = region.upperBound - shift
        var carried: [Range<Int>] = []
        carried.reserveCapacity(utf8.count + 1)
        let before = Self.firstIndex(in: utf8, endingAfter: region.lowerBound)
        carried += utf8[..<before]
        carried += Self.search(query, options: options, in: after, bytes: region)
        let kept = Self.firstIndex(in: utf8, startingAtOrAfter: oldEnd)
        for match in utf8[kept...] { carried.append((match.lowerBound + shift)..<(match.upperBound + shift)) }
        return Self(query: query, options: options, text: after, utf8: carried, searched: total)
    }

    /// ``carried(through:to:)`` of matches not all found yet.
    private func carriedPartly(through edit: EditorMarkEdit, to layout: EditorLayout) -> Self {
        let after = layout.storage
        let utf8 = self.utf8
        let region = Self.lines(touchedBy: edit, in: layout)
        let shift = edit.newEnd - edit.oldEnd
        // Past the search: what it found stands, and it goes on from where it was.
        guard region.lowerBound < searched else {
            return Self(query: query, options: options, text: after, utf8: utf8, searched: searched)
        }
        var carried = Array(utf8[..<Self.firstIndex(in: utf8, endingAfter: region.lowerBound)])
        carried += Self.search(query, options: options, in: after, bytes: region)
        // Inside the search: the matches after the lines touched move with them.
        guard region.upperBound - shift <= searched else {
            return Self(query: query, options: options, text: after, utf8: carried, searched: region.upperBound)
        }
        let kept = Self.firstIndex(in: utf8, startingAtOrAfter: region.upperBound - shift)
        for match in utf8[kept...] { carried.append((match.lowerBound + shift)..<(match.upperBound + shift)) }
        return Self(query: query, options: options, text: after, utf8: carried, searched: searched + shift)
    }

    /// The bytes of every line `edit`'s new bytes touch in `layout`, the text
    /// it left: whole lines, breaks included.
    static func lines(touchedBy edit: EditorMarkEdit, in layout: EditorLayout) -> Range<Int> {
        let first = layout.line(containingUTF8Offset: edit.start)
        let last = layout.line(containingUTF8Offset: max(edit.start, edit.newEnd))
        let end = last + 1 < layout.lines.count ? layout.lineStart(last + 1) : layout.storage.utf8Count
        return layout.lineStart(first)..<end
    }

    /// The matches that reach into `bytes`, as offsets into ``text``.
    func matches(touching bytes: Range<Int>) -> ArraySlice<Range<Int>> { matches.touching(bytes) }

    /// The first match in `matches` that ends after `offset`.
    static func firstIndex(in matches: [Range<Int>], endingAfter offset: Int) -> Int {
        var (low, high) = (0, matches.count)
        while low < high {
            let middle = (low + high) / 2
            if matches[middle].upperBound <= offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The first match in `matches` that starts at or after `offset`.
    static func firstIndex(in matches: [Range<Int>], startingAtOrAfter offset: Int) -> Int {
        var (low, high) = (0, matches.count)
        while low < high {
            let middle = (low + high) / 2
            if matches[middle].lowerBound < offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Match `index` as character offsets into ``text``: found through
    /// `layout` where it is of the same text, a walk of its line; else by
    /// walking the text.
    func characterOffsets(of index: Int, layout: EditorLayout?) -> Range<Int> {
        let match = matches[index]
        // Character offsets are a `String` editor's: its text is its own.
        let text = text.string
        let view = text.utf8
        let lower = view.index(view.startIndex, offsetBy: match.lowerBound)
        let upper = view.index(view.startIndex, offsetBy: match.upperBound)
        if let layout, layout.storage.isSameText(as: self.text) {
            return layout.offset(of: lower, in: text)..<layout.offset(of: upper, in: text)
        }
        let start = text.distance(from: text.startIndex, to: lower)
        return start..<(start + text.distance(from: lower, to: upper))
    }
}

/// What an editor's find bar is looking for, while it is up, and where it
/// keeps what it found.
struct FindRequest {
    let query: String
    let options: FindOptions
    let cache: FindMatchCache
}

/// Where an editor's find bar keeps its matches: found once for a query,
/// its options and a text, whoever asks (the bar's count, the editor's
/// tints, Ctrl-G), and carried by the editor through each of its own edits
/// (``carry(_:from:to:)``), so the bar's next question about the edited text
/// is answered without a search.
///
/// A reference, held by the editor's `@State` and lent to its handler while
/// the bar is up: the handler makes the edits, the bar asks the questions.
///
/// A new query is searched for a slice at a time (``FindMatchSet/searchingOn(bytes:)``):
/// the first as it is asked for, and the rest at the end of each frame the
/// editor draws (``searchMore()``), so a key typed into the bar is
/// answered at once and the count fills in over the frames after it. A
/// query changed before the search ends starts a search of its own, and the
/// old one goes no further. Observable, so the bar's count is drawn again as
/// the matches come in.
@Observable
final class FindMatchCache {
    nonisolated init() {}

    /// The matches last found or carried.
    private(set) var current: FindMatchSet?

    /// How many times a text has been searched for a query afresh: the test
    /// seam that counts what a key costs with the bar up.
    @ObservationIgnored private(set) var searches = 0

    /// The bytes a slice of a search searches: a number of bytes, not a
    /// time, so a frame finds the same matches, and draws the same count, on
    /// any machine however loaded, and a text of fewer is searched whole as
    /// its query is typed. About 7 ms of a debug build's over Markdown all of
    /// ASCII; more over lines that are not, which Foundation searches.
    static let bytesPerFrame = 1 << 20

    /// The bytes a slice searches where a test binds it, in place of
    /// ``bytesPerFrame``.
    @TaskLocal static var bytesPerSlice: Int?

    /// The bytes a slice searches: a test's ``bytesPerSlice``, or
    /// ``bytesPerFrame``.
    static var sliceBytes: Int { bytesPerSlice ?? bytesPerFrame }

    /// The matches of `query` under `options` in `text`: the ones kept, while
    /// they are of that text and that query, else searched for afresh, a
    /// slice of the text now and the rest over the frames after
    /// (``searchMore()``).
    func matches(of query: String, options: FindOptions, in text: EditorStorage) -> FindMatchSet {
        if let current, current.answers(query, options: options, in: text) { return current }
        let found = FindMatchSet.unsearched(query, options: options, in: text)
            .searchingOn(bytes: Self.sliceBytes)
        searches += 1
        current = found
        return found
    }

    /// The matches of `query` under `options` in `text`, an editor's
    /// `String`.
    func matches(of query: String, options: FindOptions, in text: String) -> FindMatchSet {
        matches(of: query, options: options, in: .string(text))
    }

    /// Whether the matches kept are still being searched for.
    var isSearching: Bool { current.map { !$0.isComplete } ?? false }

    /// Searches on for the matches kept, a slice of ``sliceBytes`` bytes.
    ///
    /// - Returns: Whether every match is found.
    @discardableResult
    func searchMore() -> Bool {
        guard let current, !current.isComplete else { return true }
        let more = current.searchingOn(bytes: Self.sliceBytes)
        self.current = more
        return more.isComplete
    }

    /// Searches on until more than `count` matches are found, or the text's
    /// end: what a step to the next match needs, which must not wrap round to
    /// the first before the last is found.
    func searchUntil(moreThan count: Int) {
        guard let found = current, !found.isComplete, found.count <= count else { return }
        current = found.searching(untilMoreThan: count, sliceBytes: Self.sliceBytes)
    }

    /// Searches on to the text's end: what a step back from the first match,
    /// to the last, and Replace All need.
    func searchToEnd() {
        searchUntil(moreThan: .max - 1)
    }

    /// Whether the matches kept are of `layout`'s text, so an edit made from
    /// it carries them (``carry(_:to:)``). Asked before the edit is laid out,
    /// while `layout` still has its text.
    func carries(from layout: EditorLayout) -> Bool {
        current.map { $0.text.isSameText(as: layout.storage) } ?? false
    }

    /// Carries the matches kept through `edit`, which left `layout`'s text:
    /// the lines it touched searched again, the rest moved.
    func carry(_ edit: EditorMarkEdit, to layout: EditorLayout) {
        current = current?.carried(through: edit, to: layout)
    }
}
