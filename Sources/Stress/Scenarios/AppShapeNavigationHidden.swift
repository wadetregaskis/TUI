//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeNavigationHidden.swift
//
//  A notes app's navigation stack with a note open: the list of notes is the
//  stack's root, drawn off-screen under the editor every frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// NAV-HIDDEN.
/// Two hundred notes in a lazy stack, each a `NavigationLink` to its editor,
/// with one note pushed and typed into: every tick writes the open note's
/// text, which the list reads, as typing in a notes app writes the note the
/// list shows (`session/notes`).
///
/// The stack draws its root while a screen is pushed (`_NavigationStackCore`),
/// so what a keystroke costs the hidden list is in every frame here. With
/// `pushed` false the list is on top and the same writes reach it on screen:
/// the pair prices drawing the root where nobody sees it.
struct NavigationHiddenApp: View {
    /// A note: its title on its row, its text in its editor.
    struct Note: Identifiable, Equatable {
        let id: Int
        let title: String
        var text: String
    }

    let notes: [Note]
    var pushed = true

    /// The note open, and typed into.
    static let typedID = 7

    init(count: Int, seed: UInt64, pushed: Bool = true) {
        notes = (0..<count).map { index in
            let h = mix(seed, index)
            return Note(id: index, title: Synth.sentence(h, words: 2 + Int(h % 4)), text: Synth.sentence(h >> 8, words: 12))
        }
        self.pushed = pushed
    }

    var body: some View {
        NavigationStack(path: .constant(pushed ? [Self.typedID] : [Int]())) {
            NavigationHiddenList(notes: notes)
                .navigationDestination(for: Int.self) { id in
                    NavigationHiddenEditor(note: notes[id])
                }
        }
    }

    /// `note` as typed into by `tick`: the open note's text grows by a word a
    /// tick, the others are as written.
    static func typed(_ note: Note, tick: Int) -> Note {
        guard note.id == typedID else { return note }
        var typed = note
        typed.text += " typing \(tick % 1_000)"
        return typed
    }
}

/// The root: a count over the notes, each a link to its editor.
private struct NavigationHiddenList: View {
    let notes: [NavigationHiddenApp.Note]

    @Environment(StressClock.self) private var clock

    var body: some View {
        let tick = clock.tick
        let shown = notes.map { NavigationHiddenApp.typed($0, tick: tick) }
        let title = "Notes"
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(shown.count) notes")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { note in
                        NavigationLink(value: note.id) { NavigationHiddenRow(note: note) }
                    }
                }
            }
        }
        .navigationTitle(title)
    }
}

/// A note's title, and its number at the trailing edge.
private struct NavigationHiddenRow: View {
    let note: NavigationHiddenApp.Note

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: note.title)
            Spacer()
            Text(verbatim: "#\(note.id)").foregroundStyle(Color.gray)
        }
    }
}

// Every field compared, as the synthesized `==` does, so Option C can re-check
// a row after the list's body runs again. Isolated, as the view is.
extension NavigationHiddenRow: @MainActor Equatable {}

/// The open note: its title over an editor of its text, which moves with the
/// tick as the list's row of it does.
private struct NavigationHiddenEditor: View {
    let note: NavigationHiddenApp.Note

    @Environment(StressClock.self) private var clock

    var body: some View {
        let typed = NavigationHiddenApp.typed(note, tick: clock.tick)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(typed.title)  #\(typed.id)").bold()
            TextEditor(text: .constant(typed.text))
        }
        .navigationTitle(typed.title)
    }
}
