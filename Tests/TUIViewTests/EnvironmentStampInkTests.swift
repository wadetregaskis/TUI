//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentStampInkTests.swift
//
//  Two environments compared for a kept SIZE: equal but for keys that hold
//  only ink (`_InkEnvironmentKey`), and every key that says so, with why
//  (SIDEBAR-GRAD).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIView

// MARK: - Fixtures

private struct InkKey: EnvironmentKey, _InkEnvironmentKey {
    static let defaultValue = 0
}

private struct OtherInkKey: EnvironmentKey, _InkEnvironmentKey {
    static let defaultValue = 0
}

private struct WidthKey: EnvironmentKey {
    static let defaultValue = 0
}

private func environment(_ fill: (inout EnvironmentValues) -> Void) -> EnvironmentValues {
    var environment = EnvironmentValues()
    fill(&environment)
    return environment
}

@MainActor
@Suite("Environment stamps compared apart from ink")
struct EnvironmentStampInkTests {
    @Test("Environments that differ only in ink are equivalent apart from it, and not otherwise")
    func inkOnly() throws {
        let stamps = EnvironmentStamps()
        let kept = try #require(stamps.build(environment { $0[InkKey.self] = 1; $0[WidthKey.self] = 4 }))
        let reinked = try #require(stamps.build(environment { $0[InkKey.self] = 2; $0[WidthKey.self] = 4 }))
        #expect(!stamps.isEquivalent(reinked, toKept: kept), "a buffer is compared on every key")
        #expect(stamps.isEquivalentApartFromInk(reinked, toKept: kept))
    }

    @Test("An ink set on one side only, or two inks at once, is still only ink")
    func inkOnOneSide() throws {
        let stamps = EnvironmentStamps()
        let kept = try #require(stamps.build(environment { $0[WidthKey.self] = 4 }))
        let inked = try #require(
            stamps.build(environment { $0[InkKey.self] = 2; $0[OtherInkKey.self] = 3; $0[WidthKey.self] = 4 }))
        #expect(stamps.isEquivalentApartFromInk(inked, toKept: kept))
        #expect(stamps.isEquivalentApartFromInk(kept, toKept: inked))
    }

    @Test("A change to a key that is not ink is a change, whatever the ink did")
    func otherKeyChanged() throws {
        let stamps = EnvironmentStamps()
        let kept = try #require(stamps.build(environment { $0[InkKey.self] = 1; $0[WidthKey.self] = 4 }))
        let wider = try #require(stamps.build(environment { $0[InkKey.self] = 1; $0[WidthKey.self] = 5 }))
        let both = try #require(stamps.build(environment { $0[InkKey.self] = 2; $0[WidthKey.self] = 5 }))
        let unset = try #require(stamps.build(environment { $0[InkKey.self] = 1 }))
        #expect(!stamps.isEquivalentApartFromInk(wider, toKept: kept))
        #expect(!stamps.isEquivalentApartFromInk(both, toKept: kept))
        #expect(!stamps.isEquivalentApartFromInk(unset, toKept: kept), "a key set on one side only")
    }

    @Test("The answer for a pair of stamps is kept for the pass")
    func pairKeptForThePass() throws {
        let stamps = EnvironmentStamps()
        stamps.beginPass()
        let kept = try #require(stamps.build(environment { $0[InkKey.self] = 1; $0[WidthKey.self] = 4 }))
        let reinked = try #require(stamps.build(environment { $0[InkKey.self] = 2; $0[WidthKey.self] = 4 }))
        #expect(stamps.isEquivalentApartFromInk(reinked, toKept: kept))
        #expect(stamps.apartFromInkPairs.count == 1)
        #expect(stamps.isEquivalentApartFromInk(reinked, toKept: kept))
        #expect(stamps.apartFromInkPairs.count == 1)
        stamps.endPass()
        #expect(stamps.apartFromInkPairs.isEmpty)
    }

    /// Every key declared ink, and why no cell's place can depend on it.
    private static let inkKeys: [String: String] = [
        "ForegroundStyleKey": "a paint slot: `.foregroundStyle` keeps the sizes below it when it changes",
        "BackgroundStyleKey": "a paint slot: `.backgroundStyle` keeps the sizes below it when it changes",
        "SecondaryForegroundStyleKey": "a paint slot: its setter keeps the sizes below it when it changes",
        "TertiaryForegroundStyleKey": "a paint slot: its setter keeps the sizes below it when it changes",
        "TintKey": "the tint, a colour: `.tint` keeps the sizes below it when it changes",
        "TintPaintKey": "the tint as a paint: `.tint` keeps the sizes below it when it changes",
    ]

    @Test("Every key declared ink is listed with why")
    func inkRegistry() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        var declared: Set<String> = []
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pattern = /struct (\w+): EnvironmentKey, _InkEnvironmentKey/
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in text.matches(of: pattern) { declared.insert(String(match.1)) }
        }
        #expect(declared == Set(Self.inkKeys.keys), "declared but not listed: \(declared.subtracting(Self.inkKeys.keys))")
    }
}
