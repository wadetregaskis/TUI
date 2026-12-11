//  🖥️ TUI — A Terminal UI framework for Swift
//  CellPointReachClampingTests.swift
//
//  Verifies CellPoint and CGFloat.nearestCell clamp extreme finite
//  coordinates to Int.cellReach.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("CellPoint and nearestCell reach clamping")
struct CellPointReachClampingTests {
    @Test("CellPoint and CGFloat.nearestCell clamp extreme coordinates within Int.cellReach")
    func cellPointClampsToCellReach() {
        let extreme = CellPoint(CGPoint(x: 1e14, y: -1e14))
        #expect(extreme.x == Int.cellReach)
        #expect(extreme.y == -Int.cellReach)

        let nanPoint = CellPoint(CGPoint(x: CGFloat.nan, y: CGFloat.infinity))
        #expect(nanPoint.x == 0)
        #expect(nanPoint.y == 0)

        let hugeCell: CGFloat = 1e14
        #expect(hugeCell.nearestCell == Int.cellReach)
        #expect(CGFloat.nan.nearestCell == 0)
    }
}
