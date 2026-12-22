//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchSet+Buffer.swift
//
//  The find bar's matches in a `TextBuffer`: searched on for a slice at a
//  time and carried through an edit in the tree they are held in
//  (`FindMatchList`), so neither costs the matches there are.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FindMatchSet {
    /// These matches with the search gone on from ``searched`` in `buffer`,
    /// their text, through a run of whole lines `bytes` long, or a little
    /// longer (``searchingOn(bytes:)``): for a query with a line break in it
    /// too, whose last match may reach past the run.
    func searchingOn(bytes: Int, in buffer: TextBuffer, adding tree: SummedTree<FindMatchRun>) -> Self {
        let end = buffer.lineStart(atOrAfter: searched + max(1, bytes))
        let (found, next) = BufferFind(query, options: options, in: buffer).matches(from: searched, to: end)
        var tree = tree
        tree.append(found, covering: next - searched)
        return Self(query: query, options: options, text: text, matches: .tree(tree), searched: next)
    }

    /// These matches, held in `tree`, carried through `edit`, which left
    /// `buffer`, `layout`'s text: the lines the edit put in are searched
    /// again, and the rest are where they were, from their runs' starts.
    ///
    /// For a query with a line break, a match may start in a line before the
    /// edit and reach into it, so the search starts as many lines before it as
    /// a match has breaks. And the matches after the edit may fall otherwise
    /// than they did ("\n\n" in a run of line breaks one longer), so it goes on
    /// until it stands where the search of the text before stood: from there
    /// the two texts are the same, and so are their matches.
    func carried(
        through edit: EditorMarkEdit, to layout: EditorLayout, _ buffer: TextBuffer, in tree: SummedTree<FindMatchRun>
    ) -> Self {
        func carried(_ tree: SummedTree<FindMatchRun>, searched: Int) -> Self {
            Self(query: query, options: options, text: .buffer(buffer), matches: .tree(tree), searched: searched)
        }
        guard !query.isEmpty else { return carried(tree, searched: buffer.utf8Count) }
        let find = BufferFind(query, options: options, in: buffer)
        let touched = Self.lines(touchedBy: edit, in: layout)
        let shift = edit.newEnd - edit.oldEnd
        var start = touched.lowerBound
        if find.lineBreaks > 0 {
            let line = layout.line(containingUTF8Offset: edit.start)
            start = searchStart(after: buffer.lineStart(max(0, line - find.lineBreaks)))
        }
        // Past the search: what it found stands, and it goes on from there.
        guard isComplete || start < searched else { return carried(tree, searched: searched) }
        var tree = tree
        var found: [Range<Int>] = []
        var (next, end) = (start, touched.upperBound)
        var step = TextChunk.maximumLength
        while true {
            let more = find.matches(from: next, to: end)
            found += more.found
            next = more.next
            // Where the text before was not searched, this one goes on from here.
            guard end - shift < searched else {
                tree.replaceMatches(in: start..<tree.summary.bytes, with: found, covering: next - start)
                return carried(tree, searched: next)
            }
            let before = searchStart(after: end - shift)
            if before == next - shift {
                tree.replaceMatches(in: start..<before, with: found, covering: next - start)
                return carried(tree, searched: searched + shift)
            }
            end = buffer.lineStart(atOrAfter: end + step)
            step *= 2
        }
    }

    /// Where the search that found these matches goes on from once it has
    /// every match that starts before `offset`: `offset`, or the end of the
    /// last of them, where it reaches past it.
    private func searchStart(after offset: Int) -> Int {
        let index = matches.firstIndex(startingAtOrAfter: offset)
        return index == 0 ? offset : max(offset, matches[index - 1].upperBound)
    }
}
