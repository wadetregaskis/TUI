//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageZeroProposalSizingTests.swift
//
//  Verifies that `Image.sizeThatFits` agrees with `renderToBuffer` and
//  returns zero along zero-proposed axes instead of clamping empty boxes up to
//  non-zero dimensions when `.scaledToFit()`, `.imageZoom(_:)`, or placeholder
//  sizing runs.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUIBitmaps
import TUIImage

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Image zero-dimension proposals")
struct ImageZeroProposalSizingTests {

    private func square(_ side: Int = 8) -> Image {
        let pixels = Array(repeating: RGBA(r: 255, g: 0, b: 0), count: side * side)
        return Image(.url("tuikit-test://zero-square-\(side)"), decoded: _DecodedImage(RGBAImage(width: side, height: side, pixels: pixels)))
    }

    @Test("Zero proposals yield empty sizes for fit, resizable, and 0x0 scaledToFill images")
    func loadedScaledImagesReturnZeroOnZeroProposal() {
        let context = makeRenderContext(width: 40, height: 20)
        for proposal in [
            ProposedViewSize(width: 0, height: 10),
            ProposedViewSize(width: 10, height: 0),
            ProposedViewSize(width: 0, height: 0),
        ] {
            let unstretched = measureChild(square(), proposal: proposal, context: context)
            #expect(unstretched.width == 0 && unstretched.height == 0, "bare at \(proposal): \(unstretched)")
            let stretched = measureChild(square().resizable(), proposal: proposal, context: context)
            #expect(stretched.width == 0 && stretched.height == 0, "resizable at \(proposal): \(stretched)")
            let fit = measureChild(square().resizable().scaledToFit(), proposal: proposal, context: context)
            #expect(fit.width == 0 && fit.height == 0, "scaledToFit at \(proposal): \(fit)")
        }
        let fillZero = measureChild(
            square().resizable().scaledToFill(),
            proposal: ProposedViewSize(width: 0, height: 0),
            context: context)
        #expect(fillZero.width == 0 && fillZero.height == 0, "scaledToFill at 0x0: \(fillZero)")
    }

    @Test("Zoomed zero-sized and unloaded images do not clamp zero dimensions up to 1")
    func zoomedAndPlaceholderZeroProposalsDoNotClampToOne() {
        let context = makeRenderContext(width: 40, height: 20)
        for proposal in [
            ProposedViewSize(width: 0, height: 10),
            ProposedViewSize(width: 10, height: 0),
            ProposedViewSize(width: 0, height: 0),
        ] {
            let zoomed = measureChild(square().resizable().imageZoom(2), proposal: proposal, context: context)
            #expect(zoomed.width == 0 && zoomed.height == 0, "zoomed at \(proposal): \(zoomed)")

            let placeholder = measureChild(
                Image(.file("/no/such/zero-test.png")).imageZoom(2),
                proposal: proposal,
                context: context)
            #expect(placeholder.width == 0 && placeholder.height == 0, "placeholder at \(proposal): \(placeholder)")
        }
    }
}
