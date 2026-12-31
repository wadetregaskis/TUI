//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectModifierTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIFoundation
import TUITesting

private struct Item: Identifiable, Sendable {
    let id: String
    let name: String?
}

@MainActor
private final class TypeSelectProbe {
    var optionalSelection: String?
    var requiredSelection: String = "alpha"
    var shortcutHits: [String] = []

    var optionalBinding: Binding<String?> {
        Binding(get: { self.optionalSelection }, set: { self.optionalSelection = $0 })
    }

    var requiredBinding: Binding<String> {
        Binding(get: { self.requiredSelection }, set: { self.requiredSelection = $0 })
    }
}

private let sampleItems = [
    Item(id: "alpha", name: "Alpha"),
    Item(id: "sep", name: nil),
    Item(id: "sigma", name: "Sigma"),
    Item(id: "apricot", name: "Apricot"),
    Item(id: "eclair", name: "Éclair"),
    Item(id: "kilo", name: "Kilo"),
    Item(id: "zulu", name: "Zulu"),
]

@MainActor
@Suite("View.typeSelect modifier")
struct TypeSelectModifierTests {
    @Test("Multi-character burst, diacritic folding, nil skip, and 1s timeout on eventClock")
    func burstFoldingAndTimeout() {
        let probe = TypeSelectProbe()
        let app = TestApp(width: 40, height: 10) {
            Text(probe.optionalSelection ?? "none")
                .focusable()
                .typeSelect(sampleItems, selection: probe.optionalBinding) { $0.name }
        }

        // First character starts at top when selection is nil.
        app.press(.character("a"))
        #expect(probe.optionalSelection == "alpha")

        // Second character continues the burst from the current selection.
        app.press(.character("p"))
        #expect(probe.optionalSelection == "apricot")

        // Advance past the 1s timeout: next key starts a fresh burst after current selection.
        app.advance(by: .milliseconds(1_100))
        app.press(.character("a"))
        #expect(probe.optionalSelection == "alpha")

        // Diacritic and case folding matches Éclair from "ec".
        app.advance(by: .milliseconds(1_100))
        app.press(.character("e"))
        app.press(.character("c"))
        #expect(probe.optionalSelection == "eclair")

        // Items returning nil from text are skipped cleanly.
        app.advance(by: .milliseconds(1_100))
        app.press(.character("s"))
        #expect(probe.optionalSelection == "sigma")
    }

    @Test("Non-optional overload wraps around and ignores unmatched prefixes")
    func nonOptionalWrapAndUnmatched() {
        let probe = TypeSelectProbe()
        probe.requiredSelection = "kilo"
        let app = TestApp(width: 40, height: 10) {
            Text(probe.requiredSelection)
                .focusable()
                .typeSelect(sampleItems, selection: probe.requiredBinding) { $0.name }
        }

        // "a" wraps past "zulu" and skips nil-named "sep".
        app.press(.character("a"))
        #expect(probe.requiredSelection == "alpha")

        // Unmatched prefix leaves the non-optional selection unchanged.
        app.advance(by: .milliseconds(1_100))
        app.press(.character("q"))
        #expect(probe.requiredSelection == "alpha")
    }

    @Test("Suppresses bare-key shortcuts when enabled and passes them through when disabled")
    func shortcutSuppressionAndDisabled() {
        for disabled in [false, true] {
            let probe = TypeSelectProbe()
            let app = TestApp(width: 40, height: 10) {
                VStack {
                    Text(probe.optionalSelection ?? "none")
                        .focusable()
                        .typeSelect(sampleItems, selection: probe.optionalBinding) { $0.name }
                        .typeSelectDisabled(disabled)
                    Button("Kill") { probe.shortcutHits.append("k") }
                        .keyboardShortcut("k", modifiers: [])
                    Button("Extra") { probe.shortcutHits.append("x") }
                        .keyboardShortcut("x", modifiers: [])
                }
            }

            app.press(.character("k"))
            #expect(probe.shortcutHits == (disabled ? ["k"] : []))
            #expect(probe.optionalSelection == (disabled ? nil : "kilo"))

            // Mid-burst unmatched key is consumed when enabled, passed through when disabled.
            app.press(.character("x"))
            #expect(probe.shortcutHits == (disabled ? ["k", "x"] : []))
            #expect(probe.optionalSelection == (disabled ? nil : "kilo"))
        }
    }
}
