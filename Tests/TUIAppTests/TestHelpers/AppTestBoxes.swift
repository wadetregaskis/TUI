//  🖥️ TUI — A Terminal UI framework for Swift
//  AppTestBoxes.swift
//
//  Shared lightweight reference-type test boxes used across TUIAppTests so
//  suites do not duplicate identical private `ProxyBox`, `BuildCounter`, and
//  `Ticker` wrappers.
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import TUIFoundation

/// Captures a `ScrollViewReader`'s `ScrollViewProxy` across render passes.
internal final class ProxyBox: @unchecked Sendable {
    var proxy: ScrollViewProxy?
}

/// Counts how many times a lazy or disclosure body builder ran.
internal final class BuildCounter: @unchecked Sendable {
    var calls = 0
}

/// Observable tick counter read by test pages to trigger frame redraws.
@Observable
internal final class Ticker {
    var tick = 0
}
