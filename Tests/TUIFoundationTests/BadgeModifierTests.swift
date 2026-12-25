//  🖥️ TUI — A Terminal UI framework for Swift
//  BadgeModifierTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@Suite("Badge Modifier Tests")
struct BadgeModifierTests {
    // MARK: - Int Badge Tests

    @Test(
        "Non-zero int badges display their count",
        arguments: [(5, "5"), (-1, "-1"), (999, "999")]
    )
    func testIntBadgeDisplaysCount(count: Int, expected: String) {
        let badge = BadgeValue.int(count)
        #expect(badge.displayText == expected)
        #expect(!badge.isHidden)
    }

    @Test("Badge with count 0 hides")
    func testIntBadgeZeroHides() {
        let badge = BadgeValue.int(0)
        #expect(badge.isHidden)
    }

    // MARK: - String Badge Tests

    @Test(
        "Non-empty string badges display their text",
        arguments: ["New", "   ", "●○▸", "123", String(repeating: "x", count: 50)]
    )
    func testStringBadgeDisplaysText(text: String) {
        let badge = BadgeValue.string(text)
        #expect(badge.displayText == text)
        #expect(!badge.isHidden)
    }

    @Test("Nil and empty string badges hide", arguments: [String?.none, .some("")])
    func testStringBadgeHides(text: String?) {
        let badge = BadgeValue.string(text)
        #expect(badge.isHidden)
    }

    // MARK: - Equatable Tests

    @Test(
        "BadgeValue equality",
        arguments: [
            (BadgeValue.int(5), BadgeValue.int(5), true),
            (BadgeValue.int(5), BadgeValue.int(3), false),
            (BadgeValue.string("New"), BadgeValue.string("New"), true),
            (BadgeValue.string("New"), BadgeValue.string("Updated"), false),
            (BadgeValue.int(5), BadgeValue.string("5"), false),
        ]
    )
    func testBadgeEquality(lhs: BadgeValue, rhs: BadgeValue, equal: Bool) {
        #expect((lhs == rhs) == equal)
    }

    // MARK: - Environment Integration

    @Test("Badge stores in environment")
    func testBadgeEnvironmentStorage() {
        var env = EnvironmentValues()
        let badge = BadgeValue.int(5)
        env.badgeValue = badge
        #expect(env.badgeValue == badge)
    }

    @Test("Environment badge default is nil")
    func testEnvironmentBadgeDefault() {
        let env = EnvironmentValues()
        #expect(env.badgeValue == nil)
    }

    @Test("Badge environment can be cleared")
    func testClearBadgeEnvironment() {
        var env = EnvironmentValues()
        env.badgeValue = .int(5)
        env.badgeValue = nil
        #expect(env.badgeValue == nil)
    }

    @Test("BadgeValue is Sendable")
    func testBadgeValueSendable() {
        let badge = BadgeValue.int(5)
        let _: any Sendable = badge
        #expect(badge == .int(5))
    }

    @Test("Badge displayText terminal width differs from count for wide characters")
    func testBadgeWideCharacterWidth() {
        // CJK characters occupy 2 terminal cells each
        let badge = BadgeValue.string("新着")
        let displayText = badge.displayText
        #expect(displayText.count == 2, "Character count should be 2")
        #expect(displayText.strippedLength == 4, "Terminal width should be 4 (2 cells per CJK character)")
    }

    @Test("Badge displayText terminal width equals count for ASCII")
    func testBadgeASCIIWidth() {
        let badge = BadgeValue.string("New")
        let displayText = badge.displayText
        #expect(
            displayText.count == displayText.strippedLength,
            "ASCII text should have equal count and terminal width"
        )
    }
}
