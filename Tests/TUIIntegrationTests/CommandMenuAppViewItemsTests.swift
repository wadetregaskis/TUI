//  🖥️ TUI — A Terminal UI framework for Swift
//  CommandMenuAppViewItemsTests.swift
//
//  A menu of the menu bar whose items are a view of the app's own — under
//  modifiers, erased into an `AnyView` — is that view's items, as it is
//  written inline: as wide as its widest item, under its title, an inline
//  picker's label hidden where it was hidden. Until then such a view was one
//  item, drawn as wide as the window from its left edge, its inline picker
//  drawing its own label and separators.
//
//  Here rather than beside the menu bar's own tests because it takes the
//  pickers too.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICommands
@testable import TUIFoundation
import TUIPickers
import TUITesting
@testable import TUITestSupport

/// A test-local environment value, set round the items as an app sets one.
private struct ItemsNoteKey: EnvironmentKey {
    static let defaultValue = "unset"
}

extension EnvironmentValues {
    fileprivate var itemsNote: String {
        get { self[ItemsNoteKey.self] }
        set { self[ItemsNoteKey.self] = newValue }
    }
}

/// A Speed menu's items: an inline picker, its label hidden, and a button
/// that shows its key.
private struct SpeedItems: View {
    @Environment(\.itemsNote) private var note

    var body: some View {
        Picker("Speed", selection: .constant(1)) {
            ForEach(1...3, id: \.self) { speed in
                Text("×\(speed)").tag(speed)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        Button("Play Faster \(note)") {}
            .keyboardShortcutHint(KeyboardShortcut("f", modifiers: []))
    }
}

/// A Speed menu of the picker alone, in a view of the app's own whose body is
/// that one view.
private struct PaceItems: View {
    var body: some View {
        Picker("Speed", selection: .constant(1)) {
            ForEach(1...3, id: \.self) { speed in
                Text("×\(speed)").tag(speed)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// How the items are handed to the menu (internal: a test argument).
enum MenuItemsWrapping: Sendable {
    case bare, modified, erased, erasedModified, pickerAlone
}

private struct SpeedMenuApp: App {
    var wrapping = MenuItemsWrapping.erasedModified

    var body: some Scene {
        WindowGroup { Text("PAGE") }
            .commandsRemoved()
            .commands {
                CommandMenu("Game") { Button("New Game") {} }
                CommandMenu("Speed") { items }
            }
    }

    @ViewBuilder private var items: some View {
        switch wrapping {
        case .bare: SpeedItems()
        case .modified: SpeedItems().environment(\.itemsNote, "set")
        case .erased: AnyView(SpeedItems())
        case .erasedModified:
            AnyView(SpeedItems().environment(\.itemsNote, "set").environment(\.isEnabled, true))
        case .pickerAlone: AnyView(PaceItems().environment(\.itemsNote, "set"))
        }
    }
}

@MainActor
@Suite("A menu bar's menu whose items are a view of the app's own")
struct CommandMenuAppViewItemsTests {
    /// The open Speed menu: the screen's lines, the column its border starts
    /// at, and its lines inside the border, trimmed, a separator as `-`.
    private struct OpenMenu {
        var screen: [String]
        var left: Int
        var width: Int
        var items: [String]
    }

    private func openSpeedMenu(
        _ wrapping: MenuItemsWrapping, width: Int = 80, height: Int = 20
    ) throws -> OpenMenu {
        let app = TestApp(SpeedMenuApp(wrapping: wrapping), width: width, height: height)
        var now: Int64 = 16_666_667
        app.frame(atNanos: now)
        app.send(KeyEvent(key: .character("s"), alt: true))
        now += 16_666_667
        app.frame(atNanos: now)
        let screen = app.screen.lines
        // The menu's top border is the first line under the bar that opens with
        // a corner.
        let top = try #require(screen.dropFirst().first { $0.contains("┌") || $0.contains("╭") }, "\(screen)")
        let corner = try #require(top.firstIndex { $0 == "┌" || $0 == "╭" })
        let end = try #require(top.lastIndex { $0 == "┐" || $0 == "╮" })
        let left = top.distance(from: top.startIndex, to: corner)
        let width = top.distance(from: corner, to: end) + 1
        let items = screen.compactMap { line -> String? in
            let cells = Array(line)
            guard cells.count > left + width - 1, cells[left] == "│", cells[left + width - 1] == "│" else { return nil }
            let inside = String(cells[(left + 1)..<(left + width - 1)]).trimmingCharacters(in: .whitespaces)
            return !inside.isEmpty && inside.allSatisfy { $0 == "─" } ? "-" : inside
        }
        return OpenMenu(screen: screen, left: left, width: width, items: items)
    }

    /// The column the Speed title starts at in the bar.
    private func titleColumn(_ menu: OpenMenu) throws -> Int {
        let range = try #require(menu.screen[0].range(of: "Speed"), "\(menu.screen[0])")
        return menu.screen[0].distance(from: menu.screen[0].startIndex, to: range.lowerBound)
    }

    @Test(
        "Its items are the view's items, however it is handed over",
        arguments: [MenuItemsWrapping.bare, .modified, .erased, .erasedModified])
    func itemsAreTheViewsItems(_ wrapping: MenuItemsWrapping) throws {
        let menu = try openSpeedMenu(wrapping)
        let note = wrapping == .bare || wrapping == .erased ? "unset" : "set"
        // The picker is a section of the menu, set off from the button by its
        // rule, as a macOS menu sets one off; none at the menu's top.
        #expect(menu.items == ["✓ ×1", "×2", "×3", "-", "Play Faster \(note) F"], "\(menu.screen)")
    }

    @Test(
        "It opens under its title, as wide as its widest item",
        arguments: [MenuItemsWrapping.bare, .modified, .erased, .erasedModified])
    func opensUnderItsTitleAtItsWidth(_ wrapping: MenuItemsWrapping) throws {
        let menu = try openSpeedMenu(wrapping)
        #expect(menu.width < 40, "not as wide as the window: \(menu.screen)")
        #expect(abs(menu.left - (try titleColumn(menu))) <= 2, "under its title: \(menu.screen)")
    }

    @Test("A view of the app's own whose body is an inline picker alone is its options, no rule above or below")
    func pickerAlone() throws {
        for (width, height) in [(80, 20), (120, 40)] {
            let menu = try openSpeedMenu(.pickerAlone, width: width, height: height)
            #expect(menu.items == ["✓ ×1", "×2", "×3"], "\(width)×\(height): \(menu.screen)")
        }
    }
}
