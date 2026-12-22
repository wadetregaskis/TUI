//  🖥️ TUI — A Terminal UI framework for Swift
//  FindOptionsRow.swift
//
//  The find bar's row of options.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIPickers

// Decisions B81: the options as a row of their own.
/// The options macOS's find bar has in the menu under its magnifier: whether
/// case matters, and where in a word a match may stand — here a row of their
/// own: a toggle, and the four placements side by side as a segmented picker
/// where the row has room for them, else a button that steps through them. Not
/// a `Menu`, which lives in a module a text editor does not depend on.
///
/// `Equatable` by the options it shows, and each of its two shapes so too, so
/// that `.equatable()` keeps their sizes from frame to frame: the row was
/// measured in both shapes for every key typed into the document, which
/// changes none of it. It holds the options' value, and functions for the live
/// ones, not a `Binding`: a view that holds one cannot be told unchanged once
/// the app writes the text.
struct _FindOptionsRow: View, Equatable {
    /// The options shown.
    let options: FindOptions
    /// What the toggle says.
    let ignoreCase: String
    /// The options as they stand, which a key pressed before the next frame
    /// may have changed.
    let read: () -> FindOptions
    let write: (FindOptions) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.options == rhs.options && lhs.ignoreCase == rhs.ignoreCase
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Shape(row: self, isWide: true).equatable()
            Shape(row: self, isWide: false).equatable()
        }
    }

    /// The toggle, and the placements beside it, side by side or behind a
    /// button.
    private struct Shape: View, Equatable {
        let row: _FindOptionsRow
        let isWide: Bool

        private var live: Binding<FindOptions> { Binding(get: row.read, set: row.write) }

        var body: some View {
            HStack(spacing: 1) {
                Toggle(row.ignoreCase, isOn: live.ignoresCase)
                if isWide {
                    // No label: the segments say what the control is.
                    Picker("", selection: live.placement) {
                        ForEach(FindOptions.Placement.allCases, id: \.self) { placement in
                            Text(localized: Self.key(placement)).tag(placement)
                        }
                    }
                    .pickerStyle(.segmented)
                } else {
                    Button(localized: Self.key(row.options.placement)) {
                        let all = FindOptions.Placement.allCases
                        let index = all.firstIndex(of: live.wrappedValue.placement) ?? 0
                        live.wrappedValue.placement = all[(index + 1) % all.count]
                    }
                }
            }
        }

        /// The words a placement is named by.
        private static func key(_ placement: FindOptions.Placement) -> LocalizationKey.Label {
            switch placement {
            case .contains: .findContains
            case .startsWith: .findStartsWith
            case .fullWord: .findFullWord
            case .endsWith: .findEndsWith
            }
        }
    }
}
