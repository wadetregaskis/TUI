//  🖥️ TUI — A Terminal UI framework for Swift
//  TransliteratedChromeTests.swift
//
//  Under `TUI_PLAIN_TEXT=transliterate` the strings the framework draws without
//  a `Text` — a tab's title and badge, a list's empty placeholder and badges, a
//  spinner's label, a stepper's read-out — are spelled in ASCII as a `Text`'s
//  words are, and measured spelled. And a headless app spells them too.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUINumericControls
import TUITabs
@testable import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("Framework strings under transliteration")
struct TransliteratedChromeTests {
    private func drawn(_ view: some View, width: Int = 40, height: Int = 8) -> String {
        let context = makeRenderContext(width: width, height: height) { environment, _ in
            environment.textSpelling = .ascii(.standard)
        }
        return renderToBuffer(view, context: context).lines.map(\.stripped).joined(separator: "\n")
    }

    /// The bar draws its keys itself, so they were never spelled, and folded at
    /// output each symbol came out a blank: `⌃Q 退出` read ` Q tui chu`.
    @Test("A status bar item's key is spelled: ⌃ as a caret, the other modifiers by name")
    func statusBarKeys() {
        let line = drawn(
            StatusBar(
                items: [
                    StatusBarItem(shortcut: "⌃Q", label: "quit"),
                    StatusBarItem(shortcut: "⌥F", label: "find"),
                    StatusBarItem(shortcut: "⇧⇥", label: "back"),
                    StatusBarItem(shortcut: "⌘S", label: "save"),
                ],
                style: .compact),
            width: 100, height: 1)
        #expect(line.contains("^Q quit"), "\(line)")
        #expect(line.contains("Alt-F find"), "\(line)")
        #expect(line.contains("Shift-Tab back"), "\(line)")
        #expect(line.contains("Cmd-S save"), "\(line)")
    }

    #if canImport(Darwin)
        @Test("A tab's title and badge, drawn by the strip, are spelled and the chip fits them")
        func tabTitle() {
            let lines = drawn(
                TabView(selection: .constant(0)) {
                    Tab("你好", value: 0) { Text(verbatim: "body") }.badge("新")
                    Tab("Мир", value: 1) { Text(verbatim: "other") }
                }
                .tabViewStyle(.compact))
            #expect(lines.contains("ni hao xin"), "\(lines)")
            #expect(lines.contains("Mir"), "\(lines)")
        }

        @Test("A list's empty placeholder and a row's badge are spelled")
        func listStrings() {
            let selection = Binding<String?>.constant(nil)
            let empty = drawn(List(selection: selection) { EmptyView() }.listEmptyPlaceholder("Пусто"))
            #expect(empty.contains("Pusto"), "\(empty)")
            let badged = drawn(List { Text(verbatim: "row").badge("新") })
            #expect(badged.contains("xin"), "\(badged)")
        }

        @Test("A spinner's label and a stepper's read-out are spelled")
        func spinnerAndStepper() {
            let spinner = drawn(Spinner("Загрузка"))
            #expect(spinner.contains("Zagruzka"), "\(spinner)")
            let stepper = drawn(Stepper("n", value: .constant(5), in: 0...9).stepperValueText("пять"))
            #expect(stepper.contains("pyat"), "\(stepper)")
        }

        @Test("A headless app spells text when its root asks, as the app runner's does")
        func headless() {
            let app = TestApp(width: 30, height: 3) { Text(verbatim: "你好 🙂") }
            app.headless.configureEnvironment { $0.spellTextInASCII() }
            #expect(app.screen.contains("ni hao :)"))
        }

        private struct UkrainianSceneApp: App {
            init() {}
            var body: some Scene {
                WindowGroup {
                    Button("Галина") {}
                        .help("Галина")
                        .environment(\.tooltipTrigger, .always)
                }
                .environment(\.locale, Locale(identifier: "uk"))
            }
        }

        @Test("A scene's .environment(\\.locale, ...) governs ASCII transliteration for content and bar chrome")
        func sceneLocaleTransliteration() {
            let harness = RenderLoopHarness()
            harness.terminal.size = (60, 10)
            let loop = harness.loop(UkrainianSceneApp())
            loop.textRespelling = .all
            _ = loop.render()
            _ = loop.render()
            let lines = loop.diffWriter.shownLines.map(\.stripped).joined(separator: "\n")
            #expect(lines.contains("Halyna"), "scene should use Ukrainian transliteration:\n\(lines)")
            #expect(!lines.contains("Galina"), "scene leaked standard/Russian transliteration:\n\(lines)")
        }
    #endif
}
