//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalCapabilityFlags.swift
//
//  Process-wide terminal capability flags with task-local overrides for
//  parallel tests, consolidating the repeated Atomic<Bool> + @TaskLocal pairs
//  across KittyGraphics and TerminalHyperlink into one Atomic<UInt8> bitset
//  and two @TaskLocal UInt8 masks.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

/// Process-wide terminal capability flags with task-scoped overrides.
enum TerminalCapabilityFlags {
    struct Flag: OptionSet, Sendable {
        let rawValue: UInt8

        static let kittySupported = Self(rawValue: 1 << 0)
        static let kittyCompression = Self(rawValue: 1 << 1)
        static let kittyPlaysFrames = Self(rawValue: 1 << 2)
        static let kittyClassicPlacements = Self(rawValue: 1 << 3)
        static let kittyClassicPlacementsCrop = Self(rawValue: 1 << 4)
        static let kittyHairline = Self(rawValue: 1 << 5)
        static let kittyEditsPictures = Self(rawValue: 1 << 6)
        static let hyperlinkSupported = Self(rawValue: 1 << 7)
    }

    /// Process-wide defaults; only `kittyClassicPlacementsCrop` defaults to `true`.
    private static let processBits = Atomic<UInt8>(Flag.kittyClassicPlacementsCrop.rawValue)

    /// Which flags are pinned on the current task, and their pinned values.
    @TaskLocal private static var taskMask: UInt8 = 0
    @TaskLocal private static var taskBits: UInt8 = 0

    static func isSet(_ flag: Flag) -> Bool {
        let bit = flag.rawValue
        if taskMask & bit != 0 { return taskBits & bit != 0 }
        return processBits.load(ordering: .relaxed) & bit != 0
    }

    static func setProcessWide(_ flag: Flag, _ value: Bool) {
        if value {
            _ = processBits.bitwiseOr(flag.rawValue, ordering: .relaxed)
        } else {
            _ = processBits.bitwiseAnd(~flag.rawValue, ordering: .relaxed)
        }
    }

    static func withFlag<T>(_ flag: Flag, _ value: Bool, operation: () throws -> T) rethrows -> T {
        let bit = flag.rawValue
        let nextMask = taskMask | bit
        let nextBits = value ? (taskBits | bit) : (taskBits & ~bit)
        return try $taskMask.withValue(nextMask) {
            try $taskBits.withValue(nextBits, operation: operation)
        }
    }

    static func withFlags<T>(
        _ flag1: Flag, _ value1: Bool, _ flag2: Flag, _ value2: Bool?, operation: () throws -> T
    ) rethrows -> T {
        var nextMask = taskMask | flag1.rawValue
        var nextBits = value1 ? (taskBits | flag1.rawValue) : (taskBits & ~flag1.rawValue)
        if let value2 {
            nextMask |= flag2.rawValue
            nextBits = value2 ? (nextBits | flag2.rawValue) : (nextBits & ~flag2.rawValue)
        }
        return try $taskMask.withValue(nextMask) {
            try $taskBits.withValue(nextBits, operation: operation)
        }
    }

    nonisolated(nonsending) static func withFlag<T>(
        _ flag: Flag, _ value: Bool, operation: nonisolated(nonsending) () async throws -> T
    ) async rethrows -> T {
        let bit = flag.rawValue
        let nextMask = taskMask | bit
        let nextBits = value ? (taskBits | bit) : (taskBits & ~bit)
        return try await $taskMask.withValue(nextMask) {
            try await $taskBits.withValue(nextBits, operation: operation)
        }
    }

    nonisolated(nonsending) static func withFlags<T>(
        _ flag1: Flag, _ value1: Bool, _ flag2: Flag, _ value2: Bool?,
        operation: nonisolated(nonsending) () async throws -> T
    ) async rethrows -> T {
        var nextMask = taskMask | flag1.rawValue
        var nextBits = value1 ? (taskBits | flag1.rawValue) : (taskBits & ~flag1.rawValue)
        if let value2 {
            nextMask |= flag2.rawValue
            nextBits = value2 ? (nextBits | flag2.rawValue) : (nextBits & ~flag2.rawValue)
        }
        return try await $taskMask.withValue(nextMask) {
            try await $taskBits.withValue(nextBits, operation: operation)
        }
    }
}
