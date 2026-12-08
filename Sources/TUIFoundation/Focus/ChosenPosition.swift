//  🖥️ TUI — A Terminal UI framework for Swift
//  ChosenPosition.swift
//
//  A resize is reversible (owner, 2026-12-01, RESIZE-SCROLL a): shrink the
//  terminal, or grow it, and go back, and everything is where it was. What
//  makes that work is keeping the position the person CHOSE apart from the one
//  a size FORCED: a frame is drawn with the forced one, and the chosen one
//  comes back when there is room for it. An action at the small size — a
//  scroll, an arrow, a click, a move — chooses again. `Documentation/Layout and
//  scrolling/Scroll anchoring.md` §6 states the principle and its exceptions.
//
//  Created by Wade Tregaskis
//  License: MIT

// See Documentation/Layout and scrolling/Scroll anchoring.md §6.
/// The position the person chose, kept apart from the one a size forced on it.
///
/// A view keeps one of these beside its position and asks it twice a frame,
/// on the render pass only: ``position(at:from:)`` before the frame's clamps
/// and reveals run, which hands back the position to lay the frame out from,
/// and ``settle(_:)`` once they have, with where they left it.
///
/// While nothing forces anything it holds nothing and changes nothing. A
/// frame laid out at a new size starts from the chosen position, so the
/// clamps and reveals that follow move it only as far as that size forces;
/// one that forces nothing — there is room again — leaves the chosen position
/// standing, and it is let go. A position that differs from the one the last
/// frame forced was moved by somebody since — a key, the wheel, a click, the
/// app — and is the chosen one from then on.
///
/// `Position` holds what the view lays itself out from, and whatever else
/// counts as the person acting: a `List` puts its cursor row in too, so an
/// arrow that moved the cursor without scrolling still chooses again. Compared
/// whole, never in parts.
package struct ChosenPosition<Position: Equatable, Size: Equatable> {
    /// The position the person last chose, while a size forces another;
    /// `nil` while nothing does.
    package private(set) var chosen: Position?

    /// Where the last frame's clamps and reveals left the position while
    /// ``chosen`` is held: anything else at the next frame's start was moved
    /// there by somebody.
    private var forced: Position?

    /// The size the last frame was laid out at; `nil` before the first.
    private var size: Size?

    /// Whether the frame ``position(at:from:)`` last started is laid out at
    /// another size than the one before it.
    package private(set) var isResized = false

    package init() {}

    /// The position a frame laid out at `size` starts from: `current`, unless
    /// the size changed while a size forced the position, when it is the
    /// position the person chose.
    ///
    /// - Parameters:
    ///   - size: What the view is laid out in this frame.
    ///   - current: The position as it stands.
    package mutating func position(at size: Size, from current: Position) -> Position {
        let resized = self.size.map { $0 != size } ?? false
        (self.size, isResized) = (size, resized)
        // Moved since the last frame forced it: chosen again, by whoever moved it.
        if chosen != nil, current != forced { (chosen, forced) = (nil, nil) }
        guard resized else { return current }
        if let chosen { return chosen }
        chosen = current
        return current
    }

    /// Records where this frame's clamps and reveals left the position.
    ///
    /// Back at the chosen position, nothing is forced any more and it is let
    /// go; elsewhere, the frame forced `position`, and the chosen one waits.
    /// While what the size moved is `stillSettling` — a focus handed back at
    /// the end of the resize's own pass, revealed on the next — it is held
    /// all the same: a reveal a frame late is forced, not chosen.
    package mutating func settle(_ position: Position, stillSettling: Bool = false) {
        guard let chosen else { return }
        if position == chosen, !stillSettling { (self.chosen, forced) = (nil, nil) } else { forced = position }
    }

    /// Moves the chosen position as `move` moves it, while one is held: what
    /// moved the content under the forced position — rows inserted above it,
    /// which a list's hold follows — moved the content under the chosen one
    /// too.
    package mutating func moveChosen(_ move: (inout Position) -> Void) {
        guard chosen != nil else { return }
        move(&chosen!)
    }

    /// Lets the chosen position go: whatever stands now is what the person
    /// chose. For a move the view knows to be the person's, or the app's,
    /// made where the next frame's start would not see it.
    package mutating func forget() { (chosen, forced) = (nil, nil) }
}

extension ChosenPosition: Sendable where Position: Sendable, Size: Sendable {}

/// What a window of rows with a highlighted row — a pop-up menu — lays a frame
/// out from, and what tells that the person moved it: the first row shown, and
/// the highlight, which the arrows move without scrolling.
package struct HighlightedRowsChoice: Equatable, Sendable {
    package var offset: Int
    package var highlighted: Int?

    package init(offset: Int, highlighted: Int?) {
        self.offset = offset
        self.highlighted = highlighted
    }
}
