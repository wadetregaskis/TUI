//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContextEdgeCaseTests.swift
//
//  Created by Testing
//  License: MIT

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Testing

import TUICore
@testable import TUIFoundation
@testable import TUIView

@MainActor
@Suite("GraphicsContext clipToLayer, drawLayer enclosing clip, and singular transform safety", .serialized)
struct GraphicsContextEdgeCaseTests {

    @Test("clipToLayer suppresses glyphs drawn inside the mask closure")
    func clipToLayerSuppressesGlyphs() {
        let canvas = Canvas { context, size in
            context.clipToLayer { layer in
                layer.draw(Text("MASK"), at: CGPoint(x: 2, y: 1), anchor: .topLeading)
                layer.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            }
        }
        let storage = StateStorage()
        var context = RenderContext(availableWidth: 20, availableHeight: 4)
        var env = context.environment
        env.stateStorage = storage
        context = context.withEnvironment(env)
        let buffer = TUIView.renderToBuffer(canvas, context: context)
        let text = buffer.lines.map(\.stripped).joined(separator: "\n")
        #expect(!text.contains("MASK"), "glyphs drawn inside clipToLayer must not appear on canvas: \(text)")
    }

    @Test("drawLayer respects enclosing clipMask for glyphs drawn inside the layer")
    func drawLayerRespectsEnclosingClipForGlyphs() {
        let canvas = Canvas { context, _ in
            context.clip(to: Path(CGRect(x: 0, y: 0, width: 4, height: 2)))
            context.drawLayer { layer in
                layer.draw(Text("OUT"), at: CGPoint(x: 10, y: 1), anchor: .topLeading)
            }
        }
        let storage = StateStorage()
        var context = RenderContext(availableWidth: 20, availableHeight: 4)
        var env = context.environment
        env.stateStorage = storage
        context = context.withEnvironment(env)
        let buffer = TUIView.renderToBuffer(canvas, context: context)
        let text = buffer.lines.map(\.stripped).joined(separator: "\n")
        #expect(!text.contains("OUT"), "glyphs drawn outside enclosing clip inside drawLayer must be clipped: \(text)")
    }

    @Test("Singular transform does not produce NaN in clipBoundingRect")
    func singularTransformClipBoundingRectIsNotNaN() {
        var sawRect = CGRect.zero
        let canvas = Canvas { context, _ in
            context.scaleBy(x: 0, y: 1)
            sawRect = context.clipBoundingRect
        }
        let storage = StateStorage()
        var context = RenderContext(availableWidth: 20, availableHeight: 4)
        var env = context.environment
        env.stateStorage = storage
        context = context.withEnvironment(env)
        _ = TUIView.renderToBuffer(canvas, context: context)
        #expect(!sawRect.origin.x.isNaN && !sawRect.size.width.isNaN, "singular transform must not produce NaN: \(sawRect)")
    }

    @Test("Opaque fill inside drawLayer covers glyphs drawn earlier in the same layer")
    func drawLayerOpaqueFillCoversEarlierLayerGlyph() {
        let canvas = Canvas { context, size in
            context.drawLayer { layer in
                layer.draw(Text(verbatim: "OLD"), at: .zero, anchor: .topLeading)
                layer.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rgb(255, 0, 0)))
                layer.draw(Text(verbatim: "NEW"), at: CGPoint(x: 6, y: 0), anchor: .topLeading)
            }
        }
        let storage = StateStorage()
        var context = RenderContext(availableWidth: 16, availableHeight: 2)
        var env = context.environment
        env.stateStorage = storage
        context = context.withEnvironment(env)
        let buffer = TUIView.renderToBuffer(canvas, context: context)
        let text = buffer.lines.map(\.stripped).joined(separator: "\n")
        #expect(!text.contains("OLD"), "opaque fill inside drawLayer must cover earlier layer glyph: \(text)")
        #expect(text.contains("NEW"), "glyph drawn after fill inside drawLayer must stay visible: \(text)")
    }

    /// The text `draw` leaves on a 16 by 2 canvas.
    private func text(_ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> String {
        var context = RenderContext(availableWidth: 16, availableHeight: 2)
        var environment = context.environment
        environment.stateStorage = StateStorage()
        context = context.withEnvironment(environment)
        return TUIView.renderToBuffer(Canvas { draw(&$0, $1) }, context: context).lines.map(\.stripped)
            .joined(separator: "\n")
    }

    @Test("A layer landing in another covers the outer one's earlier glyphs, and no others")
    func nestedLayerCoversTheOuterLayersGlyphs() {
        let nested = text { context, _ in
            context.draw(Text(verbatim: "PAGE"), at: CGPoint(x: 8, y: 0), anchor: .topLeading)
            context.drawLayer { outer in
                outer.draw(Text(verbatim: "OLD"), at: .zero, anchor: .topLeading)
                outer.drawLayer { inner in
                    inner.fill(Path(CGRect(x: 0, y: 0, width: 4, height: 2)), with: .color(.rgb(255, 0, 0)))
                    inner.draw(Text(verbatim: "NEW"), at: CGPoint(x: 4, y: 0), anchor: .topLeading)
                }
            }
        }
        #expect(!nested.contains("OLD"), "\(nested)")
        #expect(nested.contains("NEW") && nested.contains("PAGE"), "\(nested)")
        // A mask's drawing covers nothing, a layer in it included.
        let masked = text { context, size in
            context.draw(Text(verbatim: "PAGE"), at: .zero, anchor: .topLeading)
            context.clipToLayer { mask in
                mask.drawLayer { $0.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rgb(0, 0, 0))) }
            }
        }
        #expect(masked.contains("PAGE"), "\(masked)")
    }

    @Test("A paint that goes beneath what is there, or keeps it, leaves the text")
    func destinationModesKeepText() {
        func total(_ mode: GraphicsContext.BlendMode, layer: Bool) -> String {
            text { context, size in
                context.draw(Text(verbatim: "Total"), at: .zero, anchor: .topLeading)
                context.blendMode = mode
                let all = Path(CGRect(origin: .zero, size: size))
                if layer {
                    context.drawLayer { $0.fill(all, with: .color(.rgb(0, 0, 255))) }
                } else {
                    context.fill(all, with: .color(.rgb(0, 0, 255)))
                }
            }
        }
        for layer in [false, true] {
            #expect(total(.destinationOver, layer: layer).contains("Total"))
            #expect(total(.destinationIn, layer: layer).contains("Total"))
            #expect(!total(.clear, layer: layer).contains("Total"))
            #expect(!total(.normal, layer: layer).contains("Total"))
        }
    }

    @Test("draw(Text, in:) with negative-extent CGRect stamps from minX/minY")
    func drawTextInNegativeExtentRect() {
        let canvas = Canvas { context, _ in
            let rect = CGRect(x: 8, y: 4, width: -6, height: -2)
            context.draw(Text(verbatim: "HI"), in: rect)
        }
        let storage = StateStorage()
        var context = RenderContext(availableWidth: 16, availableHeight: 4)
        var env = context.environment
        env.stateStorage = storage
        context = context.withEnvironment(env)
        let buffer = TUIView.renderToBuffer(canvas, context: context)
        // Standardized rect has minX = 2, minY = 2 (row 1 at unitsPerRow = 2).
        #expect(buffer.lines[1].stripped.dropFirst(2).hasPrefix("HI"), "expected HI at (2, 1), got: \(buffer.lines.map(\.stripped))")
    }
}
