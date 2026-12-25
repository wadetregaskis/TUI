//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameModifierTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - FrameModifier Tests

@MainActor
@Suite("FrameModifier Tests")
struct FrameModifierTests {

    @Test("A negative fixed frame offers its content no space, not negative space")
    func negativeFixedFrameOffersZero() {
        // `.frame(width: -1)` reaches `contentTargetWidth` as `.fixed(-1)`,
        // whose `min(value, availableWidth)` had no floor — and the result is
        // assigned straight to the content's `availableWidth`, where a leaf
        // that sizes a run from it (Divider) trapped. Measure and render share
        // this function, so clamping here keeps the two passes agreeing.
        let frame = FlexibleFrameView(
            content: Text("Hi"),
            minWidth: -1,
            idealWidth: -1,
            maxWidth: .fixed(-1),
            minHeight: -2,
            idealHeight: -2,
            maxHeight: .fixed(-2),
            alignment: .topLeading
        )
        #expect(frame.contentTargetWidth(availableWidth: 40) == 0)
        #expect(frame.contentTargetHeight(availableHeight: 24) == 0)
        // Positive constraints are untouched.
        #expect(frame.contentTargetWidth(availableWidth: 40) != 40)
        let buffer = renderToBuffer(frame, context: makeBareRenderContext())
        #expect(buffer.width >= 0 && buffer.height >= 0)
    }

    @Test(
        "FlexibleFrameView width constraints resolve against available width",
        arguments: [
            (Int?.none, FrameDimension?.some(.infinity), 30, 30),
            (nil, .fixed(10), 40, 10),
            (10, nil, 40, 10),
            // When availableWidth (5) < minWidth (20), minWidth still wins over .infinity.
            (20, .infinity, 5, 20),
        ]
    )
    func frameWidthConstraints(
        minWidth: Int?, maxWidth: FrameDimension?, availableWidth: Int, expectedWidth: Int
    ) {
        let frame = FlexibleFrameView(
            content: Text("Short"),
            minWidth: minWidth,
            idealWidth: nil,
            maxWidth: maxWidth,
            minHeight: nil,
            idealHeight: nil,
            maxHeight: nil,
            alignment: .leading
        )
        let buffer = frame.renderToBuffer(context: makeBareRenderContext(width: availableWidth))
        #expect(buffer.width == expectedWidth)
    }

    @Test(
        "FlexibleFrameView height constraints resolve against available height",
        arguments: [
            (Int?.some(5), FrameDimension?.none, 24, 5),
            // When availableHeight (3) < minHeight (10), minHeight still wins over .infinity.
            (10, .infinity, 3, 10),
            // Both bounds stated: takes offered height clamped between them.
            (5, .fixed(10), 24, 10),
            (nil, .infinity, 10, 10),
        ]
    )
    func frameHeightConstraints(
        minHeight: Int?, maxHeight: FrameDimension?, availableHeight: Int, expectedHeight: Int
    ) {
        let frame = FlexibleFrameView(
            content: Text("Short"),
            minWidth: nil,
            idealWidth: nil,
            maxWidth: nil,
            minHeight: minHeight,
            idealHeight: nil,
            maxHeight: maxHeight,
            alignment: .top
        )
        let buffer = frame.renderToBuffer(context: makeBareRenderContext(height: availableHeight))
        #expect(buffer.height == expectedHeight)
    }

    @Test("FlexibleFrameView alignment center")
    func frameCenterAlignment() {
        let frame = FlexibleFrameView(
            content: Text("Hi"),
            minWidth: 10,
            idealWidth: nil,
            maxWidth: nil,
            minHeight: 3,
            idealHeight: nil,
            maxHeight: nil,
            alignment: .center
        )
        let buffer = frame.renderToBuffer(context: makeBareRenderContext())

        #expect(buffer.width >= 10)
        #expect(buffer.height >= 3)
        // Center vertically: content should be on line 1 (middle of 3)
        let contentLine = buffer.lines[1]
        #expect(contentLine.contains("Hi"))
        // Center horizontally: "Hi" is 2 chars, frame is 10, so 4 spaces on left
        let stripped = contentLine.stripped
        let leadingSpaces = stripped.prefix(while: { $0 == " " }).count
        #expect(leadingSpaces == 4, "Content should be horizontally centered with 4 leading spaces")
    }

    @Test("FlexibleFrameView alignment trailing")
    func frameTrailingAlignment() {
        let frame = FlexibleFrameView(
            content: Text("Hi"),
            minWidth: 10,
            idealWidth: nil,
            maxWidth: nil,
            minHeight: nil,
            idealHeight: nil,
            maxHeight: nil,
            alignment: .trailing
        )
        let buffer = frame.renderToBuffer(context: makeBareRenderContext())

        // "Hi" should be right-aligned within 10 chars
        let line = buffer.lines[0]
        #expect(line.stripped.hasSuffix("Hi"))
    }

    @Test("FlexibleFrameView alignment bottom")
    func frameBottomAlignment() {
        let frame = FlexibleFrameView(
            content: Text("Hi"),
            minWidth: nil,
            idealWidth: nil,
            maxWidth: nil,
            minHeight: 3,
            idealHeight: nil,
            maxHeight: nil,
            alignment: .bottom
        )
        let buffer = frame.renderToBuffer(context: makeBareRenderContext())

        #expect(buffer.height >= 3)
        // Content on last line
        let lastLine = buffer.lines[buffer.height - 1]
        #expect(lastLine.contains("Hi"))
    }

    @Test("A frame larger than a ragged Text places it as one block, its lines by the Text's own alignment")
    func largerFramePlacesRaggedTextAsABlock() {
        // Measured, `Tools/SwiftUIProbes/Ragged text in a larger frame/ragged.out`:
        // SwiftUI places the Text as one view and aligns its lines inside its
        // own width by `multilineTextAlignment`. Each line placed on its own
        // width, "bb" was centred under "aaaa" in every frame wider or taller
        // than the Text with a centred or trailing alignment.
        let text = Text("aaaa\nbb")
        func render(_ view: some View) -> [String] {
            renderedLines(view, width: 20, height: 6).prefix(5).map { line in
                var text = line
                while text.last == " " { text.removeLast() }
                return text
            }
        }
        #expect(render(text.frame(minHeight: 5)) == ["", "aaaa", "bb", "", ""])
        #expect(render(text.frame(width: 10, alignment: .center)) == ["   aaaa", "   bb"])
        #expect(render(text.frame(width: 10, alignment: .trailing)) == ["      aaaa", "      bb"])
        #expect(render(text.frame(width: 10, height: 5, alignment: .center)) == ["", "   aaaa", "   bb", "", ""])
        #expect(render(text.frame(minWidth: 10)) == ["   aaaa", "   bb"])
        #expect(render(text.frame(maxWidth: .infinity)) == ["        aaaa", "        bb"])
        // The Text's own alignment, inside the block.
        #expect(render(text.multilineTextAlignment(.center).frame(width: 10, alignment: .center)) == ["   aaaa", "    bb"])
        #expect(render(text.multilineTextAlignment(.trailing).frame(width: 10, alignment: .leading)) == ["aaaa", "  bb"])
    }
}
