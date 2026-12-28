//  🖥️ TUI — A Terminal UI framework for Swift
//  WalkDepthAuditPagesTests.swift
//
//  Every Example page measures each view at the environment depth it draws
//  it at (HUNT-DEPTH).
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift), and only
// where the walk is witnessed (debug).
#if canImport(Example) && DEBUG

import Testing

@testable import Example
import TUI
@testable import TUIAppTestSupport
import TUITesting
@testable import TUIView

/// What the audit still finds on the Example's pages, each by a fragment of
/// its line, with its cause, until a fix takes its line out. None now:
/// HUNT-DEPTH (2026-12-05) left two, which HUNT-DEPTH-2 fixed.
private let known: [(fragment: String, cause: String)] = []

/// `lines` without the ones ``known`` names.
private func unknown(_ lines: [String]) -> [String] {
    lines.filter { line in !known.contains { line.contains($0.fragment) } }
}

@MainActor
@Suite("Every Example page measures a view where it draws it")
struct WalkDepthAuditPagesTests {
    @Test("A page's views are measured at the depth they are drawn at", arguments: DemoPage.allCases)
    func pageAgrees(_ page: DemoPage) {
        let app = TestApp(width: 120, height: 40) {
            ContentView(
                palette: .constant(CustomizablePalette(from: PaletteRegistry.all[0])),
                styling: .constant(ExampleStyling()), quitKey: .constant(.ctrlQ), page: page)
        }
        let audit = WalkDepthAudit()
        audit.record(app.renderCache) {
            var now: Int64 = 0
            for _ in 0..<3 {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }
        #expect(audit.visitedPlaces > 0)
        let disagreements = unknown(audit.disagreements), mixed = unknown(audit.mixedErasedTypes)
        #expect(disagreements.isEmpty, "\(page):\n\(disagreements.joined(separator: "\n"))")
        #expect(mixed.isEmpty, "\(page):\n\(mixed.joined(separator: "\n"))")
    }
}

#endif
