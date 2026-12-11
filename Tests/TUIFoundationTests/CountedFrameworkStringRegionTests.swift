//  🖥️ TUI — A Terminal UI framework for Swift
//  CountedFrameworkStringRegionTests.swift
//
//  Verifies countedFrameworkString resolves region-qualified language tags
//  with base plural rules.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStrings

@MainActor
@Suite("Counted framework strings with region-qualified tags")
struct CountedFrameworkStringRegionTests {
    @Test("countedFrameworkString resolves region-qualified language tags like fr-FR with French plural rules")
    func countedFrameworkStringResolvesRegionTags() {
        let base = LocalizationService.shared.countedFrameworkString(
            "scrollIndicator.rows.moreBelow", count: 0, spelled: "0", in: "fr")
        let regional = LocalizationService.shared.countedFrameworkString(
            "scrollIndicator.rows.moreBelow", count: 0, spelled: "0", in: "fr-FR")
        #expect(regional == base)
    }
}
