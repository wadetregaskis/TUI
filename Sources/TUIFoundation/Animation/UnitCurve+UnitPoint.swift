//  🖥️ TUI — A Terminal UI framework for Swift
//  UnitCurve+UnitPoint.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension UnitCurve {
    /// Makes a cubic Bézier curve from its two inner control points, given as
    /// unit points.
    ///
    /// Each point's `x` is held within 0 through 1 while the curve is worked
    /// out, so time never runs backwards; its `y` may stray outside that range
    /// to overshoot.
    ///
    /// Declared here rather than with the curve because `UnitPoint` is.
    ///
    /// - Parameters:
    ///   - startControlPoint: The control point that pulls on the curve as it
    ///     leaves (0, 0). The line from (0, 0) to it sets how fast the curve
    ///     starts out.
    ///   - endControlPoint: The control point that pulls on the curve as it
    ///     arrives at (1, 1). The line from it to (1, 1) sets how fast the curve
    ///     finishes.
    public static func bezier(
        startControlPoint: UnitPoint, endControlPoint: UnitPoint
    ) -> UnitCurve {
        .bezier(
            p1x: startControlPoint.x, p1y: startControlPoint.y,
            p2x: endControlPoint.x, p2y: endControlPoint.y)
    }
}
