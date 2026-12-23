//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomBorderTests.swift
//
//  The Theme page's custom border: the keys that choose another, and what its
//  fields take.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The Theme page's custom border")
struct CustomBorderTests {
    /// The Example on the Theme page, with its Stars border on.
    private func starred() throws -> TestApp {
        let app = TestApp(ExampleApp(), width: 160, height: 200)
        app.press(.character("t"))
        try app.click("page.theme.borderStars")
        #expect(app.screen.contains("****"), "sanity: drawn in stars: \(app.screen)")
        return app
    }

    /// A custom border is laid over the built-in ones, so stepping through
    /// those alone changed nothing on the screen.
    @Test("F3 goes on to a built-in border")
    func nextBorder() throws {
        let app = try starred()
        app.press(.f3)
        #expect(!app.screen.contains("****"), "\(app.screen)")
    }

    @Test("So do b and B on the Containers page, whose bar names the border drawn", arguments: ["b", "B"])
    func containersPage(key: Character) throws {
        let app = try starred()
        app.press(.escape)
        app.press(.character("3"))
        #expect(app.screen.contains("page.containers.info"), "sanity: on the Containers page: \(app.screen)")
        #expect(app.screen.contains("****"), "sanity: in stars there too: \(app.screen)")
        #expect(app.screen.contains("Custom"), "the border drawn: \(app.screen)")
        app.press(.character(key))
        #expect(!app.screen.contains("****"), "\(app.screen)")
        #expect(!app.screen.contains("Custom"), "the border drawn: \(app.screen)")
    }

    // MARK: - The fields

    @MainActor
    private final class Styling {
        var value = ExampleStyling()
    }

    /// The border after `keys` are typed into the page's │ field, which holds
    /// a `|`; `nil` when none was made.
    private func border(typing text: String, atTheStart: Bool = false) throws -> BorderStyle? {
        let styling = Styling()
        let app = TestApp(width: 160, height: 300) {
            ThemePage(
                palette: .constant(CustomizablePalette(from: PaletteRegistry.all[0])),
                styling: Binding(get: { styling.value }, set: { styling.value = $0 }))
        }
        // The fields are labelled by the pieces they are, each over its own.
        let lines = app.screen.lines
        let row = try #require(lines.firstIndex { $0.filter { $0 != " " } == "┌┐└┘─│" }, "\(app.screen)")
        let label = try #require(lines[row].firstIndex(of: "│"))
        app.click(at: CellPoint(x: lines[row].distance(from: lines[row].startIndex, to: label), y: row + 1))
        app.press(atTheStart ? .home : .end)
        app.type(text)
        return styling.value.customBorder
    }

    @Test("A character typed into a field takes its place", arguments: [false, true])
    func typed(atTheStart: Bool) throws {
        #expect(try border(typing: "x", atTheStart: atTheStart)?.vertical == "x")
    }

    /// A border is a cell thick: two cells' worth put every walled row out.
    @Test("A character two cells wide is not taken", arguments: ["木", "🌲"])
    func wide(character: String) throws {
        let vertical = try border(typing: character)?.vertical
        #expect(vertical == nil || vertical == "|", "\(String(describing: vertical))")
        #expect(try border(typing: character + "x")?.vertical == "x", "and the next is")
    }
}

#endif
