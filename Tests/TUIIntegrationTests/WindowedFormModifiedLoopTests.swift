//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedFormModifiedLoopTests.swift
//
//  WINDOWED-FIX: a modifier written on a `ForEach` or a `Section` in a
//  grouped `Form` — `.environment`, `.foregroundStyle`, `.disabled`, any a
//  stack moves onto each of a loop's rows — applies to each row, as SwiftUI's
//  form applies it, and leaves the form windowed past 256 rows: it builds
//  only the rows on screen, as the same form with the modifier written on
//  each row does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUI
import TUITesting

/// The rows that appeared, by index.
@MainActor private final class AppearedRows {
    var rows: [Int: Int] = [:]
}

private struct ModifiedLoopKey: EnvironmentKey {
    static let defaultValue = "none"
}

extension EnvironmentValues {
    fileprivate var modifiedLoopKey: String {
        get { self[ModifiedLoopKey.self] }
        set { self[ModifiedLoopKey.self] = newValue }
    }
}

/// A row that shows the environment value it reads and counts its appearing.
private struct KeyedRow: View {
    let index: Int
    let appeared: AppearedRows
    @Environment(\.modifiedLoopKey) private var key

    var body: some View {
        Text(verbatim: "r\(index) \(key)")
            .onAppear { appeared.rows[index, default: 0] += 1 }
    }
}

@MainActor
@Suite("Windowed form: modifiers on a loop or a section")
struct WindowedFormModifiedLoopTests {
    /// Where the modifiers are written.
    enum Shape: String, CaseIterable, Sendable {
        /// On the form's content, a loop of 400 rows.
        case onFormLoop
        /// On a section's loop of 400 rows.
        case onSectionLoop
        /// On each of 40 sections of 10 rows.
        case onSections
        /// On a section's loop of 400 rows between two rows.
        case onFlankedLoop
    }

    @ViewBuilder
    private static func form(_ shape: Shape, appeared: AppearedRows) -> some View {
        let rows = { (range: Range<Int>) in
            ForEach(range, id: \.self) { KeyedRow(index: $0, appeared: appeared) }
        }
        switch shape {
        case .onFormLoop:
            Form {
                rows(0..<400).environment(\.modifiedLoopKey, "KEY").foregroundStyle(.red)
            }
            .formStyle(.grouped)
        case .onSectionLoop:
            Form {
                Section("S") { rows(0..<400).environment(\.modifiedLoopKey, "KEY").foregroundStyle(.red) }
            }
            .formStyle(.grouped)
        case .onSections:
            Form {
                ForEach(0..<40, id: \.self) { section in
                    Section("Section \(section)") { rows((section * 10)..<(section * 10 + 10)) }
                        .environment(\.modifiedLoopKey, "KEY")
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
        case .onFlankedLoop:
            Form {
                Section("S") {
                    Text("first")
                    rows(0..<400).environment(\.modifiedLoopKey, "KEY").foregroundStyle(.red)
                    Text("last")
                }
            }
            .formStyle(.grouped)
        }
    }

    private static func app(_ shape: Shape, appeared: AppearedRows, whole: Bool) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            form(shape, appeared: appeared).environment(\.drawsContainerRowsWhole, whole)
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// The rows on screen, each with the value its environment held and
    /// whether it was drawn in a colour.
    private static func rows(_ app: TestApp) -> [String] {
        var rows: [String] = []
        for (y, line) in app.screen.lines.enumerated() {
            guard let match = line.firstMatch(of: /r(\d+) (\S+)/) else { continue }
            let x = line.distance(from: line.startIndex, to: match.range.lowerBound)
            let coloured = app.screen.style(at: CellPoint(x: x, y: y))?.foreground != nil
            rows.append("\(match.output.0) \(coloured)")
        }
        return rows
    }

    /// Each row on screen reads the value and draws in the colour, as in the
    /// form drawn whole, and only the rows on screen appeared: with the
    /// modifiers on the loop or the section, the form drew all 400 rows
    /// every frame, every `onAppear` firing at once.
    @Test("A modifier on a loop or a section reaches each row, and only the rows on screen are built", arguments: Shape.allCases)
    func modifiedLoopIsWindowed(shape: Shape) {
        let appeared = AppearedRows()
        let app = Self.app(shape, appeared: appeared, whole: false)
        let twin = Self.app(shape, appeared: AppearedRows(), whole: true)
        let rows = Self.rows(app)
        #expect(!rows.isEmpty, "\(shape)\n\(app.screen)")
        #expect(rows.allSatisfy { $0.hasSuffix("KEY true") }, "\(shape): \(rows)")
        #expect(rows == Self.rows(twin), "\(shape)\n\(app.screen)\n---\n\(twin.screen)")
        #expect(appeared.rows.count < 40, "\(shape): \(appeared.rows.count) rows appeared")
        #expect(appeared.rows[399] == nil, "\(shape)")
        _ = app.press(.end)
        app.advance(by: .milliseconds(30))
        #expect(Self.rows(app).last == "r399 KEY true", "\(shape)\n\(app.screen)")
        #expect(appeared.rows[399] == 1, "\(shape)")
    }
}
