//  🖥️ TUI — A Terminal UI framework for Swift
//  HitTestRegion+CutText.swift
//
//  The regions a text that was cut to fit leaves where it is drawn, so that
//  the whole of it can be shown as a tooltip.
//
//  Created by Wade Tregaskis
//  License: MIT

extension HitTestRegion.HandlerID {
    /// What the high byte of a cut text's identifier says it is: the text
    /// itself (`0x40`), a view that finds its cut texts when asked (`0x41`),
    /// or the one the pointer is over (`0x42`). No other identifier has the
    /// bit under the geometry marker's and not the click shield's, but for
    /// the few constants counted down from the geometry marker's
    /// (``selectionInterior`` and those after it), whose high byte is `0x7F`.
    private static let cutTextBits: UInt64 = 0x40 << 56
    private static let cutTextSourceBits: UInt64 = 0x41 << 56
    private static let hoveredCutTextBits: UInt64 = 0x42 << 56
    private static let payloadMask: UInt64 = (1 << 56) - 1

    /// The identifier of a cut text's region: how its tooltip is shown,
    /// `settings`, which fits in 56 bits. It names no handler.
    package static func cutText(settings: UInt64) -> Self { Self(cutTextBits | settings & payloadMask) }

    /// The identifier of the region of a view that finds its cut texts when
    /// asked, `id` being its own.
    package static func cutTextSource(_ id: Self) -> Self { Self(cutTextSourceBits | id.raw & payloadMask) }

    /// The identifier the pointer's hover knows the cut text under it by:
    /// the same for a text wherever it is drawn, `hash` being the text's.
    package static func hoveredCutText(hash: Int) -> Self {
        Self(hoveredCutTextBits | UInt64(truncatingIfNeeded: hash) & payloadMask)
    }

    /// The `settings` of ``cutText(settings:)``.
    package var cutTextSettings: UInt64 { raw & Self.payloadMask }

    /// Whether this is a cut text's region, or a source of them.
    @usableFromInline package var isCutText: Bool { raw >> 57 == 0x20 }

    /// Whether this is a cut text's own region (``cutText(settings:)``).
    @usableFromInline package var isWrittenCutText: Bool { raw >> 56 == 0x40 }

    /// Whether this is the cut text the pointer is over
    /// (``hoveredCutText(hash:)``).
    package var isHoveredCutText: Bool { raw >> 56 == 0x42 }
}

extension HitTestRegion {
    /// A region over a text that was cut to fit, `text` being the whole of it.
    package static func cutText(_ text: String, width: Int, height: Int, settings: UInt64) -> Self {
        Self(
            offsetX: 0, offsetY: 0, width: width, height: height, handlerID: .cutText(settings: settings),
            focusID: text)
    }

    /// Whether this is a cut text's region, or a source of them: what shows a
    /// tooltip, and takes no event of its own.
    package var isCutText: Bool { handlerID.isCutText }

    /// The whole of the cut text this region is over; `nil` for any other.
    package var cutText: String? { handlerID.isWrittenCutText ? name : nil }
}

extension FrameBuffer {
    /// Takes from this buffer's cut texts the cells where `covered` answers
    /// `true`: something is drawn over them there, so the pointer is on that
    /// and not on the text.
    ///
    /// - Parameters:
    ///   - columns: The columns that may be covered.
    ///   - rows: The rows that may be covered.
    ///   - covered: Whether the cell at a row and a column is.
    package mutating func cutTexts(
        coveredIn columns: Range<Int>, rows: Range<Int>, where covered: (Int, Int) -> Bool
    ) {
        guard
            hitTestRegions.contains(where: {
                $0.isCutText && $0.offsetX < columns.upperBound && $0.offsetX + $0.width > columns.lowerBound
                    && $0.offsetY < rows.upperBound && $0.offsetY + $0.height > rows.lowerBound
            })
        else { return }
        hitTestRegions = hitTestRegions.flatMap { region -> [HitTestRegion] in
            guard region.isCutText else { return [region] }
            return Self.rectangles(
                columns: region.offsetX..<(region.offsetX + region.width),
                rows: region.offsetY..<(region.offsetY + region.height),
                where: { !(rows.contains($0) && columns.contains($1) && covered($0, $1)) }
            ).compactMap {
                region.clipped(toColumns: $0.x..<($0.x + $0.width), rows: $0.y..<($0.y + $0.height))
            }
        }
    }
}
