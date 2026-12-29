//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollView+KeptPosition.swift
//
//  A scroll view that comes and goes with the size: an inline menu scrolls
//  inside its border only while it is short of room for its rows, and drops
//  the scroller, and everything it kept, when it is given them
//  (`MenuColumn.render`). What the person chose of its position is kept above
//  it, by the view that owns it, and handed to the scroller made afresh when
//  the room goes again, so a resize through a size with room for every row
//  comes back where the person left it (`Documentation/Layout and
//  scrolling/Scroll anchoring.md` §6).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The position of a scroll view that a size can drop and make afresh, kept by
/// the view around it, which a size does not drop: what the scroll view left
/// on its last frame, handed to the next scroll view made in its place.
///
/// Kept at the owner's own identity, never below it, so a render served from
/// the cache and one drawn afresh keep it alike: the owner is drawn, or served
/// whole, either way. A scroll view writes it as each frame it draws ends, and
/// reads it once, as it is made.
final class ScrollPositionKeeper {
    /// What a scroll view left as its last frame ended (`ScrollViewHandler`'s
    /// position and what its resize memory makes of it), with the focus's
    /// moves as they stood: a move of the focus or a key taken since, while no
    /// scroll view was there, chose again, and nothing is handed on.
    struct Record {
        var offset: Int
        var horizontalOffset: Int
        var contentHeight: Int
        var lastContentWidth: Int?
        var chosenPosition: ChosenPosition<ScrollViewChoice, CellSize>
        var chosenExtent: ScrollViewChoiceExtent?
        var focusChoice: UInt64
        var interaction: UInt64
    }

    private(set) var record: Record?

    init() {}

    /// Keeps where `handler` stands as its frame ends.
    func keep(_ handler: ScrollViewHandler, focusManager: FocusManager?) {
        record = Record(
            offset: handler.scrollOffset, horizontalOffset: handler.horizontal.scrollOffset,
            contentHeight: handler.contentHeight, lastContentWidth: handler.lastContentWidth,
            chosenPosition: handler.chosenPosition, chosenExtent: handler.chosenExtent,
            focusChoice: focusManager?.focusChoiceGeneration ?? 0,
            interaction: focusManager?.focusedInteractionGeneration ?? 0)
    }

    /// Gives a scroll view made afresh the position the last one left, as if
    /// it had stood there all along, unless the focus moved or took a key
    /// since: the person chose again, and a new scroll view starts as any
    /// does.
    func hand(to handler: ScrollViewHandler, focusManager: FocusManager?) {
        guard let record,
            record.focusChoice == focusManager?.focusChoiceGeneration ?? 0,
            record.interaction == focusManager?.focusedInteractionGeneration ?? 0
        else { return }
        handler.scrollOffset = record.offset
        handler.horizontal.scrollOffset = record.horizontalOffset
        handler.contentHeight = record.contentHeight
        handler.lastContentWidth = record.lastContentWidth
        handler.chosenPosition = record.chosenPosition
        handler.chosenExtent = record.chosenExtent
    }
}

extension ScrollView {
    // Scroll anchoring.md §6.
    /// This scroll view, keeping its position in `keeper` as each frame it
    /// draws ends, and starting from what `keeper` holds when it is made: for
    /// a scroller its owner drops at one size and makes afresh at another — an
    /// inline menu's, which is there only while the menu is short of room
    /// (``ScrollPositionKeeper``).
    func keepingPosition(in keeper: ScrollPositionKeeper?) -> ScrollView<Content> {
        var copy = self
        copy.positionKeeper = keeper
        return copy
    }
}

extension _ScrollViewCore {
    /// A handler for this view's first frame, starting where the scroll view
    /// it stands in place of left off (``positionKeeper``).
    func newHandler(persistedFocusID: String, context: RenderContext) -> ScrollViewHandler {
        let handler = ScrollViewHandler(
            focusID: persistedFocusID, canBeFocused: isFocusStop && !isDisabled(in: context))
        positionKeeper?.hand(to: handler, focusManager: context.environment.focusManager)
        return handler
    }
}
