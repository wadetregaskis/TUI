//  🖥️ TUI — A Terminal UI framework for Swift
//  CurveEditorInterpolatedTitleLocaleTests.swift
//
//  Verifies ToneCurveEditorPanel and ChannelCurveEditorPanel format
//  interpolated titles in the subtree locale.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICurveEditors
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Curve editor interpolated title locale", .rendersEnglishUI)
struct CurveEditorInterpolatedTitleLocaleTests {
    @Test("ToneCurveEditorPanel and ChannelCurveEditorPanel format interpolated titles in subtree locale")
    func curvePanelsInterpolatedTitlesFollowSubtreeLocale() {
        let value = 1.5
        let tonePanel = ToneCurveEditorPanel(
            "Count: \(value)",
            stops: .constant([.init(at: 0, to: .black), .init(at: 1, to: .white)]),
            isPresented: .constant(true)
        )
        .environment(\.locale, Locale(identifier: "de_DE"))
        let toneText = renderToBuffer(tonePanel, context: makeRenderContext(width: 90, height: 60))
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(toneText.contains("1,5"), "ToneCurveEditorPanel ignored de_DE locale:\n\(toneText.prefix(300))")

        let channelPanel = ChannelCurveEditorPanel(
            "Count: \(value)", channels: .constant(.identity), isPresented: .constant(true)
        )
        .environment(\.locale, Locale(identifier: "de_DE"))
        let channelText = renderToBuffer(channelPanel, context: makeRenderContext(width: 90, height: 60))
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(channelText.contains("1,5"), "ChannelCurveEditorPanel ignored de_DE locale:\n\(channelText.prefix(300))")
    }
}
