//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageKeysTests.swift
//
//  The Images page's status-bar keys, beside its pane.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
@testable import TUICore

@MainActor
@Suite("The Images page's character keys")
struct ImageKeysTests {
    @MainActor
    private final class Page {
        var settings = ImageDemoSettings()

        var items: [any StatusBarItemProtocol] {
            ImageDemoStatusBar.items(
                settings: Binding(get: { self.settings }, set: { self.settings = $0 }), zoom: .constant(1), back: "back")
        }

        func item(_ key: Character) -> (any StatusBarItemProtocol)? {
            items.first { $0.triggerKey == .character(key) }
        }
    }

    /// The pane draws glyphs again when a charset is chosen there; the keys
    /// changed the charset, and the label, and left the picture in pixels.
    @Test("Choosing a charset by key draws the picture in it, from pixels too", arguments: ["c", "C"])
    func charsetFromPixels(key: Character) {
        KittyGraphics.withSupport(true) {
            let page = Page()
            #expect(page.settings.terminalGraphics, "sanity: drawn in pixels")
            let before = page.settings.charset
            page.item(key)?.execute()
            #expect(page.settings.charset != before)
            #expect(!page.settings.terminalGraphics)
        }
    }

    @Test("Shape matching has a key only while there are glyphs to match")
    func shape() {
        let page = Page()
        KittyGraphics.withSupport(true) {
            #expect(page.item("s") == nil, "drawn in pixels")
            page.settings.terminalGraphics = false
            #expect(page.item("s") != nil, "drawn in glyphs")
        }
        page.settings.terminalGraphics = true
        KittyGraphics.withSupport(false) {
            #expect(page.item("s") != nil, "a terminal with no graphics draws glyphs whatever the setting")
            page.item("s")?.execute()
            #expect(page.settings.shapeAware)
        }
    }
}

#endif
