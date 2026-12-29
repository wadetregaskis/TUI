//  🖥️ TUI — A Terminal UI framework for Swift
//  AnchoredSpanMovedTests.swift
//
//  A span moved by the rows the cursor passed selects what a span made afresh
//  selects, whatever becomes of the rows and of what they refuse between keys.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

/// A handler over rows as a `List` gives it them: ids, and refusals learned
/// from the rows drawn and asked of the rest.
@MainActor
private final class SpanRig {
    var ids: [String]
    /// The rows' refusals, by id.
    var refusals: [String: RowRefusals] = [:]
    var selection: Set<String> = []
    /// The rows this frame drew.
    var window = 0..<0
    /// How many rows were asked what they refuse.
    var asked = 0
    let handler: ItemListHandler<String>

    init(ids: [String]) {
        self.ids = ids
        handler = ItemListHandler<String>(focusID: "span", itemCount: ids.count, viewportHeight: 5, selectionMode: .multi)
        handler.multiSelection = Binding(get: { self.selection }, set: { self.selection = $0 })
    }

    /// The ids of the rows known to refuse selection: of two rows with one id,
    /// which is kept as refusing goes by which was asked last.
    var refusing: Set<String> { Set(handler.selectionDisabledRows.map { ids[$0] }) }

    private func key(_ row: Int) -> RowRefusalKey { .id(AnyHashable(ids[row])) }

    private func publish() {
        handler.deleteDisabledRows = handler.rowRefusalMemory.deleteDisabled
        handler.moveDisabledRows = handler.rowRefusalMemory.moveDisabled
        handler.selectionDisabledRows = handler.rowRefusalMemory.selectionDisabled
    }

    /// What a frame does to the handler, drawing `window`.
    func frame(drawing window: Range<Int>) {
        self.window = window.clamped(to: 0..<ids.count)
        handler.itemCount = ids.count
        handler.idAt = { [ids] in ids.indices.contains($0) ? ids[$0] : nil }
        if handler.selectionAnchor == nil { handler.rowRefusalMemory.clearProbedClean() }
        var reports: [Int: RowRefusals] = [:]
        for row in self.window { reports[row] = refusals[ids[row]] }
        handler.rowRefusalMemory.settle(
            count: ids.count, reports: reports, keyAt: { self.key($0) }, hasRendered: { self.window.contains($0) })
        publish()
        handler.refusalProbe = { [weak self] rows, evenIfKept in
            guard let self else { return }
            for row in rows where row < ids.count {
                asked += 1
                if !evenIfKept, !self.window.contains(row), handler.rowRefusalMemory.isKnown(key(row), at: row) { continue }
                handler.rowRefusalMemory.learn(refusals[ids[row]] ?? [], key: key(row), row: row)
            }
            handler.rowRefusalMemory.publish()
            publish()
        }
    }
}

@MainActor
@Suite("An anchored span, moved")
struct AnchoredSpanMovedTests {
    /// Changes the rows under the span now and then, both rigs' alike.
    private func churn(_ kept: SpanRig, _ afresh: SpanRig, step: Int, refusing: Bool, _ random: inout SplitMix64) {
        let rigs = [kept, afresh]
        switch Int.random(in: 0..<40, using: &random) {
        case 0:
            let rows = kept.ids.shuffled(using: &random)
            for rig in rigs { rig.ids = rows }
        case 1:
            // A row's id is another's too.
            let row = Int.random(in: 0..<kept.ids.count, using: &random)
            for rig in rigs { rig.ids[row] = rig.ids[0] }
        case 2:
            for rig in rigs { rig.ids.append("new\(step)") }
        case 3 where kept.ids.count > 1:
            for rig in rigs { rig.ids.removeFirst() }
        case 4 where refusing:
            let id = kept.ids[Int.random(in: 0..<kept.ids.count, using: &random)]
            let refusal = [nil, RowRefusals.selection, .delete][Int.random(in: 0..<3, using: &random)]
            for rig in rigs { rig.refusals[id] = refusal }
        case 5:
            // The app writes the selection itself.
            let written: Set<String> = [kept.ids[Int.random(in: 0..<kept.ids.count, using: &random)]]
            for rig in rigs { rig.selection = written }
        default: break
        }
    }

    @Test("Random keys, data and refusals select what a span made afresh does", arguments: [1, 2, 3, 4] as [UInt64])
    func sameSelection(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        var moved = 0
        for trial in 0..<60 {
            let ids = (0..<Int.random(in: 1...40, using: &random)).map { "id\($0)" }
            let (kept, afresh) = (SpanRig(ids: ids), SpanRig(ids: ids))
            for rig in [kept, afresh] { rig.frame(drawing: 0..<5) }
            for step in 0..<120 {
                churn(kept, afresh, step: step, refusing: trial.isMultiple(of: 3), &random)
                let start = Int.random(in: 0..<kept.ids.count, using: &random)
                for rig in [kept, afresh] { rig.frame(drawing: start..<(start + 5)) }
                let key: Key = [.down, .down, .down, .up, .up, .pageDown, .home, .end].randomElement(using: &random)!
                let shift = Int.random(in: 0..<12, using: &random) != 0
                for rig in [kept, afresh] {
                    if rig === afresh { rig.handler.appliedSpan = nil }
                    _ = rig.handler.handleKeyEvent(KeyEvent(key: key, shift: shift))
                }
                if kept.handler.appliedSpan != nil { moved += 1 }
                #expect(kept.selection == afresh.selection, "trial \(trial) step \(step), \(key)")
                #expect(kept.handler.focusedIndex == afresh.handler.focusedIndex)
                #expect(kept.refusing == afresh.refusing)
                guard kept.selection == afresh.selection else { return }
            }
        }
        #expect(moved > 1_000, "only \(moved) spans kept")
    }

    @Test("A held Shift-Down asks only the rows it reaches")
    func asksOnlyNewRows() {
        let rig = SpanRig(ids: (0..<500).map { "id\($0)" })
        for row in 0..<400 {
            rig.frame(drawing: max(0, row - 4)..<(row + 1))
            _ = rig.handler.handleKeyEvent(KeyEvent(key: .down, shift: true))
        }
        #expect(rig.selection.count == 401)
        #expect(rig.asked <= 1_300, "asked \(rig.asked) rows over 400 keys")
    }
}
