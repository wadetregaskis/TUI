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
    /// The marker a canvas puts at its top-left cell, paired with the one
    /// ``canvasFrameEnd(unitsPerRow:)`` makes one cell past its bottom-right.
    ///
    /// Fixed rather than minted, as a picture's corners are
    /// (``pictureTopLeft``), so a canvas served from a memo needs nothing filed
    /// again. In the geometry bit's range, below the focus frame's, which the
    /// marker mint — counting up from the bit — never reaches.
    package static let canvasFrameStart = Self(geometryMarkerBit | 0x3FFF_FFFF_FFFF_FFF0)

    /// The bits every canvas's end marker has, its units in the 32 below them.
    /// Bit 62 is set in no other id: the mint counts up from the geometry bit,
    /// and the fixed ids and the glass markers stop at bit 61.
    private static let canvasFrameEndBits: UInt64 = geometryMarkerBit | 1 << 62

    /// The marker one cell past a canvas's bottom-right, carrying how many of
    /// the canvas's units a row is (``EnvironmentValues/imageCellAspect`` where
    /// it drew), as a `Float`'s bits: what the canvas drew with, read where
    /// a modifier around it would otherwise have to guess.
    package static func canvasFrameEnd(unitsPerRow: Double) -> Self {
        // A UInt32 widened: it cannot trap, but the ratchet reads any `UInt64(` over a `Float(` as one that could.
        Self(canvasFrameEndBits | UInt64(truncatingIfNeeded: Float(unitsPerRow).bitPattern))
    }

    /// How many units a row is, where this is a canvas's end marker
    /// (``canvasFrameEnd(unitsPerRow:)``).
    package var canvasUnitsPerRow: Double? {
        guard raw & ~0xFFFF_FFFF == Self.canvasFrameEndBits else { return nil }
        return Double(Float(bitPattern: UInt32(truncatingIfNeeded: raw)))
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
            Self(offsetX: 0, offsetY: 0, width: 0, height: 0, handlerID: .canvasFrameStart),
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
            guard start.handlerID == .canvasFrameStart, start.offsetX == 0, start.offsetY == 0,
                end.offsetX == width, end.offsetY == height, let units = end.handlerID.canvasUnitsPerRow
            else { continue }
            return units
        }
        return nil
    }
}
