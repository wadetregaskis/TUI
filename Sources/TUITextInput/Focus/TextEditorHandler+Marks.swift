//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+Marks.swift
//
//  The editor's side of its marks (B-ATTRED-13, lane H3 of the highlighting
//  design's §8.6): the app's and the find bar's matches (decisions B81)
//  taken each frame, carried through the editor's edits, and each drawn
//  line's found; and the find bar's keys.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TextEditorHandler {
    /// Notes whether the editor has a find bar for Ctrl-F to open
    /// (``yieldsControlFToFind``).
    func noteFind(opensOnControlF: Bool) {
        yieldsControlFToFind = opensOnControlF
    }

    // Decisions B81.
    /// Whether `event` is a Control chord on one of `letters` that the editor
    /// leaves to its find bar: Ctrl-F, which opens it, and Ctrl-G, which
    /// steps through its matches — where it has a bar.
    func isFindChord(_ event: KeyEvent, on letters: Set<Character>) -> Bool {
        guard yieldsControlFToFind, event.ctrl, !event.alt, case .character(let letter) = event.key else { return false }
        return letters.contains(letter)
    }

    /// Takes the frame's marks: the app's, stated with their text, whose
    /// attributes are drawn as highlighting's are, under `environment`; and
    /// the find bar's matches.
    @MainActor
    func noteMarks(app: EditorMarkStatement?, find: FindMatchSet?, environment: EnvironmentValues) {
        // TEXT-BINDING-1 (c): an app's marks are stated over a `String`,
        // which a buffer's text never is, so none are drawn over one until
        // stage 6.
        marks.note(app: text.isBuffer ? nil : app, find: find, in: layout()) {
            (attributedSource != nil ? attributedStyling : nil) ?? EditorAttributedStyling(in: environment)
        }
    }

    /// The find bar's matches of the text, for `request`, or `nil` while the
    /// bar is down: kept by the bar's cache, which the handler holds while
    /// the bar is up and carries through its edits (``findCache``).
    func findMatches(for request: FindRequest?) -> FindMatchSet? {
        findCache = request?.cache
        guard let request else { return nil }
        return request.cache.matches(of: request.query, options: request.options, in: layout().storage)
    }

    /// Changes the find bar's matches with `change`, the editor's own hold on
    /// them let go first, so they are changed in place rather than copied; and
    /// takes them again, of `layout`'s text.
    func changeFindMatches(in layout: EditorLayout, _ change: (FindMatchCache) -> Void) {
        guard let findCache else { return }
        marks.letGoOfFindMatches()
        change(findCache)
        marks.note(find: findCache.current, in: layout)
    }

    /// The find bar's matches on `line`, as its columns, which its rows tint.
    func findColumns(ofLine line: Int) -> [Range<Int>] {
        guard marks.hasFindMatches else { return [] }
        return marks.marks(ofLine: line, in: layout()).find
    }

    // Decisions B-ATTRED-8.
    /// `styles`, `line`'s own with its highlighting, with the app's marks on
    /// the line drawn over them.
    func marked(_ styles: [EditorStyledRun], ofLine line: Int) -> [EditorStyledRun] {
        guard marks.hasMarks else { return styles }
        let runs = marks.marks(ofLine: line, in: layout()).runs
        return runs.isEmpty ? styles : EditorStyledRun.overlaying(runs, on: styles)
    }

    /// What the marks are carried through for `edit`, made from `before`,
    /// whose text must still be its own: `nil` where nothing is carried.
    func markEdit(_ edit: EditorLayout.Edit, from before: EditorLayout) -> (text: String, edit: EditorMarkEdit)? {
        guard !edit.isUnchanged, marks.carries(from: before) else { return nil }
        return (before.text, EditorMarkEdit(edit, from: before))
    }
}
