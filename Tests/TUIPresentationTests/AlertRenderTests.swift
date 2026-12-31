//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertRenderTests.swift
//
//  Buffer-level rendering tests for AlertPanel.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("Alert rendering", .rendersEnglishUI)
struct AlertRenderTests {

    // MARK: - Helpers

    /// Alert buttons emit hit-test regions, so the context needs a focus
    /// manager and the full TUIContext services for a faithful render.
    private func makeContext(width: Int = 80, height: Int = 16) -> RenderContext {
        makeRenderContext(width: width, height: height)
    }

    private func lines(_ buffer: FrameBuffer) -> [String] {
        buffer.lines.map { $0.stripped }
    }

    // Default appearance is rounded.
    private let tl = "╭", tr = "╮", bl = "╰", br = "╯", lt = "├", rt = "┤", v = "│"

    private func isAllBorder(_ row: String, corners: (String, String)) -> Bool {
        row.hasPrefix(corners.0) && row.hasSuffix(corners.1)
    }

    // MARK: - Basic alert (no actions)

    @Test("A simple alert renders the title in the top border and the message in the body")
    func simpleAlert() throws {
        let alert = AlertPanel(title: "Warning", message: "Are you sure?")
        let result = lines(renderToBuffer(alert, context: makeContext()))

        try #require(result.count == 5, "top + blank + message + blank + bottom")
        #expect(result.first?.contains("Warning") == true, "Title sits in the top border")
        #expect(isAllBorder(result[0], corners: (tl, tr)), "Top border corners present")
        #expect(result.contains(where: { $0.contains("Are you sure?") }), "Message in body")
        #expect(isAllBorder(result.last!, corners: (bl, br)), "Bottom border corners present")
        // No footer divider when there are no actions.
        #expect(!result.contains(where: { $0.hasPrefix(lt) }), "No footer separator without actions")
    }

    @Test("Every line of a bordered alert has the same visible width")
    func uniformWidth() {
        let alert = AlertPanel(title: "Notice", message: "Operation complete!")
        let result = lines(renderToBuffer(alert, context: makeContext()))
        let widths = Set(result.map { $0.strippedLength })
        #expect(widths.count == 1, "All alert rows must be the same visible width: \(result.map { $0.strippedLength })")
    }

    @Test("Body rows are bounded by side borders")
    func sideBordersPresent() {
        let alert = AlertPanel(title: "Notice", message: "Hello")
        let result = lines(renderToBuffer(alert, context: makeContext()))
        for row in result.dropFirst().dropLast() {
            #expect(row.hasPrefix(v) && row.hasSuffix(v), "Body row '\(row)' must be wrapped by side borders")
        }
    }

    // MARK: - Alert with actions

    @Test("An alert with actions renders a footer separator and the buttons")
    func alertWithActions() {
        let alert = AlertPanel(title: "Confirm", message: "Delete this item?") {
            Button("Cancel", role: .cancel) {}
            Button("Delete") {}
        }
        let result = lines(renderToBuffer(alert, context: makeContext()))

        #expect(result.first?.contains("Confirm") == true)
        #expect(result.contains(where: { $0.contains("Delete this item?") }))
        // Footer separator (T-junction divider) appears before the buttons.
        #expect(result.contains(where: { $0.hasPrefix(lt) && $0.hasSuffix(rt) }), "Footer separator present")
        // Both button labels rendered on one footer row.
        #expect(result.contains(where: { $0.contains("Cancel") && $0.contains("Delete") }), "Both buttons on the footer row")
        #expect(isAllBorder(result.last!, corners: (bl, br)))
    }

    @Test("A cancel-role button is ordered to the left of other buttons")
    func cancelButtonSortsLeft() {
        // Declared Delete-first, Cancel-second; cancel must still render left.
        let alert = AlertPanel(title: "Q", message: "M") {
            Button("Delete") {}
            Button("Cancel", role: .cancel) {}
        }
        let result = lines(renderToBuffer(alert, context: makeContext()))
        let footer = result.first(where: { $0.contains("Cancel") && $0.contains("Delete") })
        #expect(footer != nil, "Footer row with both buttons exists")
        if let footer {
            let cancelPos = footer.range(of: "Cancel")!.lowerBound
            let deletePos = footer.range(of: "Delete")!.lowerBound
            #expect(cancelPos < deletePos, "Cancel must sort to the left of Delete")
        }
    }

    @Test("showFooterSeparator:false omits the divider but keeps the buttons")
    func noFooterSeparator() {
        let alert = AlertPanel(title: "Confirm", message: "Body", showFooterSeparator: false) {
            Button("OK") {}
        }
        let result = lines(renderToBuffer(alert, context: makeContext()))

        #expect(!result.contains(where: { $0.hasPrefix(lt) }), "No divider when showFooterSeparator is false")
        #expect(result.contains(where: { $0.contains("OK") }), "Button still rendered")
        #expect(isAllBorder(result.last!, corners: (bl, br)))
    }

    // MARK: - Width / sizing

    @Test("An alert sizes to its content when it is narrower than the available width")
    func sizesToContent() {
        let alert = AlertPanel(title: "Hi", message: "Short")
        let buffer = renderToBuffer(alert, context: makeContext(width: 80))
        #expect(buffer.width < 80, "Alert shrinks to fit its content rather than filling the screen")
        #expect(buffer.width >= "Short".count, "But is at least wide enough for the message")
    }

    @Test("An alert is capped at its maximum width even with long content")
    func cappedAtMaxWidth() {
        let longMessage = String(repeating: "x", count: 200)
        let alert = AlertPanel(title: "Long", message: longMessage)
        let buffer = renderToBuffer(alert, context: makeContext(width: 200))
        #expect(buffer.width <= 60, "Alert width is capped at 60; got \(buffer.width)")
    }

    @Test("A message too wide for the alert wraps across multiple body lines")
    func messageWraps() {
        let message = "This message is long enough that it must wrap across several lines when the alert width is constrained."
        let alert = AlertPanel(title: "Notice", message: message).frame(width: 30)
        let result = lines(renderToBuffer(alert, context: makeContext(width: 80)))

        // The message must NOT appear intact on any single line (it was wrapped).
        #expect(!result.contains(where: { $0.contains(message) }), "Long message must wrap, not overflow")
        // Several body rows carry message fragments.
        let messageRows = result.filter { $0.contains("message") || $0.contains("wrap") || $0.contains("lines") }
        #expect(messageRows.count >= 2, "Wrapped message should span multiple rows")
        // Borders remain continuous and uniform width.
        let widths = Set(result.map { $0.strippedLength })
        #expect(widths.count == 1, "Wrapped alert keeps uniform width: \(widths)")
    }

    @Test("A long title is truncated to fit the top border without breaking corners")
    func longTitleTruncates() {
        let alert = AlertPanel(title: "A Really Quite Long Alert Title That Exceeds", message: "Hi")
            .frame(width: 20)
        let result = lines(renderToBuffer(alert, context: makeContext(width: 80)))

        #expect(isAllBorder(result[0], corners: (tl, tr)), "Top border still closes with its corner despite a long title")
        let widths = Set(result.map { $0.strippedLength })
        #expect(widths.count == 1, "All rows uniform width even with a truncated title")
        // The full title cannot have fit.
        #expect(!result[0].contains("That Exceeds"), "Overflowing title text is truncated away")
    }

    // MARK: - Preset styles

    @Test("Preset alerts render their default title and mark", arguments: presetCases)
    func presetTitleAndMark(_ testCase: PresetAlertCase) {
        let title = lines(renderToBuffer(testCase.makeAlert(), context: makeContext())).first ?? ""
        #expect(title.contains(testCase.title))
        #expect(title.contains("\(testCase.mark) \(testCase.title)"))
    }

    @Test("A plain alert has no mark, and a critical alert replaces a preset's mark with ⚠️")
    func plainAndCriticalMarks() {
        func title(_ view: some View) -> String {
            lines(renderToBuffer(view, context: makeContext())).first ?? ""
        }
        let plain = title(AlertPanel(title: "Note", message: "m") { EmptyView() })
        #expect(plain.contains("Note") && !plain.contains("\u{FE0F}"))
        // A critical dialog's caution sign takes a preset's place, not beside it.
        let critical = title(AlertPanel.success(message: "s").dialogSeverity(.critical))
        #expect(critical.contains("\u{26A0}\u{FE0F} Success") && !critical.contains("\u{2705}"))
    }

    nonisolated enum PresetAlertKind: Sendable {
        case warning
        case error
        case info
        case success
    }

    nonisolated struct PresetAlertCase: Sendable, CustomTestStringConvertible {
        let kind: PresetAlertKind
        let title: String
        let mark: String
        var testDescription: String { title }

        @MainActor
        func makeAlert() -> AlertPanel<EmptyView> {
            switch kind {
            case .warning: AlertPanel.warning(message: "w")
            case .error: AlertPanel.error(message: "e")
            case .info: AlertPanel.info(message: "i")
            case .success: AlertPanel.success(message: "s")
            }
        }
    }

    nonisolated private static let presetCases: [PresetAlertCase] = [
        PresetAlertCase(kind: .warning, title: "Warning", mark: "\u{26A0}\u{FE0F}"),
        PresetAlertCase(kind: .error, title: "Error", mark: "\u{1F6D1}"),
        PresetAlertCase(kind: .info, title: "Info", mark: "\u{2139}\u{FE0F}"),
        PresetAlertCase(kind: .success, title: "Success", mark: "\u{2705}"),
    ]

    @Test("A preset alert with actions keeps both the preset title and the buttons")
    func presetWithActions() {
        // The preset's `Actions` IS the closure's type, so the receiver needs no
        // annotation — this used to require an arbitrary `AlertPanel<EmptyView>.`.
        let alert = AlertPanel.error(title: "Failed", message: "Try again?") {
            Button("Retry") {}
            Button("Cancel", role: .cancel) {}
        }
        let result = lines(renderToBuffer(alert, context: makeContext()))
        #expect(result.first?.contains("Failed") == true)
        #expect(result.contains(where: { $0.contains("Retry") && $0.contains("Cancel") }))
    }
}
