//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorEditorInterpolatedTitleLocaleTests.swift
//
//  Verifies ColorPickerPanel and GradientEditorPanel format interpolated
//  titles in the subtree locale.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIColorPicker
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("Colour editor interpolated title locale", .rendersEnglishUI)
struct ColorEditorInterpolatedTitleLocaleTests {
    @Test("ColorPickerPanel and GradientEditorPanel format interpolated titles in subtree locale")
    func panelInterpolatedTitlesFollowSubtreeLocale() {
        let value = 1.5
        let colorPanel = ColorPickerPanel(
            "Count: \(value)", selection: .constant(.rgb(10, 20, 30)), isPresented: .constant(true)
        )
        .environment(\.locale, Locale(identifier: "de_DE"))
        let colorText = renderToBuffer(colorPanel, context: makeRenderContext(width: 80, height: 45))
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(colorText.contains("1,5"), "ColorPickerPanel ignored de_DE locale:\n\(colorText.prefix(300))")

        let gradientPanel = GradientEditorPanel(
            "Count: \(value)", gradient: .constant(Gradient(colors: [.red, .blue])), isPresented: .constant(true)
        )
        .environment(\.locale, Locale(identifier: "de_DE"))
        let gradientText = renderToBuffer(gradientPanel, context: makeRenderContext(width: 80, height: 55))
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(gradientText.contains("1,5"), "GradientEditorPanel ignored de_DE locale:\n\(gradientText.prefix(300))")
    }
}
