//  🖥️ TUI — A Terminal UI framework for Swift
//  HitTargets.swift
//
//  A buffer's hit-test TARGETS: its regions less the text frames each `Text`
//  files for the screen selection (`HitTestRegion.HandlerID.textFrame`), the
//  click shields and passages of layers drawn over controls
//  (`HitTestRegion.HandlerID.clickShield(over:)`, `.clickPassage`) and the
//  marks a box or a table's header leaves for a split view's divider
//  (`.boxColumnMark`, `.boxRowMark`, `.headerRowMark`) and the cells a sheet
//  or an alert covers (`.presentedSurface`), which ride in the same array but
//  take no event. What a suite asking where clicks land counts.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

@testable import TUICore

extension FrameBuffer {
    /// The hit-test regions an event can land on: every region but the text
    /// frames, the click shields, the click passages, the divider's edge
    /// marks and a presented surface's cells.
    package var hitTargets: [HitTestRegion] {
        hitTestRegions.filter {
            !$0.isTextFrame && !$0.isClickShield && !$0.isClickPassage && !$0.isDividerEdgeMark
                && $0.handlerID != .presentedSurface
        }
    }
}

#endif
