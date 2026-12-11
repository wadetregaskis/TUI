//  🖥️ TUI — A Terminal UI framework for Swift
//  FormGroupedSizingTests.swift
//
//  Grouped `Form` sizing: hugs its widest section or row by default, keeps
//  its vertical scrollbar beside the hugged boxes, clamps on narrow screens,
//  and stretches to full width with `.formStyle(.grouped(fillsWidth: true))`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
import TUITesting

@Observable
@MainActor
private final class FillMode {
    var fillsWidth = false
}

@MainActor
@Suite("Grouped form size-to-fit and fillsWidth option")
struct FormGroupedSizingTests {
    private func borderEndColumn(in lines: [String], prefix: String = "╭") throws -> Int {
        let line = try #require(lines.first { $0.hasPrefix(prefix) }, "missing border in:\n\(lines.joined(separator: "\n"))")
        let endCorner = try #require(line.lastIndex(of: "╮"), "missing corner in: \(line)")
        return line.distance(from: line.startIndex, to: endCorner)
    }

    @Test("Default .formStyle(.grouped) hugs its widest section and aligns section borders on a wide terminal")
    func defaultGroupedHugsWidestSection() throws {
        let app = TestApp(width: 100, height: 18) {
            Form {
                Section("First") {
                    LabeledContent("Key", value: "Val")
                }
                Section("Second") {
                    LabeledContent("Preference", value: "A somewhat longer value")
                    Toggle("Enable alerts", isOn: .constant(true))
                }
            }
            .formStyle(.grouped)
        }
        let topCorners = app.screen.lines.filter { $0.hasPrefix("╭") }
        #expect(topCorners.count == 2, "\(app.screen)")
        let ends = try topCorners.map { line -> Int in
            let idx = try #require(line.lastIndex(of: "╮"))
            return line.distance(from: line.startIndex, to: idx)
        }
        #expect(ends[0] == ends[1], "both section boxes must share the same trailing border:\n\(app.screen)")
        #expect(ends[0] < 60, "hugged grouped form should stay far narrower than 100 columns:\n\(app.screen)")
    }

    @Test(".formStyle(.grouped(fillsWidth: true)) fills the full offered width")
    func fillsWidthOptionExpandsAcrossTerminal() throws {
        let app = TestApp(width: 100, height: 14) {
            Form {
                Section("Settings") {
                    LabeledContent("Key", value: "Val")
                }
            }
            .formStyle(.grouped(fillsWidth: true))
        }
        let endCol = try borderEndColumn(in: app.screen.lines)
        #expect(endCol == 99, "expected section box to span all 100 columns:\n\(app.screen)")
    }

    @Test("Overflowing hugged grouped form places its vertical scrollbar beside the boxes and scrolls")
    func overflowingHuggedFormPlacesScrollbarBesideBoxes() throws {
        let app = TestApp(width: 100, height: 10) {
            Form {
                Section("Options") {
                    ForEach(0..<15, id: \.self) { index in
                        Button("Item \(index)") {}.focusID("item-\(index)")
                    }
                }
            }
            .formStyle(.grouped)
        }
        let borderCol = try borderEndColumn(in: app.screen.lines)
        #expect(borderCol < 40, "expected narrow hugged box:\n\(app.screen)")
        let barRow = try #require(app.screen.lines.first {
            $0.contains("▲") || $0.contains("▼") || $0.contains("▇") || $0.contains("█")
        })
        let trimmedCount = barRow.reversed().drop { $0 == " " }.count
        #expect(trimmedCount == borderCol + 2, "expected vertical scrollbar right beside box at col \(borderCol + 1):\n\(app.screen)")
        app.scroll(.down, by: 5, at: CellPoint(x: 4, y: 4))
        #expect(app.screen.contains("Item 6"), "\(app.screen)")
    }

    @Test("Default grouped form clamps cleanly when terminal is narrower than its ideal content")
    func narrowTerminalClampsCleanly() throws {
        let app = TestApp(width: 24, height: 10) {
            Form {
                Section("Preferences") {
                    LabeledContent("Synchronisation mode", value: "Automatic")
                }
            }
            .formStyle(.grouped)
        }
        let endCol = try borderEndColumn(in: app.screen.lines)
        #expect(endCol == 23, "expected clamped section box to fit 24-column terminal:\n\(app.screen)")
    }

    @Test("Switching between .grouped and .grouped(fillsWidth: true) updates both standard and windowed forms")
    func runtimeToggleUpdatesWidth() throws {
        let mode = FillMode()
        func run(rowsPerSection: Int) throws {
            mode.fillsWidth = false
            let app = TestApp(width: 80, height: 14) {
                Form {
                    ForEach(0..<2, id: \.self) { section in
                        Section("S\(section)") {
                            ForEach(0..<rowsPerSection, id: \.self) { row in
                                LabeledContent("Row \(row)", value: "OK")
                            }
                        }
                    }
                }
                .formStyle(.grouped(fillsWidth: mode.fillsWidth))
            }
            let huggedEnd = try borderEndColumn(in: app.screen.lines)
            #expect(huggedEnd < 40, "\(app.screen)")

            mode.fillsWidth = true
            let filledEnd = try borderEndColumn(in: app.screen.lines)
            #expect(filledEnd >= 78, "expected filled box when fillsWidth becomes true:\n\(app.screen)")

            mode.fillsWidth = false
            let revertedEnd = try borderEndColumn(in: app.screen.lines)
            #expect(revertedEnd == huggedEnd, "expected width to revert when fillsWidth returns to false:\n\(app.screen)")
        }
        try run(rowsPerSection: 3)
        try run(rowsPerSection: 150)
    }
}
