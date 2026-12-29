//  🖥️ TUI — A Terminal UI framework for Swift
//  TableCutTextTests.swift
//
//  A table's cells and titles that are cut to their columns show the whole of
//  themselves as tooltips.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUITables
import TUITesting

private struct Process: Identifiable {
    let id: Int
    let command: String
}

private let processes = (0..<30).map { Process(id: $0, command: "p\($0) /usr/libexec/daemon --config") }

private let rest = Duration.milliseconds(700)

@MainActor
@Suite("A table's cut cells show the whole of themselves as tooltips")
struct TableCutTextTests {
    /// What a cell is made of.
    enum Cell: CaseIterable {
        case string, text, view, bold
    }

    private func app(
        _ cell: Cell = .string, lineLimit: Int = 1, rows: [Process] = processes, typeSelect: Bool = true
    ) -> TestApp {
        TestApp(width: 44, height: 12) {
            table(cell, lineLimit: lineLimit, rows: rows)
                .typeSelectDisabled(!typeSelect)
        }
    }

    @ViewBuilder
    private func table(_ cell: Cell, lineLimit: Int, rows: [Process]) -> some View {
        let selection = Binding<Int?>.constant(nil)
        switch cell {
        case .string:
            Table(rows, selection: selection) {
                TableColumn("The whole command line", value: \.command).width(14).lineLimit(lineLimit)
                TableColumn("PID") { Text("\($0.id)") }.width(4)
            }
        case .text:
            Table(rows, selection: selection) {
                TableColumn("The whole command line") { Text($0.command) }.width(14).lineLimit(lineLimit)
                TableColumn("PID") { Text("\($0.id)") }.width(4)
            }
        case .view:
            Table(rows, selection: selection) {
                TableColumn("The whole command line") { row in HStack { Text(row.command).lineLimit(lineLimit) } }
                    .width(14).lineLimit(lineLimit)
                TableColumn("PID") { Text("\($0.id)") }.width(4)
            }
        case .bold:
            Table(rows, selection: selection) {
                TableColumn("The whole command line", value: \.command).width(14).lineLimit(lineLimit)
                TableColumn("PID") { Text("\($0.id)") }.width(4)
            }
            .bold()
        }
    }

    private func place(of text: String, in app: TestApp) throws -> CellPoint {
        try #require(app.screen.location(of: text), "\(app.screen)")
    }

    @Test("Under the pointer, whatever the cell is, on one line or two", arguments: Cell.allCases, [1, 2])
    func pointer(cell: Cell, lineLimit: Int) throws {
        let app = app(cell, lineLimit: lineLimit)
        // Served from the rows' memo by now, where it keeps them.
        app.advance(by: rest)
        let command = "/usr/libexec/daemon --config"
        for name in ["p1 ", "p3 "] {
            // The last one's panel covers rows until the pointer leaves it.
            app.hover(at: try self.place(of: "PID", in: app))
            app.advance(by: .milliseconds(50))
            app.hover(at: try place(of: name, in: app))
            app.advance(by: rest)
            #expect(app.screen.contains("\(name)\(command)"), "\(app.screen)")
        }
        app.hover(at: try self.place(of: "PID", in: app))
        app.advance(by: rest)
        #expect(!app.screen.contains("/usr/libexec/daemon --config"), "\(app.screen)")
    }

    @Test("A title too, where its column has no help")
    func title() throws {
        let app = app()
        app.hover(at: try place(of: "The whole", in: app))
        app.advance(by: rest)
        #expect(app.screen.contains("The whole command line"), "\(app.screen)")

        let helped = TestApp(width: 44, height: 12) {
            Table(processes) {
                TableColumn("The whole command line", value: \.command).width(14).help(Text("HELP"))
            }
        }
        helped.hover(at: try place(of: "The whole", in: helped))
        helped.advance(by: rest)
        #expect(helped.screen.contains("HELP") && !helped.screen.contains("The whole command line"), "\(helped.screen)")
    }

    @Test("Part-way through typing a row's name, the help key is a typed character, as every other is")
    func typeSelectKeepsTheHelpKeyWhileTyping() {
        let rows = processes + [Process(id: 30, command: "z?"), Process(id: 31, command: "z! /usr/libexec/daemon --config")]
        let app = app(rows: rows)
        app.press(.down)
        app.type("z")
        app.type("?")
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains("/usr/libexec/daemon --config") && app.screen.contains("z?"), "\(app.screen)")
        // A pause ends the name: on the next cut row the key is help's again.
        app.advance(by: .seconds(2))
        app.press(.down)
        app.press(.character("?"))
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("z! /usr/libexec/daemon --config"), "\(app.screen)")
    }

    @Test("On a row that is shown whole, the help key finds a row by its name")
    func typeSelectHasTheHelpKeyOnAWholeRow() {
        let rows = [Process(id: 0, command: "whole"), Process(id: 1, command: "? this one has a long name")]
        let app = app(rows: rows)
        app.press(.home)
        app.press(.character("?"))
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains("? this one has a long name"), "\(app.screen)")
        // It moved to the second row, which is cut.
        app.advance(by: .seconds(2))
        app.press(.character("?"))
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("? this one has a long name"), "\(app.screen)")
    }

    @Test("The help key shows the row of a list the keyboard is on", arguments: [true, false])
    func listRow(typeSelect: Bool) {
        let app = TestApp(width: 24, height: 12) {
            List(processes) { Text($0.command).lineLimit(1) }
                .typeSelectDisabled(!typeSelect)
        }
        app.press(.down)
        #expect(app.press(.character("?")), "\(app.screen)")
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("p1 /usr/libexec") && app.screen.contains("--config"), "\(app.screen)")
    }

    @Test("The help key shows the row the keyboard is on, and follows it", arguments: [true, false])
    func helpKey(typeSelect: Bool) {
        let app = app(typeSelect: typeSelect)
        app.press(.down)
        #expect(app.press(.character("?")), "\(app.screen)")
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("p1 /usr/libexec/daemon --config"), "\(app.screen)")
        app.press(.down)
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("p2 /usr/libexec/daemon --config"), "\(app.screen)")
        app.press(.character("?"))
        app.advance(by: .milliseconds(50))
        #expect(!app.screen.contains("/usr/libexec/daemon --config"), "\(app.screen)")
    }

    @Test("Scrolled, the cell under the pointer is the one shown, and a cell shown whole shows none")
    func scrolled() throws {
        let app = app()
        let place = try place(of: "p1 ", in: app)
        app.scroll(.down, by: 2, at: place)
        app.advance(by: rest)
        let name = String(Array(app.screen.lines[place.y])[place.x...].prefix { $0 != " " })
        #expect(name != "p1", "precondition: it scrolled")
        app.hover(at: place)
        app.advance(by: rest)
        #expect(app.screen.contains("\(name) /usr/libexec/daemon --config"), "\(app.screen)")

        let short = self.app(rows: [Process(id: 0, command: "launchd")])
        short.hover(at: try self.place(of: "launchd", in: short))
        short.advance(by: rest)
        #expect(short.screen.lines.filter { $0.contains("launchd") }.count == 1, "\(short.screen)")
    }

    @Test("Escape sequences in a row's data do not reach the tooltip")
    func sanitised() throws {
        let app = app(rows: [Process(id: 0, command: "\u{1B}[31mroses are red\u{1B}[0m, violets")])
        app.hover(at: try place(of: "roses", in: app))
        app.advance(by: rest)
        #expect(app.screen.contains("roses are red, violets"), "\(app.screen)")
    }
}
