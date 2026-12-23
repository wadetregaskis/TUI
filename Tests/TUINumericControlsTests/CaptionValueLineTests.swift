//  🖥️ TUI — A Terminal UI framework for Swift
//  CaptionValueLineTests.swift
//
//  A linear gauge's and a progress bar's rows stay inside their width (hunt
//  REST-4). The caption line set the caption and the current value a gap apart
//  and shortened neither, so `"CPU load (average)"` and `"100%"` made 23 cells
//  of a 20-cell gauge, and a stack's clamp then cut the end, which is the value:
//  "100%" read "1". The caption now gives way, with an ellipsis; the value keeps
//  its width. A gauge's bound labels leave the row when they would squeeze the
//  bar below three cells.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A gauge's and a progress bar's rows fit their width")
struct CaptionValueLineTests {
    private func lines(_ view: some View, width: Int) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: 4)).lines
    }

    private func expectFits(_ lines: [String], width: Int, _ what: String) {
        for line in lines {
            #expect(line.strippedLength <= width, "\(what): \(line.strippedLength) cells: \(line.stripped)")
        }
        #expect(lines.first?.stripped.hasSuffix("100%") == true, "\(what): the value is whole: \(lines)")
        #expect(lines.first?.stripped.contains("…") == true, "\(what): the caption is shortened: \(lines)")
    }

    @Test("A gauge's long caption gives way to its value", arguments: ["CPU load (average)", "中央処理装置の平均負荷"])
    func gauge(caption: String) {
        let rows = lines(Gauge(value: 0.4) { Text(caption) } currentValueLabel: { Text("100%") }, width: 20)
        expectFits(rows, width: 20, "gauge \(caption)")
    }

    @Test("A progress bar's long caption gives way to its value", arguments: ["CPU load (average)", "中央処理装置の平均負荷"])
    func progress(caption: String) {
        let rows = lines(ProgressView(value: 0.4) { Text(caption) } currentValueLabel: { Text("100%") }, width: 20)
        expectFits(rows, width: 20, "progress \(caption)")
    }

    @Test("A caption that fits is drawn whole, the value at the right edge")
    func fits() {
        let gauge = lines(Gauge(value: 0.4) { Text("CPU") } currentValueLabel: { Text("100%") }, width: 20)
        #expect(gauge[0].stripped == "CPU" + String(repeating: " ", count: 13) + "100%")
        let progress = lines(ProgressView(value: 0.4) { Text("CPU") } currentValueLabel: { Text("100%") }, width: 20)
        #expect(progress[0].stripped == gauge[0].stripped)
    }

    @Test("A long caption with no value beside it ends in an ellipsis")
    func longCaption() {
        let title = "Copying Holiday photographs 2026 to Backup"
        for rows in [
            lines(ProgressView(title, value: 3, total: 10), width: 24), lines(Gauge(value: 0.3) { Text(title) }, width: 24),
        ] {
            #expect(rows.count == 2)
            #expect(rows[0].stripped.hasPrefix("Copying Holiday photo") && rows[0].stripped.contains("…"), "\(rows[0].stripped)")
        }
    }

    @Test("A caption of two views keeps both, the value beside the first, and is measured with both")
    func tallCaption() {
        func caption() -> some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Copying")
                Text("holiday.jpg")
            }
        }
        func check(_ view: some View) {
            let rows = lines(view, width: 20)
            #expect(rows.count == 3)
            #expect(rows[0].stripped == "Copying" + String(repeating: " ", count: 10) + "30%")
            #expect(rows[1].stripped.hasPrefix("holiday.jpg"))
            let size = measureChild(
                view, proposal: ProposedViewSize(width: 20, height: nil), context: makeRenderContext(width: 40, height: 9))
            #expect(size.height == 3)
        }
        check(ProgressView(value: 0.3) { caption() } currentValueLabel: { Text("30%") })
        check(Gauge(value: 0.3) { caption() } currentValueLabel: { Text("30%") })
    }

    @Test("A gauge's bound labels leave a narrow bar row rather than overflow it")
    func boundLabels() {
        let gauge = Gauge(value: 0.4) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        } minimumValueLabel: {
            Text("0")
        } maximumValueLabel: {
            Text("100")
        }
        // Left out whole, not cut: a clamp at the edge read "0 ▓ 1".
        let narrow = lines(gauge, width: 5).last?.stripped ?? ""
        #expect(narrow.strippedLength == 5 && !narrow.contains("0") && !narrow.contains("1"), "\(narrow)")
        let wide = lines(gauge, width: 20).last?.stripped ?? ""
        #expect(wide.hasPrefix("0 ") && wide.hasSuffix(" 100"), "\(wide)")
    }
}
