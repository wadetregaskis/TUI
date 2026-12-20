//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+Find.swift
//
//  The find and replace bar a text editor draws above its text, presented by
//  `findNavigator(isPresented:)` or the editor's own Ctrl-F.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIPickers

// MARK: - Matching

// Decisions B81: the find bar's options are macOS's find bar's.
/// How the find bar matches: the options its menu sets, as macOS's find bar's.
/// By default, as SwiftUI's find interface does: anywhere,
/// without regard to case.
struct FindOptions: Equatable {
    /// Where in a word a match may stand.
    enum Placement: Hashable, CaseIterable {
        /// Anywhere.
        case contains
        /// At the start of a word.
        case startsWith
        /// A whole word, start and end.
        case fullWord
        /// At the end of a word.
        case endsWith
    }

    var ignoresCase = true
    var placement = Placement.contains
}

/// Where a search string occurs in a text, under the find bar's options.
enum FindMatches {
    /// The ranges of `text` at which `query` occurs, from the start of
    /// `bounds` (all of it by default) to its end — none for an empty query.
    /// Each starts where the last ends: a match is never searched for inside
    /// another.
    static func matches(
        of query: String, in text: String, options: FindOptions = FindOptions(), within bounds: Range<String.Index>? = nil
    ) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        let bounds = bounds ?? text.startIndex..<text.endIndex
        var searchStart = bounds.lowerBound
        let compare: String.CompareOptions = options.ignoresCase ? .caseInsensitive : []
        while let match = text.range(of: query, options: compare, range: searchStart..<bounds.upperBound) {
            if match.isEmpty { break }
            if Self.stands(match, in: text, as: options.placement) {
                found.append(match)
                searchStart = match.upperBound
            } else {
                searchStart = text.index(after: match.lowerBound)
            }
        }
        return found
    }

    /// Whether `match` stands where `placement` asks: at a word's start, where
    /// the character before is no word's; at its end, where the character after
    /// is none; a whole word, both.
    static func stands(_ match: Range<String.Index>, in text: String, as placement: FindOptions.Placement)
        -> Bool
    {
        func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
        var startsWord: Bool {
            match.lowerBound == text.startIndex || !isWord(text[text.index(before: match.lowerBound)])
        }
        var endsWord: Bool { match.upperBound == text.endIndex || !isWord(text[match.upperBound]) }
        switch placement {
        case .contains: return true
        case .startsWith: return startsWord
        case .fullWord: return startsWord && endsWord
        case .endsWith: return endsWord
        }
    }

    /// The match `delta` steps on from `current`, wrapping round `count`
    /// matches: what the bar's arrows and Ctrl-G step to.
    static func index(from current: Int, by delta: Int, among count: Int) -> Int {
        let stepped = min(current, count - 1) + delta
        return (stepped % count + count) % count  // `delta` may be negative
    }

    // TEXTIN-2: Replace All used to hang at thousands of matches.
    /// `text` with each of `matches`, UTF-8 offsets into it in order and
    /// apart, replaced by `replacement`: built in one pass, the text between
    /// the matches copied once. Replace All used to make each replacement in
    /// a copy of the whole text, found by walking it from its start, a hang
    /// at thousands of matches in a large text.
    static func replacing(_ matches: [Range<Int>], in text: String, with replacement: String) -> String {
        let view = text.utf8
        var result = ""
        result.reserveCapacity(
            view.count + matches.count * replacement.utf8.count - matches.reduce(0) { $0 + $1.count })
        var taken = text.startIndex
        for match in matches {
            let lower = view.index(view.startIndex, offsetBy: match.lowerBound)
            result += text[taken..<lower]
            result += replacement
            taken = view.index(view.startIndex, offsetBy: match.upperBound)
        }
        result += text[taken...]
        return result
    }
}

// MARK: - The bar

// TEXTIN-1: the matches used to be found two or three times a key.
/// The find bar: a search field, the count, the previous and next buttons and
/// Done, and below it, where replace is allowed, a replacement field with
/// Replace and Replace All.
///
/// Return in the search field finds the next match, and in the replacement
/// field replaces the current one; Escape closes the bar. A match is shown by
/// selecting it in the editor, which scrolls to it.
///
/// The matches are asked of the editor's ``FindMatchCache``, which finds them
/// once for a query and a text and carries them through the editor's edits:
/// asked afresh in this body and the editor's on every evaluation, a key
/// with the bar up searched the whole document two or three times.
struct _FindBar: View {
    /// The text, written by Replace before the editor has drawn.
    let text: EditorTextBinding
    /// The text as the matches are found in: the editor's
    /// (`TextEditor.searchedText()`), the same text while it is unchanged,
    /// which the cache knows at once.
    let searched: () -> EditorStorage
    @Binding var query: String
    @Binding var replacement: String
    @Binding var current: Int
    @Binding var options: FindOptions
    let supportsReplace: Bool
    var menuTarget: TextEditingMenuTarget?
    /// Where the matches are kept.
    let cache: FindMatchCache
    /// Selects match `index` of the matches given, in the editor.
    let select: (FindMatchSet, Int) -> Void
    /// Which of the matches given the editor's selection is, if it is one:
    /// the current match, which ``current`` names only until an edit moves
    /// it among the others (`TextEditor.selectedMatch(in:)`).
    let selected: (FindMatchSet) -> Int?
    /// Closes the bar.
    let close: () -> Void

    private var handler: TextEditorHandler? { menuTarget?.handler as? TextEditorHandler }

    private func found(_ query: String, options: FindOptions) -> FindMatchSet {
        cache.matches(of: query, options: options, in: searched())
    }

    @FocusState private var isQueryFocused: Bool
    /// Whether the query changed while its search had found nothing yet: the
    /// first match it finds is then selected, as it would have been had the
    /// search found it at once.
    @State private var selectsFirstFound = false
    @Environment(\.stringLanguage) private var stringLanguage

    private func string(_ key: some FrameworkLocalizationKey) -> String {
        LocalizationService.shared.frameworkReading(key.rawValue, in: stringLanguage).text
    }

    /// `focused(_:)` and `onAppear(perform:)` are applied, and erased, by
    /// TUIFoundation (`erasedFocused(_:)`, `erasedOnAppear(perform:)`): their
    /// results name types only it can see, which this module would look up at
    /// run time on every evaluation (CONTRIBUTING.md, "Crossing a module
    /// boundary").
    var body: some View {
        let matches = found(query, options: options)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 1) {
                TextField(string(LocalizationKey.Label.find), text: $query)
                    .erasedFocused($isQueryFocused)
                    .onSubmit { step(by: 1) }
                Text(verbatim: Self.counter(
                    current: currentIndex(in: matches), of: matches.count, searching: !matches.isComplete))
                Button("‹") { step(by: -1) }
                Button("›") { step(by: 1) }
                Button(localized: LocalizationKey.Button.done) { close() }
            }
            optionsRow
            if supportsReplace {
                HStack(spacing: 1) {
                    TextField(string(LocalizationKey.Label.replaceWith), text: $replacement)
                        .onSubmit { replaceCurrent() }
                    Button(localized: LocalizationKey.Button.replace) { replaceCurrent() }
                    Button(localized: LocalizationKey.Button.replaceAll) { replaceAll() }
                }
            }
        }
        .onExitCommand { close() }
        .erasedOnAppear { isQueryFocused = true }
        .onChange(of: query) { _, newQuery in
            selectFirst(of: found(newQuery, options: options))
        }
        .onChange(of: options) { _, newOptions in
            selectFirst(of: found(query, options: newOptions))
        }
        // A large text's matches come in over the frames after a key.
        .onChange(of: matches.isEmpty) { _, isEmpty in
            guard selectsFirstFound, !isEmpty else { return }
            selectsFirstFound = false
            select(matches, 0)
        }
        // Over with nothing found: nothing will be. (With a match, the
        // change above selects it, whichever of the two is seen first.)
        .onChange(of: matches.isComplete) { _, isComplete in
            if isComplete, matches.isEmpty { selectsFirstFound = false }
        }
    }

    /// The matches `found` gives once the search has gone far enough for a
    /// step of `delta` from match `index`: past the next match, or, back from
    /// the first, to the last. Not round to the first while the next is not
    /// found yet. Ctrl-G's too (`TextEditor.stepFind(by:)`).
    static func searched(
        for delta: Int, from index: Int, in cache: FindMatchCache, _ found: () -> FindMatchSet
    ) -> FindMatchSet {
        let matches = found()
        guard !matches.isComplete else { return matches }
        if delta < 0, index + delta < 0 {
            cache.searchToEnd()
        } else {
            cache.searchUntil(moreThan: index + delta)
        }
        return found()
    }

    /// Which match is current, of how many: `3/7`, or `0/0` with none. A
    /// position, not words, so it is drawn as it is and never looked up.
    ///
    /// A function of its own, not an expression in ``body``: written there as
    /// a key, its ternary of a literal and an interpolation took the body past
    /// the type-check guard's 2,000 solver scopes once `LocalizedStringKey`
    /// had SwiftUI's typed interpolations, and as a `String` it still did.
    /// While the search goes on, the count is of the matches found so far,
    /// and a `+` says more may come: `3/7+`.
    private static func counter(current: Int, of count: Int, searching: Bool) -> String {
        (count == 0 ? "0/0" : "\(min(current, count - 1) + 1)/\(count)") + (searching ? "+" : "")
    }

    /// Selects the first of `matches`, a new query's or new options', where
    /// there is one; where the search has not found it yet, the first it
    /// finds.
    private func selectFirst(of matches: FindMatchSet) {
        current = 0
        selectsFirstFound = matches.isEmpty && !matches.isComplete
        if !matches.isEmpty { select(matches, 0) }
    }

    // Decisions B81: the options as a row of their own.
    /// The options macOS's find bar has in the menu under its magnifier:
    /// whether case matters, and where in a word a match may stand — here a
    /// row of their own: a toggle, and the four placements side by side as a
    /// segmented picker where the row has room for them, else a button that
    /// steps through them. Not a `Menu`, which lives in a module a text editor
    /// does not depend on.
    private var optionsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) {
                ignoreCaseToggle
                // No label: the segments say what the control is.
                Picker("", selection: $options.placement) {
                    ForEach(FindOptions.Placement.allCases, id: \.self) { placement in
                        Text(localized: Self.placementKey(placement)).tag(placement)
                    }
                }
                .pickerStyle(.segmented)
            }
            HStack(spacing: 1) {
                ignoreCaseToggle
                Button(localized: Self.placementKey(options.placement)) {
                    let all = FindOptions.Placement.allCases
                    options.placement = all[((all.firstIndex(of: options.placement) ?? 0) + 1) % all.count]
                }
            }
        }
    }

    private var ignoreCaseToggle: some View {
        Toggle(string(LocalizationKey.Label.ignoreCase), isOn: $options.ignoresCase)
    }

    /// The words a placement is named by.
    private static func placementKey(_ placement: FindOptions.Placement) -> LocalizationKey.Label {
        switch placement {
        case .contains: .findContains
        case .startsWith: .findStartsWith
        case .fullWord: .findFullWord
        case .endsWith: .findEndsWith
        }
    }

    /// The current match of `matches`: the one selected in the editor, where
    /// the selection is one, else the one last stepped to.
    private func currentIndex(in matches: FindMatchSet) -> Int {
        selected(matches) ?? current
    }

    /// Moves to the next (`delta` 1) or previous (-1) match, wrapping.
    ///
    /// Queries matches fresh when invoked rather than capturing `body`'s
    /// snapshot, so back-to-back activations before the next render see
    /// up-to-date offsets.
    private func step(by delta: Int) {
        let matches = Self.searched(for: delta, from: currentIndex(in: found(query, options: options)), in: cache) {
            found(query, options: options)
        }
        guard !matches.isEmpty else { return }
        current = FindMatches.index(from: currentIndex(in: matches), by: delta, among: matches.count)
        select(matches, current)
    }

    /// Replaces `replaced`, matches in the text in order, as one step to
    /// undo: as the editor's own edit where it has drawn
    /// (``TextEditorHandler/replace(_:with:)``), else in the bound text.
    ///
    /// - Returns: Whether the binding accepted the edit.
    private func replace(_ replaced: [Range<Int>]) -> Bool {
        if let handler {
            var accepted = false
            _ = handler.recordingUndoStep {
                accepted = handler.replace(replaced, with: replacement)
                return accepted
            }
            return accepted
        } else {
            let previous = text.storage
            let edited = EditorStorage.string(FindMatches.replacing(replaced, in: previous.string, with: replacement))
            text.write(edited)
            // Refused only where the binding kept the text it had, as the
            // handler's write judges: one that normalises the edit took it.
            let kept = text.storage
            return !(kept.hasSameBytes(as: previous) && !edited.hasSameBytes(as: previous))
        }
    }

    /// Replaces the current match, then shows the one that takes its place.
    ///
    /// Queries matches fresh on every call so rapid Return presses before a
    /// frame re-evaluates never splice against stale UTF-8 offsets. If the
    /// binding refuses the edit, keeps the current selection untouched instead
    /// of stepping past it.
    private func replaceCurrent() {
        let matches = found(query, options: options)
        guard !matches.isEmpty else { return }
        let match = matches.utf8[min(currentIndex(in: matches), matches.count - 1)]
        guard replace([match]) else { return }
        let remaining = found(query, options: options)
        guard !remaining.isEmpty else { return }
        // The next match after the replacement, which now sits at this index
        // unless the replacement itself matched.
        let after = FindMatchSet.firstIndex(
            in: remaining.utf8, startingAtOrAfter: match.lowerBound + replacement.utf8.count)
        current = after < remaining.count ? after : 0
        select(remaining, current)
    }

    /// Replaces every match: the search finished first, where it had not.
    private func replaceAll() {
        _ = found(query, options: options)
        cache.searchToEnd()
        let matches = found(query, options: options)
        guard !matches.isEmpty else { return }
        if replace(matches.utf8) { current = 0 }
    }
}
