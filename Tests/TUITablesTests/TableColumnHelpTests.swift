//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnHelpTests.swift
//
//  A column's help (`TableColumnContent.help(_:)`): a tooltip on its title in
//  the header under the pointer, and for the help key once the keyboard has
//  picked the column.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUIApp
@testable import TUIAppTestSupport
import TUITables
import TUITesting

private struct Moon: Identifiable {
    let id: Int
    let name: String
    let planet: String
}

private struct ColumnHelpApp: App {
    var disabled = false

    var body: some Scene {
        WindowGroup {
            Table([Moon(id: 1, name: "Phobos", planet: "Mars"), Moon(id: 2, name: "Io", planet: "Jupiter")]) {
                TableColumn("Name", value: \.name)
                TableColumn("Planet", value: \.planet)
                    .help("PLANET-HELP")
            }
            .disabled(disabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tooltipDelay(0.1)
        }
        .mouseSupport(.full)
    }
}

@MainActor
@Suite("A table column's help")
struct TableColumnHelpTests {
    @MainActor
    final class Driver {
        let app: TestApp
        private(set) var now: Int64 = 0

        init(disabled: Bool = false) {
            app = TestApp(ColumnHelpApp(disabled: disabled), width: 60, height: 14)
            step()
        }

        func step() {
            now += 16_666_667
            app.frame(atNanos: now)
        }

        func run(forSeconds seconds: Double) {
            let end = now + Int64(seconds * 1_000_000_000)
            while now < end { step() }
        }

        func shows(_ text: String) -> Bool { app.screen.lines.contains { $0.contains(text) } }

        /// Where the header shows `title`: its first line that does.
        func header(_ title: String) throws -> CellPoint {
            try #require(app.screen.locations(of: title).min { $0.y < $1.y }, "\(title) in \(app.screen)")
        }

        func key(_ event: KeyEvent) {
            app.send(event)
            step()
        }

        func move(to point: CellPoint) {
            app.send(MouseEvent(button: .none, phase: .moved, x: point.x, y: point.y))
        }
    }

    @Test("Resting on a column's title shows its help, beneath the title; another title's shows nothing")
    func hoverShowsTheColumnsHelp() throws {
        let driver = Driver()
        let planet = try driver.header("Planet")
        driver.move(to: CellPoint(x: planet.x + 1, y: planet.y))
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("PLANET-HELP"), "\(driver.app.screen)")
        let help = try #require(driver.app.screen.locations(of: "PLANET-HELP").first)
        #expect(help.y > planet.y, "beneath the title")
        #expect(abs(help.x - planet.x) <= 2, "at the column, not the table's left: \(help.x), \(planet.x)")

        let name = try driver.header("Name")
        driver.move(to: CellPoint(x: name.x + 1, y: name.y))
        driver.run(forSeconds: 0.5)
        #expect(!driver.shows("PLANET-HELP"), "\(driver.app.screen)")
    }

    @Test("A disabled table's column titles still show their help")
    func disabledTableShowsColumnHelp() throws {
        let driver = Driver(disabled: true)
        let planet = try driver.header("Planet")
        driver.move(to: CellPoint(x: planet.x + 1, y: planet.y))
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("PLANET-HELP"), "\(driver.app.screen)")
    }

    @Test("With the column picked by the keyboard, the help key shows its help")
    func helpKeyShowsThePickedColumnsHelp() throws {
        let driver = Driver()
        // ⌃K picks the first column, → the next.
        driver.key(KeyEvent(key: .character("k"), ctrl: true))
        driver.key(KeyEvent(key: .right))
        driver.key(KeyEvent(key: .character("?")))
        driver.run(forSeconds: 0.2)
        #expect(driver.shows("PLANET-HELP"), "\(driver.app.screen)")
        // Back to the first column, which has none.
        driver.key(KeyEvent(key: .left))
        driver.run(forSeconds: 0.2)
        #expect(!driver.shows("PLANET-HELP"), "\(driver.app.screen)")
    }
}
