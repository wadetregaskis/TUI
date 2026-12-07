//  🖥️ TUI — A Terminal UI framework for Swift
//  CurveEditorLocaleTests.swift
//
//  The curve editors' default titles are TUI's words, in the language a
//  subtree's `\.locale` names, as the gradient editor's is: they were English
//  literals in no table (the 1.0 translations audit, L1 and L2).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
@testable import TUICurveEditors
import TUIImage

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("The curve editors' titles follow a locale", .rendersEnglishUI)
struct CurveEditorLocaleTests {
    private func drawn(_ view: some View) -> String {
        renderToBuffer(view, context: makeRenderContext(width: 90, height: 60)).lines.map(\.stripped)
            .joined(separator: "\n")
    }

    private let german = Locale(identifier: "de")

    @Test("The tone curve panel's default title is TUI's words for tone curve")
    func toneCurve() {
        let panel = ToneCurveEditorPanel(
            stops: .constant([.init(at: 0, to: .rgb(0, 0, 0)), .init(at: 1, to: .rgb(255, 255, 255))]),
            isPresented: .constant(true))
        let english = drawn(panel)
        #expect(english.contains("Tone curve"), "\(english.prefix(300))")
        let text = drawn(panel.environment(\.locale, german))
        #expect(text.contains("Farbtonkurve"), "de.json's curveEditor.toneCurve: \(text.prefix(300))")
        #expect(!text.contains("Tone curve"), "no English title: \(text.prefix(300))")
    }

    @Test("The channel curves panel's default title is TUI's words for channel curves")
    func channelCurves() {
        let panel = ChannelCurveEditorPanel(channels: .constant(.identity), isPresented: .constant(true))
        let english = drawn(panel)
        #expect(english.contains("Channel curves"), "\(english.prefix(300))")
        let text = drawn(panel.environment(\.locale, german))
        #expect(text.contains("Kanalkurven"), "de.json's curveEditor.channelCurves: \(text.prefix(300))")
        #expect(!text.contains("Channel curves"), "no English title: \(text.prefix(300))")
    }

    @Test("A title the app gives is drawn as given")
    func givenTitle() {
        let panel = ChannelCurveEditorPanel("Levels" as String, channels: .constant(.identity), isPresented: .constant(true))
            .environment(\.locale, german)
        #expect(drawn(panel).contains("Levels"))
    }
}
