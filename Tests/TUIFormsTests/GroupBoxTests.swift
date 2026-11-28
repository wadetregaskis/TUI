//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupBoxTests.swift
//
//  SwiftUI's GroupBox and GroupBoxStyle.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIForms
@testable import TUIFoundation
@testable import TUITestSupport

/// The current box, preceded by a marker.
private struct Marked: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(">>")
            GroupBox(configuration)
        }
    }
}

/// Label and content side by side, unboxed.
private struct Inline: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 1) {
            configuration.label
            configuration.content
        }
    }
}

@MainActor
@Suite("GroupBox")
struct GroupBoxTests {

    private func lines<V: View>(_ view: V) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: 24, height: 8))
            .lines.map { $0.stripped.replacingOccurrences(of: #" +$"#, with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
    }

    @Test("A titled group box draws its title, then its content in a box")
    func titled() throws {
        let drawn = lines(GroupBox("Terms") { Text("Agree?") })
        #expect(drawn.first == "Terms")
        try #require(drawn.count == 4, "title, the box's top, the content, the box's bottom: \(drawn)")
        #expect(drawn[2].contains("Agree?"))
        #expect(drawn[1] != drawn[2] && !drawn[1].contains("Agree?"), "the content is boxed")
    }

    @Test("An unlabelled group box is just the box")
    func unlabelled() {
        #expect(lines(GroupBox { Text("Agree?") }).count == 3)
    }

    @Test("A custom style lays the box out")
    func customStyle() {
        #expect(lines(GroupBox("Terms") { Text("Agree?") }.groupBoxStyle(Inline())) == ["Terms Agree?"])
    }

    @Test("GroupBox(configuration) draws the box as the style outside would")
    func configurationDecorates() {
        let plain = lines(GroupBox("Terms") { Text("Agree?") })
        #expect(lines(GroupBox("Terms") { Text("Agree?") }.groupBoxStyle(Marked())) == [">>"] + plain)
    }

    /// A group box in a custom style's own content draws as the style OUTSIDE
    /// the custom one would, as `GroupBox(configuration)` in its body does: the
    /// default at the root, the next style out under two. SwiftUI does the
    /// same (`Tools/SwiftUIProbes/Style nesting and label colours (H-79)`,
    /// "GroupBox in content": `A`; "tag over tag": `Q QA`).
    @Test("A group box in a custom style's content draws in the style outside it")
    func nestedBoxSeesTheStyleOutside() {
        struct Tagged: GroupBoxStyle {
            let tag: String
            func makeBody(configuration: Configuration) -> some View {
                HStack(alignment: .top, spacing: 0) {
                    Text(verbatim: tag)
                    configuration.label
                    Text(verbatim: " ")
                    configuration.content
                }
            }
        }
        let inner = GroupBox("In") { Text("x") }
        let plainInner = lines(inner)
        #expect(lines(GroupBox("Out") { inner }.groupBoxStyle(Tagged(tag: "A:"))).first == "A:Out " + plainInner[0])
        #expect(
            lines(GroupBox("Out") { inner }.groupBoxStyle(Tagged(tag: "Q:")).groupBoxStyle(Tagged(tag: "A:")))
                == ["Q:Out A:In x"])
        #expect(
            lines(GroupBox("Out") { inner.groupBoxStyle(Tagged(tag: "A:")) }.groupBoxStyle(Tagged(tag: "A:")))
                == ["A:Out A:In x"], "a style stated on it still reaches it")
    }
}
