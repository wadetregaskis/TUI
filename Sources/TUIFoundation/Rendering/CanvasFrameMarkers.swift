//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasFrameMarkers.swift
//
//  Where a canvas is, and how tall its units are: two geometry markers at its
//  corners, read by the gesture and hover modifiers around it, which report a
//  location on the canvas in the units it draws in.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension HitTestRegion.HandlerID {
    /// The bits every canvas's corner marker has, half of its units in the 32
    /// below them. Bit 62 is set in no other id: the mint counts up from the
    /// geometry bit, and the fixed ids and the glass markers stop at bit 61.
    private static let canvasFrameBits: UInt64 = geometryMarkerBit | 1 << 62

    /// What tells a canvas's end marker from its start.
    private static let canvasFrameEndBit: UInt64 = 1 << 32

    /// The marker a canvas puts at its top-left cell, paired with the one
    /// ``canvasFrameEnd(unitsPerRow:)`` makes one cell past its bottom-right.
    ///
    /// Made from what the canvas drew with rather than minted, as a picture's
    /// corners are fixed (``pictureTopLeft``), so a canvas served from a memo
    /// needs nothing filed again. Between them the two carry how many of the
    /// canvas's units a row is (``EnvironmentValues/imageCellAspect`` where it
    /// drew), which a modifier around it would otherwise have to guess: this
    /// one the upper half of the `Double`'s bits, and the end one the lower.
    /// Whole, so that a location in those units is the one an app works out
    /// from the aspect it reads: rounded to a `Float`, a row times it fell
    /// short of the row's edge.
    package static func canvasFrameStart(unitsPerRow: Double) -> Self {
        Self(canvasFrameBits | unitsPerRow.bitPattern >> 32)
    }

    /// The marker one cell past a canvas's bottom-right
    /// (``canvasFrameStart(unitsPerRow:)``).
    package static func canvasFrameEnd(unitsPerRow: Double) -> Self {
        Self(canvasFrameBits | canvasFrameEndBit | unitsPerRow.bitPattern & 0xFFFF_FFFF)
    }

    /// How many units a row is, where this is a canvas's start marker and
    /// `end` its end marker (``canvasFrameStart(unitsPerRow:)``).
    package func canvasUnitsPerRow(endingAt end: Self) -> Double? {
        guard raw & ~0xFFFF_FFFF == Self.canvasFrameBits,
            end.raw & ~0xFFFF_FFFF == Self.canvasFrameBits | Self.canvasFrameEndBit
        else { return nil }
        return Double(bitPattern: raw << 32 | end.raw & 0xFFFF_FFFF)
    }
}

extension HitTestRegion {
    /// A canvas's two corner markers, for a canvas `width` × `height` cells at
    /// the carrying buffer's origin, drawn `unitsPerRow` of its units to a row:
    /// zero-area regions, so no pointer lands on them (``geometryMarker(_:)``),
    /// appended together so that order pairs them wherever the buffer is
    /// carried.
    package static func canvasFrameCorners(width: Int, height: Int, unitsPerRow: Double) -> [Self] {
        [
            Self(offsetX: 0, offsetY: 0, width: 0, height: 0, handlerID: .canvasFrameStart(unitsPerRow: unitsPerRow)),
            Self(
                offsetX: width, offsetY: height, width: 0, height: 0,
                handlerID: .canvasFrameEnd(unitsPerRow: unitsPerRow)),
        ]
    }
}

extension FrameBuffer {
    /// How many of a canvas's units one row is, where a canvas's frame is this
    /// buffer's whole frame: the view this buffer draws is then the canvas, and
    /// its own coordinates are the canvas's. `nil` where no canvas fills it.
    ///
    /// Only a canvas whose frame is this buffer's, as only such a content shape
    /// counts (``contentShapeRuns(_:)``): one beside other views, or inside a
    /// padding or a border, is a part of this view, which is measured in cells.
    package var canvasUnitsPerRow: Double? {
        let regions = hitTestRegions
        for index in regions.indices.dropLast() {
            let (start, end) = (regions[index], regions[index + 1])
            guard start.offsetX == 0, start.offsetY == 0, end.offsetX == width, end.offsetY == height,
                let units = start.handlerID.canvasUnitsPerRow(endingAt: end.handlerID)
            else { continue }
            return units
        }
        return nil
    }
}
