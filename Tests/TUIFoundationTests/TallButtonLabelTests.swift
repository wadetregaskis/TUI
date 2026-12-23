//  🖥️ TUI — A Terminal UI framework for Swift
//  TallButtonLabelTests.swift
//
//  A bordered button whose label is two rows tall: its sides go down both.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("A button with a label two rows tall")
struct TallButtonLabelTests {
    private func rows(_ button: some View) -> [String] {
        renderToBuffer(button, context: makeRenderContext(width: 30, height: 6)).lines.map(\.stripped).filter {
            $0.contains("Import") || $0.contains("from")
        }
    }

    private var button: some View {
        Button {
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Import")
                Text("from a file")
            }
        }
    }

    @Test("A box of lines is closed on both", arguments: [ControlSize.regular, .large])
    func outline(size: ControlSize) {
        let drawn = rows(button.controlSize(size).controlStyle(.lines).buttonBorderShape(.roundedRectangle))
        #expect(drawn.count == 2)
        for row in drawn {
            #expect(row.first != " " && row.last != " " && row.first == drawn[0].first, "\(drawn)")
        }
    }

    @Test("A capsule's ends are on both")
    func capsule() {
        let drawn = rows(button)
        #expect(drawn.count == 2)
        #expect(drawn.allSatisfy { $0.hasPrefix("▐") && $0.hasSuffix("▌") }, "\(drawn)")
    }

    @Test("A title with a line break in it is as tall as its lines")
    func title() {
        let drawn = rows(Button("Import\nfrom a file") {})
        #expect(drawn == ["▐ Import      ▌", "▐ from a file ▌"], "\(drawn)")
    }

    @Test("A filled face is as wide on both", arguments: [ControlSize.regular, .large])
    func filled(size: ControlSize) {
        let lines = renderToBuffer(
            button.controlSize(size).buttonBorderShape(.roundedRectangle),
            context: makeRenderContext(width: 30, height: 6)
        ).lines.filter { $0.stripped.contains("Import") || $0.stripped.contains("from") }
        #expect(lines.count == 2)
        let faces = lines.map { line in paintedCells(line).filter { $0.state.backgroundColour != nil }.count }
        #expect(faces.first == faces.last && faces.first ?? 0 >= 13, "\(faces)")
    }
}
