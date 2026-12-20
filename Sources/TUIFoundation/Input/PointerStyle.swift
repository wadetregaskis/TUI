//  🖥️ TUI — A Terminal UI framework for Swift
//  PointerStyle.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUITerminalHost

// Terminal compatibility survey, "Pointer shapes (OSC 22)".
/// The shape the mouse pointer takes while it is over a view — SwiftUI's
/// `PointerStyle`.
///
/// Give a view one with ``View/pointerStyle(_:)``.
///
/// ## Where the pointer changes
///
/// A terminal draws the mouse pointer, and only some let an app choose its
/// shape: by name, with OSC 22, and not in the same names. TUI speaks to
/// the ones that document it — Ghostty from 1.0.0, kitty and foot in CSS's
/// names; iTerm2 from 3.5.0 and xterm in X11's — and leaves every other
/// terminal alone, where a style changes nothing. Read
/// ``EnvironmentValues/terminalCapabilities``' ``TerminalCapabilities/Feature/pointerShapes`` to tell which
/// is the case.
///
/// A style a terminal has no name for — a closed hand on iTerm2, say — shows
/// that terminal's own pointer. SwiftUI's `image(_:hotSpot:)` is not available: no
/// terminal takes a picture for its pointer. Nor is `pointerVisibility(_:)`: no
/// terminal lets an app hide the pointer, so a game the pointer steers shows
/// ``rectSelection``, the crosshair, instead.
public struct PointerStyle: Hashable, Sendable {
    /// What the style asks the terminal for.
    package let shape: PointerShape

    package init(shape: PointerShape) {
        self.shape = shape
    }

    /// The terminal's ordinary pointer: the arrow.
    ///
    /// Set it explicitly to override another style further out.
    public static let `default` = Self(shape: .arrow)

    /// The I-beam, for text that runs across the screen and can be selected
    /// or typed into.
    public static let horizontalText = Self(shape: .text)

    /// The I-beam turned on its side, for text that runs down the screen.
    public static let verticalText = Self(shape: .verticalText)

    /// A pointing hand, for something a click opens: a web address, a file,
    /// another page.
    public static let link = Self(shape: .link)

    /// An open hand, saying the content under it can be dragged around inside
    /// its frame — a large picture, a map.
    public static let grabIdle = Self(shape: .grab)

    /// A closed hand, while such a drag is under way.
    public static let grabActive = Self(shape: .grabbing)

    /// A crosshair, for picking out a rectangle exactly: part of a picture,
    /// a block of cells.
    public static let rectSelection = Self(shape: .crosshair)

    /// A magnifying glass with a plus, where a click would enlarge the
    /// content.
    public static let zoomIn = Self(shape: .zoomIn)

    /// A magnifying glass with a minus, where a click would shrink the
    /// content.
    public static let zoomOut = Self(shape: .zoomOut)

    /// A left-and-right arrow, for a column edge or a vertical divider that
    /// may be dragged either way.
    public static let columnResize = Self(shape: .columnResize)

    /// An up-and-down arrow, for a row edge or a horizontal divider that may
    /// be dragged either way.
    public static let rowResize = Self(shape: .rowResize)

    /// An arrow for a column edge or vertical divider, pointing only the ways
    /// it may be dragged.
    ///
    /// - Parameter directions: Which ways, leading or trailing, the column may
    ///   be dragged. Both, or none, is `.columnResize`.
    /// - Returns: The arrow for those directions.
    public static func columnResize(directions: HorizontalDirection.Set) -> Self {
        switch directions {
        case .leading: Self(shape: .columnResizeLeft)
        case .trailing: Self(shape: .columnResizeRight)
        default: columnResize
        }
    }

    /// An arrow for a row edge or horizontal divider, pointing only the ways
    /// it may be dragged.
    ///
    /// - Parameter directions: Which ways, up or down, the row may be dragged.
    ///   Both, or none, is `.rowResize`.
    /// - Returns: The arrow for those directions.
    public static func rowResize(directions: VerticalDirection.Set) -> Self {
        switch directions {
        case .up: Self(shape: .rowResizeUp)
        case .down: Self(shape: .rowResizeDown)
        default: rowResize
        }
    }

    /// An arrow for dragging one edge or corner of a rectangular frame.
    ///
    /// An arrow pointing away from the frame where it may only grow, toward it
    /// where it may only shrink, and both ways where it may do either.
    ///
    /// - Parameters:
    ///   - position: The edge or corner being dragged.
    ///   - directions: Whether the drag may grow the frame, shrink it, or both.
    /// - Returns: The arrow for that edge or corner and those directions.
    public static func frameResize(
        position: FrameResizePosition, directions: FrameResizeDirection.Set = .all
    ) -> Self {
        let outward = position.outwardShape
        switch directions {
        case .outward: return Self(shape: outward)
        case .inward: return Self(shape: position.opposite.outwardShape)
        default: return Self(shape: position.bothWaysShape)
        }
    }
}

// MARK: - A frame's compass

extension FrameResizePosition {
    /// The arrow pointing out of the frame at this position.
    fileprivate var outwardShape: PointerShape {
        switch self {
        case .top: .resizeNorth
        case .bottom: .resizeSouth
        case .leading: .resizeWest
        case .trailing: .resizeEast
        case .topLeading: .resizeNorthWest
        case .topTrailing: .resizeNorthEast
        case .bottomLeading: .resizeSouthWest
        case .bottomTrailing: .resizeSouthEast
        }
    }

    /// The arrow pointing both ways through this position.
    fileprivate var bothWaysShape: PointerShape {
        switch self {
        case .top, .bottom: .resizeNorthSouth
        case .leading, .trailing: .resizeEastWest
        case .topLeading, .bottomTrailing: .resizeNorthWestSouthEast
        case .topTrailing, .bottomLeading: .resizeNorthEastSouthWest
        }
    }

    /// The position across the frame from this one, whose outward arrow is
    /// this one's inward.
    fileprivate var opposite: Self {
        switch self {
        case .top: .bottom
        case .bottom: .top
        case .leading: .trailing
        case .trailing: .leading
        case .topLeading: .bottomTrailing
        case .topTrailing: .bottomLeading
        case .bottomLeading: .topTrailing
        case .bottomTrailing: .topLeading
        }
    }
}
