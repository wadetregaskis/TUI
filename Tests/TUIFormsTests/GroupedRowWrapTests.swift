//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupedRowWrapTests.swift
//
//  A grouped form's row whose label and control do not fit side by side wraps
//  the label, whole, over as many lines as that takes, whichever side of
//  fitting it is by a cell or two.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUIForms
@testable import TUIFoundation
import TUITesting

@MainActor
@Suite("A long label in a grouped form's row")
struct GroupedRowWrapTests {
    /// What the row's label stands beside.
    enum Control: CaseIterable, Sendable {
        case toggle, value
        /// One that fills what it is offered, as a field does.
        case filling
    }

    /// A label `length` cells long, of short words, the last "end".
    private func label(_ length: Int) -> String {
        var text = ""
        while text.count + 8 < length { text += "abc " }
        return text + String(repeating: "z", count: length - 4 - text.count) + " end"
    }

    /// A grouped form 40 cells wide of `rows` rows, the second labelled
    /// `text`, in a section or bare.
    private func form(_ text: String, rows: Int, inSection: Bool, control: Control) -> TestApp {
        let loop = ForEach(0..<rows, id: \.self) { row in
            let title = row == 1 ? text : "row \(row)"
            switch control {
            case .toggle: Toggle(title, isOn: .constant(true))
            case .value: LabeledContent(title, value: "last value")
            case .filling: LabeledContent(title) { Text("fill").frame(maxWidth: .infinity) }
            }
        }
        return TestApp(width: 40, height: 12) {
            Form {
                if inSection { Section { loop } } else { loop }
            }
            .formStyle(.grouped)
        }
    }

    /// 2 rows fit the form's height, and 50 scroll, with a bar beside them.
    @Test("It is drawn whole, with its control", arguments: [2, 50], Control.allCases)
    func drawnWhole(rows: Int, control: Control) {
        for inSection in [true, false] {
            for length in 28...38 {
                let text = label(length)
                let app = form(text, rows: rows, inSection: inSection, control: control)
                let screen = "\(app.screen)"
                func count(_ word: String, in text: String) -> Int {
                    text.split(separator: word, omittingEmptySubsequences: false).count - 1
                }
                // By the word, not the line: a label that takes every cell
                // beside its control is drawn against it.
                #expect(!screen.contains("…"), "\(length) cells\n\(screen)")
                for word in ["abc", "z", "end"] {
                    #expect(count(word, in: screen) == count(word, in: text), "\(length) cells\n\(screen)")
                }
                if control == .value {
                    #expect(count("last", in: screen) == count("value", in: screen), "\(length) cells\n\(screen)")
                }
            }
        }
    }

    @Test("A row whose label just fits keeps one line, and one a cell longer takes two")
    func linesTaken() {
        func height(_ length: Int) -> Int {
            let row = _GroupedLabeledRow(label: AnyView(Text(label(length))), content: AnyView(Text("x")))
            let app = TestApp(width: 34, height: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    row
                    Text("below")
                }
            }
            return app.screen.lines.firstIndex { $0.contains("below") }! - app.screen.lines.firstIndex { $0.contains("abc") }!
        }
        #expect((30...36).map(height) == [1, 1, 1, 1, 2, 2, 2])
    }
}
