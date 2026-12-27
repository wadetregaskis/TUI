//  🖥️ TUI — A Terminal UI framework for Swift
//  WrappedLines.swift
//
//  A document's lines laid out at one width as each is asked for: what
//  `WrappedRows` reads a line's rows and its characters' cells from, so a
//  frame lays out the lines it draws and not the document.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Each line of a document laid out at one width (``SoftWrapLayout``), made
/// the first time it is asked for and kept while frames ask for it: a layout
/// no frame has asked for since the one before is let go of at the end of a
/// frame (``endFrame()``), so what is kept is the lines on screen and the
/// caret's, not every line a scroll has passed.
///
/// A copy shares the layouts made so far with the value it was copied from,
/// as both are of the same lines; an edit (``replace(_:with:of:)``) gives the
/// value it changes layouts of its own.
struct WrappedLines: RandomAccessCollection {
    typealias Indices = Range<Int>

    /// The lines laid out.
    private(set) var source: EditorLines

    /// The cells a row may draw on, and how far a tab reaches.
    let width: Int
    let tabWidth: TabWidth

    /// The layouts made so far, by line.
    private var made: MadeLayouts

    /// The lines `source`, none laid out yet.
    init(source: EditorLines, width: Int, tabWidth: TabWidth) {
        self.source = source
        self.width = width
        self.tabWidth = tabWidth
        made = MadeLayouts()
    }

    var startIndex: Int { 0 }
    var endIndex: Int { source.count }

    /// The layout already made for `line`, or `nil` if `line` has not been laid out.
    func existingLayout(at line: Int) -> SoftWrapLayout? {
        made.layouts[line]?.layout
    }

    /// Line `line` laid out: made now if no one asked for it before.
    subscript(line: Int) -> SoftWrapLayout {
        if let kept = made.layouts[line] {
            if kept.frame != made.frame { made.layouts[line]?.frame = made.frame }
            return kept.layout
        }
        let layout = SoftWrapLayout(source[line], width: width, tabWidth: tabWidth)
        made.layouts[line] = (layout, made.frame)
        return layout
    }

    /// Ends a drawn frame: lets go of the layouts no frame has asked for
    /// since the one before this, and stamps what is asked from now on as
    /// the next frame's.
    func endFrame() {
        let frame = made.frame
        if made.layouts.contains(where: { frame &- $0.value.frame > 1 }) {
            made.layouts = made.layouts.filter { frame &- $0.value.frame <= 1 }
        }
        made.frame &+= 1
    }

    /// Lets go of the lines (``WrappedRows/releaseLines()``): none, until
    /// ``replace(_:with:of:)`` hands it those an edit leaves.
    mutating func releaseSource() {
        source = .empty
    }

    /// How many lines are laid out: for a test, which asks that a frame
    /// laid out only the lines it needed.
    var madeCount: Int { made.layouts.count }

    /// The lines `replaced` given way to `count` lines of `newLines`, whose
    /// layouts are `layouts` (none, where they are not made yet): the layouts
    /// made of the lines before them kept, those of the lines after them
    /// moved by as many lines as the edit adds or takes away, in layouts of
    /// this value's own.
    mutating func replace(
        _ replaced: Range<Int>, with layouts: [SoftWrapLayout], count: Int, of newLines: EditorLines
    ) {
        let shift = count - replaced.count
        var kept: [Int: (layout: SoftWrapLayout, frame: UInt)] = [:]
        kept.reserveCapacity(made.layouts.count + layouts.count)
        for (line, layout) in made.layouts {
            if line < replaced.lowerBound {
                kept[line] = layout
            } else if line >= replaced.upperBound {
                kept[line + shift] = layout
            }
        }
        for (offset, layout) in layouts.enumerated() { kept[replaced.lowerBound + offset] = (layout, made.frame) }
        made = MadeLayouts(kept, frame: made.frame)
        source = newLines
    }
}

extension WrappedLines: Equatable {
    /// Whether the two are the same lines laid out the same: each line laid
    /// out, for a test, which compares an edit's rows with a fresh wrapping's.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.elementsEqual(rhs)
    }
}

/// The layouts a ``WrappedLines`` has made, by line: a reference, so a
/// layout made through one copy is there for the others.
private final class MadeLayouts {
    /// Each layout, with the frame that last asked for it.
    var layouts: [Int: (layout: SoftWrapLayout, frame: UInt)]

    /// The frame what is asked for now is stamped with.
    var frame: UInt

    init(_ layouts: [Int: (layout: SoftWrapLayout, frame: UInt)] = [:], frame: UInt = 0) {
        self.layouts = layouts
        self.frame = frame
    }
}
