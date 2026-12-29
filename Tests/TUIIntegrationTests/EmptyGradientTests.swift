//  🖥️ TUI — A Terminal UI framework for Swift
//  EmptyGradientTests.swift
//
//  A gradient of no colours draws nothing, as in SwiftUI, wherever it is
//  given as a style; it was a solid black.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUITesting

@MainActor
@Suite("A gradient of no colours")
struct EmptyGradientTests {
    /// Each kind of gradient, of no colours.
    private static let styles: [(String, AnyShapeStyle)] = {
        let none = Gradient(colors: [])
        return [
            ("linear", AnyShapeStyle(LinearGradient(gradient: none, startPoint: .leading, endPoint: .trailing))),
            ("radial", AnyShapeStyle(RadialGradient(gradient: none, center: .center, startRadius: 0, endRadius: 5))),
            ("angular", AnyShapeStyle(AngularGradient(gradient: none, center: .center))),
            ("elliptical", AnyShapeStyle(EllipticalGradient(gradient: none))),
        ]
    }()

    /// The backgrounds of `content`'s cells, drawn 6 × 2.
    private func grounds(_ content: some View) -> [TestScreen.CellStyle.Colour?] {
        let app = TestApp(width: 6, height: 2) { content }
        return (0..<12).map { app.screen.style(at: CellPoint(x: $0 % 6, y: $0 / 6))?.background }
    }

    @Test("It fills nothing, behind a text and as a shape")
    func fillsNothing() {
        for (name, style) in Self.styles {
            #expect(grounds(Text("ab").background(style)) == grounds(Text("ab")), "\(name)")
            let shape = TestApp(width: 6, height: 2) { Rectangle().fill(style) }
            let isBlank = shape.screen.text.allSatisfy(\.isWhitespace)
            #expect(isBlank, "\(name): \(shape.screen)")
            #expect(grounds(Rectangle().fill(style)) == grounds(Text(verbatim: " ")), "\(name)")
        }
    }

    @Test("On a canvas it leaves what is there")
    func onACanvas() {
        func canvas(fills: Bool) -> some View {
            Canvas { context, size in
                let all = Path(CGRect(origin: .zero, size: size))
                context.fill(all, with: .color(.red))
                if fills {
                    context.fill(
                        all, with: .linearGradient(Gradient(colors: []), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
                }
            }
            .frame(width: 6, height: 2)
        }
        let filled = TestApp(width: 6, height: 2) { canvas(fills: true) }
        let plain = TestApp(width: 6, height: 2) { canvas(fills: false) }
        #expect(filled.screen.styledLines == plain.screen.styledLines)
    }
}
