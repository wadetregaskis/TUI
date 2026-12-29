//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+CursorRows.swift
//
//  A pulled control's cursor row, marked where the band of the control that is
//  drawn leaves it out (`FrameBuffer.markPulledControl`), kept through a cut of
//  the band's own cells: it says where a scroll view has to go.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FrameBuffer {
    /// Takes out the regions that mark the cursor row of a control drawn as a
    /// band of itself, where some of the row is past this buffer's lines: each
    /// a row with the handler and the focus identifier of a taller region, the
    /// control's, which says that there is more of it (`revealOutsetTop`).
    mutating func takeCursorRowsPastTheLines() -> [HitTestRegion] {
        let height = self.height
        func isPast(_ region: HitTestRegion) -> Bool {
            (region.offsetY < 0 || region.offsetY + region.height > height)
                && region.focusID != nil && !region.isGeometryMarker
        }
        guard hitTestRegions.contains(where: isPast) else { return [] }
        let rows = hitTestRegions.filter { row in
            isPast(row)
                && hitTestRegions.contains {
                    $0.handlerID == row.handlerID && $0.focusID == row.focusID && $0.height > row.height
                        && $0.revealOutsetTop + $0.revealOutsetBottom > 0
                }
        }
        if !rows.isEmpty { hitTestRegions.removeAll(where: rows.contains) }
        return rows
    }
}

extension HitTestRegion {
    /// This region cut to the first `width` columns and left whole down, or
    /// `nil` where it is in none of them.
    func cutAcross(toWidth width: Int) -> Self? {
        clipped(toColumns: 0..<max(0, width), rows: offsetY..<(offsetY + height))
    }
}
