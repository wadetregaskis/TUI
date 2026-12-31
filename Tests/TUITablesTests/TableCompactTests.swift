//  🖥️ TUI — A Terminal UI framework for Swift
//  TableCompactTests.swift
//
//  A table in a horizontally compact size class keeps its header and as many
//  columns as fit: the sort column first, then by the app's priority, then
//  from the left, the first column cut to its room before any other gives way,
//  and alone only where not even one other fits (owner ruling COMPACT-TABLE-1,
//  2026-12-09). SwiftUI's on iPhone shows its first column alone, with no
//  header (decisions B3). Copy still copies every column.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUITables
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("A table in a compact size class keeps the columns that fit")
struct TableCompactTests {
    private struct Planet: Identifiable, Sendable {
        let id: Int
        let name: String
        let type: String
        let moons: String
        let orbit: String
    }

    private static let planets = [
        Planet(id: 0, name: "Mercury the swift messenger", type: "Rocky", moons: "None", orbit: "88 days"),
        Planet(id: 1, name: "Earth", type: "Rocky", moons: "Luna", orbit: "365 days"),
    ]

    /// Name, Type, Moons and Orbit, the last three 8, 8 and 10 cells wide.
    /// Beside a name of 20 cells and 2 between columns, the three need 30, 40
    /// and 52 cells.
    private func lines(
        _ sizeClass: UserInterfaceSizeClass = .compact, width: Int, nameWidth: Int? = nil,
        moonsPriority: Double = 0, sortedByOrbit: Bool = false
    ) -> [String] {
        let sortOrder = sortedByOrbit ? [KeyPathComparator(\Planet.orbit)] : []
        return renderToBuffer(
            Table(Self.planets, sortOrder: .constant(sortOrder)) {
                if let nameWidth {
                    TableColumn("Name", value: \Planet.name).width(nameWidth)
                } else {
                    TableColumn("Name", value: \Planet.name)
                }
                TableColumn("Type", value: \Planet.type).width(8)
                TableColumn("Moons", value: \Planet.moons).width(8).compactPriority(moonsPriority)
                TableColumn("Orbit", value: \Planet.orbit).width(10)
            }
            .environment(\.horizontalSizeClass, sizeClass),
            context: makeRenderContext(width: width, height: 8)
        ).lines.map(\.stripped)
    }

    /// The headers drawn, in their order on the header's line.
    private func headers(_ drawn: [String]) -> [String] {
        let line = drawn.first { $0.contains("Name") } ?? ""
        return ["Name", "Type", "Moons", "Orbit"]
            .compactMap { title in line.range(of: title).map { (title, $0.lowerBound) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    @Test("Wide enough for every column, a compact table draws them all, as a regular one does")
    func wideEnough() {
        #expect(headers(lines(width: 64)) == ["Name", "Type", "Moons", "Orbit"] as [String])
        #expect(headers(lines(.regular, width: 64)) == ["Name", "Type", "Moons", "Orbit"])
    }

    @Test("Narrower, the columns give way from the right, and the header stays")
    func fitOrder() {
        #expect(headers(lines(width: 50)) == ["Name", "Type", "Moons"] as [String])
        #expect(headers(lines(width: 40)) == ["Name", "Type"])
    }

    @Test("The first column keeps its room: the name is not cut to a few cells to keep a column")
    func firstColumnKeepsItsRoom() {
        let drawn = lines(width: 40)
        #expect(drawn.contains { $0.contains("Mercury the swift") }, "\(drawn)")
        // A regular table keeps every column, and squeezes the name.
        let regular = lines(.regular, width: 40)
        #expect(headers(regular) == ["Name", "Type", "Moons", "Orbit"], "\(regular)")
        #expect(!regular.contains { $0.contains("Mercury the swift") }, "\(regular)")
    }

    @Test("The sort column is kept first, wherever it is")
    func sortColumnFirst() {
        let drawn = lines(width: 40, sortedByOrbit: true)
        #expect(headers(drawn) == ["Name", "Orbit"], "\(drawn)")
        #expect(drawn.contains { $0.contains("88 days") }, "\(drawn)")
        #expect(headers(lines(width: 50, sortedByOrbit: true)) == ["Name", "Type", "Orbit"] as [String])
    }

    @Test("A column's compact priority keeps it before the columns to its left, which stay in their order")
    func appPriority() {
        #expect(headers(lines(width: 40, moonsPriority: 1)) == ["Name", "Moons"])
        #expect(headers(lines(width: 50, moonsPriority: 1)) == ["Name", "Type", "Moons"] as [String])
        // A negative priority gives way before the columns at 0.
        #expect(headers(lines(width: 50, moonsPriority: -1)) == ["Name", "Type", "Orbit"] as [String])
    }

    @Test("A first column too wide for the others is cut to its room before any of them gives way")
    func firstColumnCutBeforeADrop() {
        // At its 30 cells, the name leaves room for Type alone; at 20, Moons too.
        let drawn = lines(width: 50, nameWidth: 30)
        #expect(headers(drawn) == ["Name", "Type", "Moons"], "\(drawn)")
        #expect(!drawn.contains { $0.contains("Mercury the swift messenger") }, "\(drawn)")
        #expect(drawn.contains { $0.contains("Mercury the swift") }, "\(drawn)")
    }

    @Test("With no room for two columns, the first stays alone across the width, under its header")
    func twoColumnFloor() {
        let drawn = lines(width: 30)
        #expect(headers(drawn) == ["Name"], "\(drawn)")
        #expect(!drawn.contains { $0.contains("Rocky") }, "\(drawn)")
        #expect(drawn.contains { $0.contains("Mercury the swift") }, "\(drawn)")
    }

    @Test("The column keys pick among the columns kept, not the ones that gave way")
    func columnKeysPickKeptColumns() {
        @MainActor final class Customized {
            var columns = TableColumnCustomization<Planet>()
        }
        let customized = Customized()
        let customization = Binding(get: { customized.columns }, set: { customized.columns = $0 })
        let app = TestApp(width: 40, height: 8) {
            Table(Self.planets, columnCustomization: customization) {
                TableColumn("Name", value: \Planet.name).customizationID("name")
                TableColumn("Type", value: \Planet.type).width(8).customizationID("type")
                TableColumn("Moons", value: \Planet.moons).width(8).customizationID("moons")
                TableColumn("Orbit", value: \Planet.orbit).width(10).customizationID("orbit")
            }
            .environment(\.horizontalSizeClass, .compact)
        }
        #expect(headers(app.screen.lines) == ["Name", "Type"] as [String], "\(app.screen.text)")
        // Ctrl-K picks Name, and Right goes no further than Type, the last
        // column drawn: Moons and Orbit gave way, and a key that picked one
        // would move or widen a column no one can see. `<` moves Type before
        // Name.
        app.press(KeyEvent(key: .character("k"), ctrl: true))
        app.press(.right, times: 3)
        app.press(.character("<"))
        app.press(.escape)
        // Type is now the first column, so which others fit beside it may change.
        #expect(headers(app.screen.lines).prefix(2) == ["Type", "Name"] as ArraySlice<String>, "\(app.screen.text)")
    }

    @MainActor
    private final class Customized {
        var columns = TableColumnCustomization<Planet>()
        var order: [KeyPathComparator<Planet>] = []
    }

    /// A compact table 40 cells wide that keeps Name and Moons, and drops
    /// Type, which is declared between them.
    private func nameAndMoons(_ model: Customized) -> TestApp {
        TestApp(width: 40, height: 8) {
            Table(
                Self.planets, sortOrder: Binding(get: { model.order }, set: { model.order = $0 }),
                columnCustomization: Binding(get: { model.columns }, set: { model.columns = $0 })
            ) {
                TableColumn("Name", value: \Planet.name).customizationID("name")
                TableColumn("Type", value: \Planet.type).width(8).customizationID("type")
                TableColumn("Moons", value: \Planet.moons).width(8).compactPriority(1).customizationID("moons")
                TableColumn("Orbit", value: \Planet.orbit).width(10).customizationID("orbit")
            }
            .environment(\.horizontalSizeClass, .compact)
        }
    }

    @Test("A press on a kept column's title that slips a cell sorts, and moves no column that gave way")
    func slipOnAKeptTitleSorts() throws {
        let model = Customized()
        let app = nameAndMoons(model)
        #expect(headers(app.screen.lines) == ["Name", "Moons"] as [String], "\(app.screen.text)")
        let moons = try #require(app.screen.location(of: "Moons"))
        app.drag(from: CellPoint(x: moons.x + 1, y: moons.y), to: CellPoint(x: moons.x, y: moons.y))
        #expect(model.columns == TableColumnCustomization<Planet>(), "no column was moved")
        #expect(model.order.first?.keyPath == \Planet.moons, "the click sorted: \(model.order.map(\.keyPath))")
    }

    @Test("A kept column's title dragged onto another's changes places with it, not with one that gave way")
    func dragBetweenKeptColumns() throws {
        let model = Customized()
        let app = nameAndMoons(model)
        let moons = try #require(app.screen.location(of: "Moons"))
        // Three cells onto Moons from its right edge: still its own title.
        app.drag(from: CellPoint(x: moons.x + 4, y: moons.y), to: CellPoint(x: moons.x + 1, y: moons.y))
        #expect(model.columns == TableColumnCustomization<Planet>(), "\(app.screen.text)")
        let name = try #require(app.screen.location(of: "Name"))
        app.drag(from: CellPoint(x: moons.x + 1, y: moons.y), to: CellPoint(x: name.x + 1, y: name.y))
        #expect(headers(app.screen.lines).prefix(2) == ["Moons", "Name"] as ArraySlice<String>, "\(app.screen.text)")
    }

    @Test("Copy copies every column the table shows, not only the ones kept; Ctrl-S sorts among the kept ones")
    func copyEveryColumn() {
        @MainActor final class Sorted {
            var order: [KeyPathComparator<Planet>] = []
        }
        let sorted = Sorted()
        let sortOrder = Binding(get: { sorted.order }, set: { sorted.order = $0 })
        let app = TestApp(width: 40, height: 8) {
            Table(Self.planets, selection: .constant(Set([1])), sortOrder: sortOrder) {
                TableColumn("Name", value: \Planet.name)
                TableColumn("Type", value: \Planet.type).width(8)
                TableColumn("Moons", value: \Planet.moons).width(8)
                TableColumn("Orbit", value: \Planet.orbit).width(10)
            }
            .tableCopyCommands(.visible)
            .environment(\.horizontalSizeClass, .compact)
        }
        #expect(headers(app.screen.lines) == ["Name", "Type"] as [String], "\(app.screen.text)")
        app.press(KeyEvent(key: .character("c"), ctrl: true))
        #expect(app.clipboard == "Name\tType\tMoons\tOrbit\nEarth\tRocky\tLuna\t365 days")
        // Name, Type, then Name again: Moons gave way, so the chord passes it by.
        app.press(KeyEvent(key: .character("s"), ctrl: true), times: 3)
        #expect(sorted.order.first?.keyPath == \Planet.name, "\(sorted.order.map(\.keyPath))")
        #expect(headers(app.screen.lines) == ["Name", "Type"], "\(app.screen.text)")
    }

    @Test("The Tables article's example keeps the columns it says it keeps")
    func catalogExample() {
        struct File: Identifiable {
            let id: Int
            let name, kind, size, modified: String
        }
        let files = [File(id: 0, name: "notes.txt", kind: "Text", size: "2 KB", modified: "Yesterday")]
        func headers(sortedBy order: [KeyPathComparator<File>]) -> [String] {
            let drawn = renderToBuffer(
                Table(files, sortOrder: .constant(order)) {
                    TableColumn("Name", value: \.name)
                    TableColumn("Kind", value: \.kind)
                        .width(10)
                    TableColumn("Size", value: \.size)
                        .width(8)
                        .compactPriority(1)
                    TableColumn("Modified", value: \.modified)
                        .width(16)
                }
                .environment(\.horizontalSizeClass, .compact),
                context: makeRenderContext(width: 60, height: 8)
            ).lines.map(\.stripped)
            let line = drawn.first { $0.contains("Name") } ?? ""
            return ["Name", "Kind", "Size", "Modified"]
                .compactMap { title in line.range(of: title).map { (title, $0.lowerBound) } }
                .sorted { $0.1 < $1.1 }
                .map(\.0)
        }
        #expect(headers(sortedBy: []) == ["Name", "Kind", "Size"])
        #expect(headers(sortedBy: [KeyPathComparator(\File.modified)]) == ["Name", "Size", "Modified"] as [String])
    }

    @Test("A table with one column draws it as a regular one does")
    func oneColumn() {
        let compact = renderToBuffer(
            Table(Self.planets) { TableColumn("Name", value: \Planet.name) }
                .environment(\.horizontalSizeClass, .compact),
            context: makeRenderContext(width: 40, height: 6)
        ).lines.map(\.stripped)
        let regular = renderToBuffer(
            Table(Self.planets) { TableColumn("Name", value: \Planet.name) },
            context: makeRenderContext(width: 40, height: 6)
        ).lines.map(\.stripped)
        #expect(compact == regular)
    }
}

@Suite("The columns a compact table keeps")
struct TableColumnFitTests {
    @Test("Beside the first column's room, the columns in order, until one does not fit")
    func count() {
        #expect(TableColumnFit.count(of: [8, 8, 10], beside: 20, spacing: 2, in: 52) == 3)
        #expect(TableColumnFit.count(of: [8, 8, 10], beside: 20, spacing: 2, in: 51) == 2)
        #expect(TableColumnFit.count(of: [8, 8, 10], beside: 20, spacing: 2, in: 29) == 0)
        // The first that does not fit ends it, though a later one would.
        #expect(TableColumnFit.count(of: [30, 2], beside: 20, spacing: 2, in: 30) == 0)
    }

    @Test("Kept: the sort column, then the highest priority, then the leftmost, shown in their order")
    func kept() {
        let widths = [4, 8, 8, 10]
        func kept(_ room: Int, priorities: [Double] = [0, 0, 0, 0], sort: Int? = nil) -> [Int] {
            TableColumnFit.kept(
                widths: widths, firstRoom: 20, priorities: priorities, sortColumn: sort, spacing: 2, room: room)
        }
        #expect(kept(52) == [0, 1, 2, 3] as [Int])
        #expect(kept(40) == [0, 1, 2])
        #expect(kept(30) == [0, 1])
        #expect(kept(29) == [0])
        #expect(kept(42, sort: 3) == [0, 1, 3])
        #expect(kept(40, sort: 3) == [0, 3])
        #expect(kept(42, priorities: [0, 0, 1, 2]) == [0, 2, 3])
        #expect(kept(40, priorities: [0, 0, 1, 2]) == [0, 3])
        // The sort column before any priority; the first column, sorted, is kept anyway.
        #expect(kept(30, priorities: [0, 0, 1, 0], sort: 1) == [0, 1])
        #expect(kept(30, sort: 0) == [0, 1])
    }

    @Test("The first column's room: its ideal or 20 cells, within its bounds; any other width up to 20")
    func firstRoom() {
        #expect(TableColumnFit.firstRoom(of: .flexible(min: nil, ideal: nil, max: nil), minimum: 4) == 20)
        #expect(TableColumnFit.firstRoom(of: .flexible(min: nil, ideal: 12, max: nil), minimum: 4) == 12)
        #expect(TableColumnFit.firstRoom(of: .flexible(min: nil, ideal: nil, max: 9), minimum: 4) == 9)
        #expect(TableColumnFit.firstRoom(of: .flexible(min: 25, ideal: nil, max: nil), minimum: 25) == 25)
        #expect(TableColumnFit.firstRoom(of: .fixed(30), minimum: 30) == 20)
        #expect(TableColumnFit.firstRoom(of: .fixed(8), minimum: 8) == 8)
    }

    @Test("NaN compactPriority normalizes to 0 so sorting preserves strict weak ordering")
    func nanPriorityNormalizesToZero() {
        let widths = [20, 8, 8, 8, 8]
        // Columns 1 (priority 1), 2 (priority .nan -> 0), 3 (priority 0), 4 (priority -1).
        let priorities: [Double] = [0, 1, .nan, 0, -1]
        let kept2 = TableColumnFit.kept(
            widths: widths, firstRoom: 20, priorities: priorities, sortColumn: nil, spacing: 2, room: 40)
        #expect(kept2 == [0, 1, 2], "priority 1 then NaN(0) before 0: \(kept2)")
        let kept3 = TableColumnFit.kept(
            widths: widths, firstRoom: 20, priorities: priorities, sortColumn: nil, spacing: 2, room: 50)
        #expect(kept3 == [0, 1, 2, 3], "priority -1 must be dropped before NaN(0): \(kept3)")

        // Put NaN between -1 and 1 in reversed index order too, ensuring 1 beats NaN(0) beats -1.
        let reversed: [Double] = [0, -1, .nan, 1, 0]
        let keptReversed = TableColumnFit.kept(
            widths: widths, firstRoom: 20, priorities: reversed, sortColumn: nil, spacing: 2, room: 40)
        #expect(keptReversed == [0, 2, 3], "1 beats NaN(0) which ties 0 leftmost and beats -1: \(keptReversed)")

        // Larger permutation with NaN placed before, between, and after -1/0/1.
        let wideWidths = [20, 8, 8, 8, 8, 8]
        let perm: [Double] = [0, -1, 1, .nan, 0, -1]
        let keptPerm = TableColumnFit.kept(
            widths: wideWidths, firstRoom: 20, priorities: perm, sortColumn: nil, spacing: 2, room: 50)
        #expect(keptPerm == [0, 2, 3, 4], "1 then NaN(0) then 0 beat both -1 columns: \(keptPerm)")
    }
}
