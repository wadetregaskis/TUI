//  🖥️ TUI — A Terminal UI framework for Swift
//  DimmedPresenceMemoTests.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Observation
import Testing

import TUITesting

@MainActor
private final class PresenceLog {
    var dimmedAppeared = 0
    var dimmedDisappeared = 0
    var symbolAppeared = 0
    var symbolDisappeared = 0
}

@MainActor
@Observable
private final class TickerModel {
    var tick = 0
}

@MainActor
@Observable
private final class MemoPresenceModel {
    var showDimmed = true
    var showSymbol = true
}

private struct TickerRow: View {
    let ticker: TickerModel

    var body: some View {
        Text(verbatim: "tick \(ticker.tick)")
    }
}

private struct DimmedBranchCard: View, @MainActor Equatable {
    let visible: Bool
    let log: PresenceLog

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.visible == rhs.visible
    }

    var body: some View {
        Group {
            if visible {
                Text(verbatim: "dimmed-body")
                    .onAppear { log.dimmedAppeared += 1 }
                    .onDisappear { log.dimmedDisappeared += 1 }
            } else {
                Text(verbatim: "dimmed-gone")
            }
        }
        .dimmed()
    }
}

private struct CanvasSymbolCard: View, @MainActor Equatable {
    let visible: Bool
    let log: PresenceLog

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.visible == rhs.visible
    }

    var body: some View {
        Canvas { context, size in
            if visible, let symbol = context.resolveSymbol(id: "badge") {
                context.draw(symbol, at: CGPoint(x: size.width / 2, y: size.height / 2))
            }
        } symbols: {
            if visible {
                Text(verbatim: "S")
                    .onAppear { log.symbolAppeared += 1 }
                    .onDisappear { log.symbolDisappeared += 1 }
                    .tag("badge")
            }
        }
        .frame(width: 12, height: 2)
    }
}

private struct MemoPresencePage: View {
    let ticker: TickerModel
    @Bindable var model: MemoPresenceModel
    let log: PresenceLog

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TickerRow(ticker: ticker)
            DimmedBranchCard(visible: model.showDimmed, log: log).equatable()
            CanvasSymbolCard(visible: model.showSymbol, log: log).equatable()
        }
    }
}

@MainActor
@Suite("Dimmed and Canvas symbol presence survives memoized cache hits")
struct DimmedPresenceMemoTests {

    @Test("Memo hits under throwaway key channels do not drop lifecycle presence")
    func memoHitsKeepLifecyclePresenceAcrossTickAndDisappearOnceOnRemoval() {
        let ticker = TickerModel()
        let model = MemoPresenceModel()
        let log = PresenceLog()
        let app = TestApp(width: 40, height: 10) {
            MemoPresencePage(ticker: ticker, model: model, log: log)
        }

        #expect(app.screen.contains("tick 0"))
        #expect(log.dimmedAppeared == 1)
        #expect(log.dimmedDisappeared == 0)
        #expect(log.symbolAppeared == 1)
        #expect(log.symbolDisappeared == 0)

        ticker.tick = 1
        #expect(app.screen.contains("tick 1"))
        ticker.tick = 2
        #expect(app.screen.contains("tick 2"))
        #expect(log.dimmedAppeared == 1)
        #expect(log.dimmedDisappeared == 0, "dimmed subtree spuriously disappeared on memo hit")
        #expect(log.symbolAppeared == 1)
        #expect(log.symbolDisappeared == 0, "Canvas symbol spuriously disappeared on memo hit")

        model.showDimmed = false
        model.showSymbol = false
        #expect(app.screen.contains("dimmed-gone"))
        #expect(log.dimmedDisappeared == 1)
        #expect(log.symbolDisappeared == 1)
    }
}
