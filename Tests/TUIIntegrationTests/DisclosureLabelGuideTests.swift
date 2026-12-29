//  🖥️ TUI — A Terminal UI framework for Swift
//  DisclosureLabelGuideTests.swift
//
//  A disclosure group's triangle stands where its label's alignment guide puts
//  it: centred beside a label of several lines, and at the line a label's own
//  vertical centre names, as in SwiftUI.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUITesting

@MainActor
@Suite("A disclosure group's label places the triangle")
struct DisclosureLabelGuideTests {
    /// The line the triangle is on, beside a label of three lines.
    private func triangleLine(isExpanded: Bool, guide: Int?) -> Int? {
        let app = TestApp(width: 20, height: 8) {
            DisclosureGroup(isExpanded: .constant(isExpanded)) {
                Text("inside")
            } label: {
                if let guide {
                    label.alignmentGuide(VerticalAlignment.center) { _ in Double(guide) }
                } else {
                    label
                }
            }
        }
        return app.screen.lines.firstIndex { $0.contains(isExpanded ? "▼" : "▶") || $0.contains(isExpanded ? "▾" : "▸") }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("one")
            Text("two")
            Text("three")
        }
    }

    @Test("Centred with no guide, and on the first line where the label says so", arguments: [false, true])
    func guideReachesTheHeader(isExpanded: Bool) {
        #expect(triangleLine(isExpanded: isExpanded, guide: nil) == 1)
        #expect(triangleLine(isExpanded: isExpanded, guide: 0) == 0)
    }
}
