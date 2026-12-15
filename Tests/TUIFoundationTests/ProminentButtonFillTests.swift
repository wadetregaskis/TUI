//  🖥️ TUI — A Terminal UI framework for Swift
//  ProminentButtonFillTests.swift
//
//  A prominent button is filled with its colour, its label in the page's
//  colour, and its focus breathes the fill deeper rather than to the accent
//  it already is.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("A prominent button is filled with its colour")
struct ProminentButtonFillTests {
    private let palette = AppleTerminalPalette(.basic)

    private func buffer(_ view: some View) -> FrameBuffer {
        renderToBuffer(view.palette(palette), context: makeRenderContext(width: 30, height: 5))
    }

    /// The `r;g;b` fragment of `color`'s 24-bit spelling.
    private func triplet(_ color: Color) -> String {
        guard let (red, green, blue) = color.resolve(with: palette).rgbComponents else { return "unresolved" }
        return "2;\(red);\(green);\(blue)"
    }

    private func configuration(focused: Bool) -> ButtonStyleConfiguration {
        ButtonStyleConfiguration(
            title: "Save", labelView: nil, role: nil, isPressed: false, isFocused: focused, isHovered: false,
            isEnabled: true, keyboardShortcut: nil)
    }

    private func row(_ view: some View, containing label: String) -> String {
        buffer(view).lines.first { $0.stripped.contains(label) } ?? ""
    }

    @Test("Under Apple Basic, prominent is filled with the accent and its label is the page's colour")
    func filled() {
        let prominent = row(Button("Save") {}.buttonStyle(.borderedProminent).appearance(.block), containing: "Save")
        let bordered = row(Button("Save") {}.buttonStyle(.bordered).appearance(.block), containing: "Save")
        #expect(prominent.contains("48;" + triplet(palette.accent)), "\(prominent.debugDescription)")
        #expect(prominent.contains("38;" + triplet(palette.background)), "\(prominent.debugDescription)")
        #expect(!bordered.contains("48;" + triplet(palette.accent)), "\(bordered.debugDescription)")
    }

    @Test("A destructive prominent button is filled with the error colour")
    func destructive() {
        let line = row(
            Button("Delete", role: .destructive) {}.buttonStyle(.borderedProminent).appearance(.block),
            containing: "Delete")
        #expect(line.contains("48;" + triplet(palette.error)), "\(line.debugDescription)")
    }

    @Test("In the lines style, a prominent outline is drawn in the accent")
    func outline() {
        // The style's body, unfocused: a lone button takes the focus, and its
        // outline would be part way through its breath.
        let drawn = buffer(
            _ButtonStyleBody(configuration: configuration(focused: false), appearance: .primary)
                .controlStyle(.lines).controlSize(.large))
        let lines = drawn.lines.filter { line in
            !line.stripped.contains("Save") && line.stripped.contains { $0 != " " }
        }
        #expect(!lines.isEmpty && lines.allSatisfy { $0.contains("38;" + triplet(palette.accent)) }, "\(drawn.lines)")
    }

    @Test("Focused, the fill breathes to a deeper shade, not to the accent it already is")
    func focusBreath() throws {
        let drawn = buffer(
            _ButtonStyleBody(configuration: configuration(focused: true), appearance: .primary).appearance(.block))
        let frames = drawn.animatedCells.flatMap(\.frames)
        try #require(!frames.isEmpty, "a focused face breathes")
        let fill = "38;" + triplet(palette.accent)
        #expect(frames.contains { !$0.contains(fill) }, "the breath leaves the fill: \(frames)")
    }

    @Test("Disabled, a prominent button keeps the bordered face")
    func disabled() {
        let line = row(
            Button("Save") {}.buttonStyle(.borderedProminent).appearance(.block).disabled(true), containing: "Save")
        #expect(!line.contains("48;" + triplet(palette.accent)), "\(line.debugDescription)")
    }
}
