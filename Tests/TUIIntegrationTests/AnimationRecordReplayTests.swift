//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationRecordReplayTests.swift
//
//  What a served page declares again of its animation records is what a full
//  render of it declares, each record by one entry: a chain of memos nested in
//  memos, one level of it dimmed (whose entries go into throwaway channels and
//  so are not kept by the memo around them), held against an app that clears
//  its render cache every frame (REPLAY-EFFECTS).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUI
@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// One level of the chain: a coloured line, whose colour the store is asked
/// about, and the next level memoized by its value, dimmed at `dims`.
private struct ChainLevel: View, @MainActor Equatable {
    let level: Int
    let depth: Int
    let dims: Int
    /// A line more at the deepest level, once the button has been pressed.
    let extra: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "level \(level)").foregroundStyle(level.isMultiple(of: 2) ? .red : .blue)
            if level == depth, extra { Text(verbatim: "extra").foregroundStyle(.green) }
            if level < depth {
                let next = Self(level: level + 1, depth: depth, dims: dims, extra: extra)
                if level == dims { next.equatable().dimmed() } else { next.equatable() }
            }
        }
        .padding(.leading, 1)
    }
}

private struct ChainPage: View {
    @State private var extra = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("more") { extra.toggle() }
            ChainLevel(level: 0, depth: 6, dims: 3, extra: extra).equatable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ChainApp: App {
    var body: some Scene {
        WindowGroup { ChainPage() }
    }
}

@MainActor
@Suite("A served page declares its animation records again, each once")
struct AnimationRecordReplayTests {
    /// The served page's widest stored entry (the outermost memo's), and the
    /// keys each of its animation-records entries declares again.
    private func servedDeclarations(_ app: HeadlessApp) -> (root: ViewIdentity?, keys: [[AnimationStore.Key]]) {
        let widest = app.renderCache.entries.values.max { $0.effects.count < $1.effects.count }
        let keys = (widest?.effects ?? []).compactMap { ($0.payload as? AnimationStore.DeclaredRecords)?.keys }
        return (widest?.identity, keys)
    }

    /// Whether the served page's entries declare again, each once, what a full
    /// render declares in the subtree they were drawn from.
    private func expectDeclaredOnce(_ app: HeadlessApp, as fullPage: Set<AnimationStore.Key>) {
        let (root, declared) = servedDeclarations(app)
        guard let root else {
            Issue.record("precondition: nothing on the page was stored")
            return
        }
        let full = fullPage.filter { $0.identity == root || root.isAncestor(of: $0.identity) }
        let keys = declared.flatMap(\.self)
        let missing = full.subtracting(keys)
        let extra = Set(keys).subtracting(full)
        let named = (missing.map { "-\($0.identity.path.suffix(48))" } + extra.map { "+\($0.identity.path.suffix(48))" })
        #expect(
            missing.isEmpty && extra.isEmpty,
            "other records than a full render: \(missing.count) missing, \(extra.count) more: \(named)")
        #expect(keys.count == Set(keys).count, "a record is declared by \(keys.count - Set(keys).count) entries more")
        #expect(declared.count > 1, "precondition: the page holds nested memos' entries")
        #expect(full.count > 6, "precondition: the levels' colours are asked about (\(full.count))")
        for key in full { #expect(app.animations.hasRecord(at: key), "\(key.identity) went while it was served") }
    }

    @Test("Each record is declared again by one entry, and all of them stay while the page is served")
    func servedChainDeclaresEachRecordOnce() {
        var tick: Int64 = 0
        func frame(_ apps: HeadlessApp...) {
            for app in apps { app.frame(atNanos: AnimationClock.nanoseconds(atTick: tick)) }
            tick += 1
        }
        // The records a full render of `twin` declares, which clears its cache
        // every frame and so draws everything.
        func fullRender(_ twin: HeadlessApp) -> Set<AnimationStore.Key> {
            let log = twin.animations.beginLogging()
            frame(twin)
            return Set(twin.animations.endLogging(from: log)?.keys ?? [])
        }
        let was = RenderCache.verifiesRenderMemo
        defer { RenderCache.verifiesRenderMemo = was }
        let app = HeadlessApp(ChainApp(), width: 40, height: 20)
        let twin = HeadlessApp(ChainApp(), width: 40, height: 20)
        twin.clearsRenderCacheEachFrame = true
        frame(app, twin)
        frame(app, twin)
        var full = fullRender(twin)
        frame(app)
        #expect(!full.isEmpty, "precondition: the levels' colours are asked about")
        expectDeclaredOnce(app, as: full)

        // Served for longer than a record is kept without a serve declaring it.
        for _ in 0..<(4 * Int(AnimationStore.keepPasses)) { frame(app, twin) }
        #expect(app.screen == twin.screen)
        expectDeclaredOnce(app, as: full)
        #expect(app.animations.count == twin.animations.count)

        // A change at the deepest level: every memo above it draws again.
        RenderCache.verifiesRenderMemo = true
        #expect(app.send(KeyEvent(key: .enter)) && twin.send(KeyEvent(key: .enter)), "precondition: the button took the key")
        frame(app, twin)
        frame(app, twin)
        full = fullRender(twin)
        frame(app)
        #expect(app.screen.joined().contains("extra"))
        expectDeclaredOnce(app, as: full)
        for _ in 0..<(2 * Int(AnimationStore.keepPasses)) { frame(app, twin) }
        expectDeclaredOnce(app, as: full)
        #expect(app.animations.count == twin.animations.count)
        #expect(app.renderCache.renderMemoMismatches.isEmpty, "\(app.renderCache.renderMemoMismatches)")
    }
}
