//  🖥️ TUI — A Terminal UI framework for Swift
//  CellSGRState.swift
//
//  Reading back what a drawn line says about one cell: the SGR state in force
//  where a word starts, and the background a colour paints, spelled the way that
//  state spells it. Shared by the suites that ask what a cursor row or a
//  highlighted menu row is filled with across frames.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling

/// Each visible cell of `line` paired with the ``SGRState`` in force on it.
func sgrCells(_ line: String) -> [(character: Character, state: SGRState)] {
    var state = SGRState()
    var result: [(character: Character, state: SGRState)] = []
    for segment in line.ansiSegments() {
        switch segment {
        case .ansi(let sequence, true): state.apply(sequence)
        case .ansi: continue
        case .visible(let character): result.append((character, state))
        }
    }
    return result
}

/// The ``SGRState`` a cell rendered with `style` carries.
func sgrState(for style: TextStyle) -> SGRState {
    var state = SGRState()
    if let sequence = ANSIRenderer.styleSequence(for: style) { state.apply(sequence) }
    return state
}

/// The SGR state in force on the first cell of `word`, on the first of `lines`
/// that shows it, or `nil` where none does.
func sgrState(of word: String, in lines: [String]) -> SGRState? {
    guard let line = lines.first(where: { $0.stripped.contains(word) }),
        let range = line.stripped.range(of: word)
    else { return nil }
    let target = line.stripped.distance(from: line.stripped.startIndex, to: range.lowerBound)
    let cells = sgrCells(line)
    return cells.indices.contains(target) ? cells[target].state : nil
}

/// The background `color` paints under the palette of a render that sets none,
/// as a cell's SGR state spells it — see ``asDrawn(_:in:)``.
func renderedBackground(of color: Color) -> String {
    var state = SGRState()
    state.apply(ANSIRenderer.backgroundCode(for: asDrawn(color).opaqueSpelling))
    return state.renderedBackground
}

#endif
