//  🖥️ TUI — A Terminal UI framework for Swift
//  ExampleStrings.swift
//
//  Created by LAYERED.work
//  License: MIT

/// The example app's localized strings, keyed by language code then by
/// dot-notation string key. Registered with the shared `LocalizationService`
/// at startup (see `registerExampleLocalizations()`), and looked up via `L(_:)`.
///
/// Only English needs to be complete; any key missing from another language
/// falls back to English, then to the key itself.
enum ExampleStrings {
    static let translations: [String: [String: String]] = {
        let base: [String: [String: String]] = [
            "en": en, "de": de, "fr": fr, "it": it, "es": es, "zh": zh, "ja": ja,
        ]
        let fragments: [[String: [String: String]]] = [
            base, g1, g2, g3, g4, g5, g6, g7, g8, g9, g10, g11, g12, g13, g14, g15, g16, g17, g18, g19, g20, g21, g22, gFiles,
            gUndo, g23, g24, g25, g26, g27, g28, g29, g30, g31,
        ]
        var result: [String: [String: String]] = [:]
        for fragment in fragments {
            for (lang, table) in fragment {
                result[lang, default: [:]].merge(table) { _, new in new }
            }
        }
        return result
    }()
}
