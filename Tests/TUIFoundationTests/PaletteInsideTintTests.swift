//  🖥️ TUI — A Terminal UI framework for Swift
//  PaletteInsideTintTests.swift
//
//  Setting a theme or palette inside a tinted view keeps the inherited tint
//  consistent across palette.accent (buttons, controls) and tintPaint
//  (progress bars, .foregroundStyle(.tint)).
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Theme and palette inside .tint(_:)")
struct PaletteInsideTintTests {

    /// Captures the resolved accent and tint paint seen by descendants.
    private struct AccentProbe: View, Renderable {
        let record: (Color, Paint?) -> Void
        var body: Never { fatalError("AccentProbe renders via Renderable") }
        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            record(
                context.environment.palette.accent.resolve(with: context.environment.palette),
                context.environment.tintPaint)
            return FrameBuffer(text: "probe")
        }
    }

    @Test("A theme without a tint inside .tint(.red) keeps .red on both palette.accent and tintPaint")
    func themeWithoutTintPreservesOuterTint() {
        var accent: Color?
        var tintPaint: Paint?
        let view = AccentProbe { a, p in
            accent = a
            tintPaint = p
        }
        .theme(Theme(palette: SystemPalette(.green)))
        .tint(.red)

        _ = renderToBuffer(view, context: makeRenderContext(width: 40, height: 10))
        let expectedRed = Color.red.resolve(with: SystemPalette(.green))
        #expect(accent == expectedRed, "palette.accent should preserve outer .tint(.red), got \(String(describing: accent))")
        #expect(tintPaint == .color(expectedRed), "tintPaint should match palette.accent, got \(String(describing: tintPaint))")
    }

    @Test("A theme without a tint inside a semantic .tint(.palette.success) re-resolves tintPaint against the new palette")
    func themeWithoutTintReResolvesSemanticTint() throws {
        var accent: Color?
        var tintPaint: Paint?
        let inner = try #require(PaletteRegistry.phosphorPresets.first)
        let view = AccentProbe { a, p in
            accent = a
            tintPaint = p
        }
        .theme(Theme(palette: inner))
        .tint(.palette.success)

        _ = renderToBuffer(view, context: makeRenderContext(width: 40, height: 10))
        let expected = Color.palette.success.resolve(with: inner)
        #expect(accent == expected, "palette.accent should resolve semantic tint against inner palette")
        #expect(tintPaint == .color(expected), "tintPaint should re-resolve semantic tint against inner palette")
    }

    @Test("A .palette(_:) inside .tint(.red) keeps .red on both palette.accent and tintPaint")
    func paletteInsideTintPreservesOuterTint() {
        var accent: Color?
        var tintPaint: Paint?
        let view = AccentProbe { a, p in
            accent = a
            tintPaint = p
        }
        .palette(SystemPalette(.green))
        .tint(.red)

        _ = renderToBuffer(view, context: makeRenderContext(width: 40, height: 10))
        let expectedRed = Color.red.resolve(with: SystemPalette(.green))
        #expect(accent == expectedRed, "palette.accent should preserve outer .tint(.red), got \(String(describing: accent))")
        #expect(tintPaint == .color(expectedRed), "tintPaint should match palette.accent, got \(String(describing: tintPaint))")
    }

    @Test("A .palette(_:) inside a semantic .tint(.palette.success) re-resolves tintPaint against the new palette")
    func paletteInsideSemanticTintReResolvesTintPaint() throws {
        var accent: Color?
        var tintPaint: Paint?
        let inner = try #require(PaletteRegistry.phosphorPresets.first)
        let view = AccentProbe { a, p in
            accent = a
            tintPaint = p
        }
        .palette(inner)
        .tint(.palette.success)

        _ = renderToBuffer(view, context: makeRenderContext(width: 40, height: 10))
        let expected = Color.palette.success.resolve(with: inner)
        #expect(accent == expected, "palette.accent should resolve semantic tint against inner palette")
        #expect(tintPaint == .color(expected), "tintPaint should re-resolve semantic tint against inner palette")
    }
}
