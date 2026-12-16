//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonTextBaselineTests.swift
//
//  A button's text baselines are its label's rows: a large bordered button's
//  face draws a row above its label, and a row aligned on a text baseline
//  lines the text beside it up with the label, not the face's top, as
//  SwiftUI does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

/// A style of the app's own whose body draws a rule above the label and says
/// that the label's row is its first text baseline.
private struct RuledStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            Text("~~~~~")
            configuration.label.alignmentGuide(.firstTextBaseline) { $0[.top] }
        }
    }
}

/// A primitive style of the app's own that draws the button under a rule,
/// the label's row its first text baseline.
private struct RuledPrimitiveStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            Text("~~~~~")
            Button(configuration).alignmentGuide(.firstTextBaseline) { $0[.top] }
        }
    }
}

@MainActor
@Suite("A button's text baselines are its label's")
struct ButtonTextBaselineTests {
    /// The rows of `Text("Name")` beside `button` in a row aligned on
    /// `alignment`, stripped of their styling.
    private func lines(_ alignment: VerticalAlignment, _ button: some View) -> [String] {
        renderToBuffer(
            HStack(alignment: alignment, spacing: 1) {
                Text("Name")
                button
            },
            context: makeRenderContext(width: 40, height: 12)
        ).lines.map(\.stripped)
    }

    /// The row `text` is drawn on, or `nil`.
    private func row(of text: String, in lines: [String]) -> Int? {
        lines.firstIndex { $0.contains(text) }
    }

    @Test(
        "A bordered button's label lines up with the text beside it on either baseline",
        arguments: [ControlSize.small, .regular, .large, .extraLarge], [VerticalAlignment.firstTextBaseline, .lastTextBaseline])
    func bordered(size: ControlSize, alignment: VerticalAlignment) {
        let drawn = lines(alignment, Button("Apple") {}.buttonStyle(.bordered).controlSize(size))
        #expect(row(of: "Name", in: drawn) != nil && row(of: "Name", in: drawn) == row(of: "Apple", in: drawn), "\(drawn)")
    }

    @Test(
        "A prominent button's label lines up with the text beside it on either baseline",
        arguments: [ControlSize.small, .regular, .large, .extraLarge], [VerticalAlignment.firstTextBaseline, .lastTextBaseline])
    func prominent(size: ControlSize, alignment: VerticalAlignment) {
        let drawn = lines(alignment, Button("Apple") {}.buttonStyle(.borderedProminent).controlSize(size))
        #expect(row(of: "Name", in: drawn) != nil && row(of: "Name", in: drawn) == row(of: "Apple", in: drawn), "\(drawn)")
    }

    @Test("A large button's face is three rows, its label the middle one, and the text beside it on that row")
    func largeFaceRows() {
        let drawn = lines(.firstTextBaseline, Button("Apple") {}.buttonStyle(.bordered).controlSize(.large))
        #expect(drawn.count == 3, "\(drawn)")
        #expect(row(of: "Apple", in: drawn) == 1 && row(of: "Name", in: drawn) == 1, "\(drawn)")
    }

    @Test(
        "A plain or borderless button has no face rows: its label is its first row",
        arguments: [false, true])
    func faceless(borderless: Bool) {
        let button = Button("Apple") {}
        let styled = borderless ? AnyView(button.buttonStyle(.borderless)) : AnyView(button.buttonStyle(.plain))
        for alignment in [VerticalAlignment.firstTextBaseline, .lastTextBaseline] {
            let drawn = lines(alignment, styled.controlSize(.large))
            #expect(drawn.count == 1 && drawn[0].contains("Name") && drawn[0].contains("Apple"), "\(drawn)")
        }
    }

    @Test("A many-line label's first row is the first baseline, and its last row the last")
    func manyLineLabel() {
        let button = Button {
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("One")
                Text("Two")
            }
        }
        .buttonStyle(.bordered).controlSize(.large)
        let first = lines(.firstTextBaseline, button)
        #expect(row(of: "Name", in: first) != nil && row(of: "Name", in: first) == row(of: "One", in: first), "\(first)")
        let last = lines(.lastTextBaseline, button)
        #expect(row(of: "Name", in: last) != nil && row(of: "Name", in: last) == row(of: "Two", in: last), "\(last)")
        #expect(row(of: "One", in: first) == 1 && row(of: "Two", in: last) == 2, "inside the face's top and bottom rows: \(first) \(last)")
    }

    @Test("A style of the app's own is asked for its body's baseline")
    func customStyle() {
        let drawn = lines(.firstTextBaseline, Button("Apple") {}.buttonStyle(RuledStyle()))
        #expect(row(of: "~~~~~", in: drawn) == 0, "\(drawn)")
        #expect(row(of: "Name", in: drawn) == 1 && row(of: "Apple", in: drawn) == 1, "\(drawn)")
    }

    @Test("A primitive style of the app's own is asked for its body's baseline")
    func customPrimitiveStyle() {
        let drawn = lines(.firstTextBaseline, Button("Apple") {}.buttonStyle(RuledPrimitiveStyle()))
        #expect(row(of: "~~~~~", in: drawn) == 0, "\(drawn)")
        #expect(row(of: "Name", in: drawn) == row(of: "Apple", in: drawn), "\(drawn)")
    }

    @Test("A row aligned on its centre still puts the text on a large button's label row")
    func centredRow() {
        let drawn = lines(.center, Button("Apple") {}.buttonStyle(.bordered).controlSize(.large))
        #expect(row(of: "Name", in: drawn) == 1 && row(of: "Apple", in: drawn) == 1, "\(drawn)")
    }

    @Test("A row aligned on its top keeps the text on a large button's top row")
    func topRow() {
        let drawn = lines(.top, Button("Apple") {}.buttonStyle(.bordered).controlSize(.large))
        #expect(row(of: "Name", in: drawn) == 0 && row(of: "Apple", in: drawn) == 1, "\(drawn)")
    }
}
