//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollMarginAndStrikeSweepBoundsTests.swift
//
//  Verifies ScrollFollowMargin handles NaN and infinite fractions without
//  trapping.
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
@Suite("ScrollFollowMargin and strike-sweep bounds")
struct ScrollMarginAndStrikeSweepBoundsTests {
    @Test("ScrollFollowMargin handles NaN and infinite fractions without trapping")
    func scrollFollowMarginHandlesNonFiniteFractions() {
        #expect(ScrollFollowMargin.fraction(.nan).resolvedLines(viewportLines: 20) == 0)
        #expect(ScrollFollowMargin.fraction(.infinity).resolvedLines(viewportLines: 20) == 9)
        #expect(ScrollFollowMargin.fraction(-.infinity).resolvedLines(viewportLines: 20) == 0)
    }
}
