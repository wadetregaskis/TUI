//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollIndicatorWidth.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

/// The width an indicator line draws, without drawing it — for `Table`'s measure,
/// which used to render the whole line to read its `strippedLength`: a colour
/// chosen, and spelled for the emitter, in a pass that draws nothing.
func scrollIndicatorWidth(
    direction: ScrollIndicatorDirection, count: Int, unit: ScrollIndicatorUnit,
    width: Int, approximate: Bool = false, locale: Locale = .current
) -> Int {
    ScrollIndicatorLine.parts(
        direction: direction, count: count, unit: unit, width: width,
        approximate: approximate, locale: locale
    ).width
}
