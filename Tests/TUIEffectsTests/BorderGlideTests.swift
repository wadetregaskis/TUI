//  🖥️ TUI — A Terminal UI framework for Swift
//  BorderGlideTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIEffects
@testable import TUIFoundation
@testable import TUITestSupport

/// A bordered section that gains or loses four rows, with a row below it
/// whose place the stack glides: the mockup's "Hide Panel".
private struct Section: View {
    let showing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("A")
                if showing { Text("X\nX\nX\nX").transition(.opacity) }
            }
            .border()
            Text("B")
        }
    }
}

/// The same across a row: a bordered box that gains four columns, and a
/// column beside it.
private struct SideBySide: View {
    let showing: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 0) {
                Text("A")
                if showing { Text("XXXX").transition(.opacity) }
            }
            .border()
            Text("B")
        }
    }
}

/// A titled box that gains columns.
private struct Titled: View {
    let showing: Bool

    var body: some View {
        ContainerView(title: "T", padding: EdgeInsets()) {
            HStack(spacing: 0) {
                Text("A")
                if showing { Text("XXXXXX").transition(.opacity) }
            }
        } footer: {
            EmptyView()
        }
    }
}

/// A bordered section inside another, each glided by its own change.
private struct Nested: View {
    let showing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Section(showing: showing).border()
            Text("C")
        }
    }
}

/// A section that moves up as it shrinks: rows above it go too.
private struct Moving: View {
    let showing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showing { Text("Y\nY").transition(.opacity) }
            Section(showing: showing)
        }
    }
}

/// A section whose rows keep their room while they leave.
private struct Held: View {
    let showing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("A")
                if showing { Text("X\nX\nX\nX").transition(.opacity) }
            }
            .border()
            Text("B")
        }
        .transitionSpace(.held)
    }
}

/// The section in a lazy stack, which windows its rows.
private struct Lazy: View {
    let showing: Bool

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("A")
                if showing { Text("X\nX\nX\nX").transition(.opacity) }
            }
            .border()
            Text("B")
        }
    }
}

/// A view drawn frame by frame as the run loop draws it: the change's
/// transaction in force for the one pass that shows the change, and none on
/// the frames after it, which only move the clock on.
@MainActor
private final class Frames {
    var context = makeRenderContext(width: 16, height: 12)
    var storage: StateStorage { context.environment.stateStorage! }

    init(reduceMotion: Bool = false) {
        context.environment.canAnimate = true
        context.environment.accessibilityReduceMotion = reduceMotion
    }

    /// `view` at `millis`, under `animation` when the frame carries a change,
    /// with what is drawn past each view drawn in, styling stripped.
    func draw<V: View>(_ view: V, atMillis millis: Int, animating animation: Animation? = nil) -> [String] {
        context.environment.frameNowNanos = Int64(millis) * 1_000_000
        context.environment.transaction = Transaction(animation: animation)
        storage.beginRenderPass()
        defer { storage.endRenderPass() }
        return renderToBuffer(view, context: context).withLayersDrawn().lines.map(\.stripped)
    }
}

/// The row a box's bottom rule is drawn on, or `nil`.
private func bottomRule(_ lines: [String]) -> Int? {
    lines.lastIndex { $0.contains("╰") }
}

/// The row `glyph` is first drawn on, or `nil`.
private func row(of glyph: String, in lines: [String]) -> Int? {
    lines.firstIndex { $0.contains(glyph) }
}

/// The column `glyph` is first drawn at on `line`, in cells, or `nil`.
private func column(of glyph: Character, in line: String) -> Int? {
    line.firstIndex(of: glyph).map { line.distance(from: line.startIndex, to: $0) }
}

@MainActor
@Suite("A bordered box glides to its new size in whole cells")
struct BorderGlideTests {

    /// The mockup's middle column: the bottom rule steps up a row at a time,
    /// and the row below, which the stack glides, stays against it.
    @Test("A box that loses rows draws its rule gliding up, the row below against it")
    func shrinkGlides() {
        let frames = Frames()
        _ = frames.draw(Section(showing: true), atMillis: 0)
        var rules: [Int] = []
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Section(showing: false), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            let rule = bottomRule(lines)
            let below = row(of: "B", in: lines)
            #expect(rule.map { $0 + 1 } == below, "at \(millis) ms the row below is against the rule: \(lines)")
            rule.map { rules.append($0) }
        }
        #expect(rules.first == 6, "\(rules)")
        #expect(rules.last == 2, "\(rules)")
        #expect(zip(rules, rules.dropFirst()).allSatisfy { $0 - $1 <= 1 && $0 >= $1 }, "a row at a time: \(rules)")
        #expect(Set(rules).count == 5, "every row between: \(rules)")
    }

    /// And back: the box draws smaller than its frame at first, and nothing
    /// arriving in it is drawn past its rule.
    @Test("A box that gains rows draws its rule gliding down, nothing drawn past it")
    func growGlides() {
        let frames = Frames()
        _ = frames.draw(Section(showing: false), atMillis: 0)
        var rules: [Int] = []
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Section(showing: true), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            guard let rule = bottomRule(lines) else {
                Issue.record("no rule at \(millis) ms: \(lines)")
                continue
            }
            rules.append(rule)
            #expect(row(of: "B", in: lines) == rule + 1, "at \(millis) ms: \(lines)")
            #expect(!lines[(rule + 1)...].contains { $0.contains("X") }, "at \(millis) ms: \(lines)")
            #expect(lines[1...rule].allSatisfy { $0.hasPrefix("│") || $0.hasPrefix("╰") }, "\(lines)")
        }
        #expect(rules == [2, 2, 3, 3, 4, 4, 5, 5, 6] || rules == [2, 3, 3, 4, 4, 5, 5, 6, 6], "\(rules)")
    }

    @Test("A box that gains columns draws its right rule gliding across, the column beside against it")
    func widthGlides() {
        let frames = Frames()
        _ = frames.draw(SideBySide(showing: false), atMillis: 0)
        var edges: [Int] = []
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                SideBySide(showing: true), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            guard let edge = column(of: "╮", in: lines[0]) else {
                Issue.record("no corner at \(millis) ms: \(lines)")
                continue
            }
            edges.append(edge)
            #expect(column(of: "B", in: lines[0]) == edge + 1, "at \(millis) ms: \(lines)")
            #expect(lines[2].hasPrefix("╰"), "\(lines)")
            #expect(column(of: "╯", in: lines[2]) == edge, "at \(millis) ms: \(lines)")
        }
        #expect(edges.first == 2 && edges.last == 6, "\(edges)")
    }

    /// The mockup's whole point: what was inside the box stays inside its
    /// rule. The rows leaving are drawn where they were, and cut there.
    @Test("What leaves a shrinking box is never drawn past its rule")
    func leavingStaysInside() {
        let frames = Frames()
        _ = frames.draw(Section(showing: true), atMillis: 0)
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Section(showing: false), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            guard let rule = bottomRule(lines) else {
                Issue.record("no rule at \(millis) ms: \(lines)")
                continue
            }
            #expect(!lines[(rule + 1)...].contains { $0.contains("X") }, "at \(millis) ms: \(lines)")
        }
    }

    @Test("Nested boxes glide together, the outer rule a row past the inner's", arguments: [true, false])
    func nestedGlide(shrinking: Bool) {
        let frames = Frames()
        _ = frames.draw(Nested(showing: shrinking), atMillis: 0)
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Nested(showing: !shrinking), atMillis: millis,
                animating: millis == 1000 ? .linear(duration: 1) : nil)
            let rules = lines.indices.filter { lines[$0].contains("╰") }
            #expect(rules.count == 2, "one rule each, none doubled, at \(millis) ms: \(lines)")
            guard rules.count == 2 else { continue }
            #expect(rules[1] == rules[0] + 2, "the row B between: \(lines)")
            #expect(row(of: "B", in: lines) == rules[0] + 1 && row(of: "C", in: lines) == rules[1] + 1, "\(lines)")
        }
    }

    @Test("A box that moves as it shrinks keeps the row below against its rule")
    func movingAndShrinking() {
        let frames = Frames()
        _ = frames.draw(Moving(showing: true), atMillis: 0)
        var tops: [Int] = []
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Moving(showing: false), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            let rule = bottomRule(lines)
            #expect(rule.map { $0 + 1 } == row(of: "B", in: lines), "at \(millis) ms: \(lines)")
            row(of: "╭", in: lines).map { tops.append($0) }
        }
        #expect(tops.first == 2 && tops.last == 0, "the box moves up as it shrinks: \(tops)")
    }

    /// Held, the rows keep their room until they have played, and give it
    /// back at once: the box has no size change to glide while they play.
    @Test("Held, a box keeps its size while its rows leave, then closes at once")
    func heldDoesNotGlide() {
        let frames = Frames()
        _ = frames.draw(Held(showing: true), atMillis: 0)
        let start = frames.draw(Held(showing: false), atMillis: 1000, animating: .linear(duration: 1))
        let half = frames.draw(Held(showing: false), atMillis: 1500)
        #expect(bottomRule(start) == 6 && bottomRule(half) == 6, "\(start) \(half)")
        _ = frames.draw(Held(showing: false), atMillis: 2000)
        let after = frames.draw(Held(showing: false), atMillis: 2100)
        #expect(bottomRule(after) == 2 && row(of: "B", in: after) == 3, "\(after)")
    }

    @Test("A box in a lazy stack glides, the row below against its rule")
    func lazyStackGlides() {
        let frames = Frames()
        _ = frames.draw(Lazy(showing: true), atMillis: 0)
        var rules: [Int] = []
        for millis in stride(from: 1000, through: 2000, by: 125) {
            let lines = frames.draw(
                Lazy(showing: false), atMillis: millis, animating: millis == 1000 ? .linear(duration: 1) : nil)
            let rule = bottomRule(lines)
            #expect(rule.map { $0 + 1 } == row(of: "B", in: lines), "at \(millis) ms: \(lines)")
            rule.map { rules.append($0) }
        }
        #expect(Set(rules).count == 5, "\(rules)")
    }

    @Test("A titled box's top rule is drawn at the width it glides through")
    func titledWidthGlides() {
        let frames = Frames()
        _ = frames.draw(Titled(showing: false), atMillis: 0)
        let start = frames.draw(Titled(showing: true), atMillis: 1000, animating: .linear(duration: 1))
        let half = frames.draw(Titled(showing: true), atMillis: 1500)
        let end = frames.draw(Titled(showing: true), atMillis: 2000)
        let corners = [start, half, end].map { column(of: "╮", in: $0[0]) }
        #expect(corners[0]! < corners[1]! && corners[1]! < corners[2]!, "\(start) \(half) \(end)")
        for lines in [start, half, end] {
            #expect(lines[0].contains("T"), "\(lines)")
            #expect(column(of: "╯", in: lines[2]) == column(of: "╮", in: lines[0]), "\(lines)")
        }
    }

    // MARK: - When it jumps

    @Test("A change nothing animates draws the new size at once")
    func unanimatedJumps() {
        let frames = Frames()
        _ = frames.draw(Section(showing: true), atMillis: 0)
        let lines = frames.draw(Section(showing: false), atMillis: 1000)
        #expect(bottomRule(lines) == 2 && row(of: "B", in: lines) == 3, "\(lines)")
    }

    @Test("Under reduce motion the size jumps")
    func reduceMotionJumps() {
        let frames = Frames(reduceMotion: true)
        _ = frames.draw(Section(showing: true), atMillis: 0)
        let lines = frames.draw(Section(showing: false), atMillis: 1000, animating: .linear(duration: 1))
        #expect(bottomRule(lines) == 2 && row(of: "B", in: lines) == 3, "\(lines)")
    }

    @Test("A box seen for the first time is drawn at its size, not grown from nothing")
    func appearanceDoesNotGlide() {
        let frames = Frames()
        let lines = frames.draw(Section(showing: true), atMillis: 0, animating: .linear(duration: 1))
        #expect(bottomRule(lines) == 6, "\(lines)")
    }

    @Test("Interrupted half-way, the box carries on from where its rule is")
    func interruptedCarriesOn() {
        let frames = Frames()
        _ = frames.draw(Section(showing: true), atMillis: 0)
        _ = frames.draw(Section(showing: false), atMillis: 1000, animating: .linear(duration: 1))
        let half = frames.draw(Section(showing: false), atMillis: 1500)
        #expect(bottomRule(half) == 4, "\(half)")
        let turned = frames.draw(Section(showing: true), atMillis: 1500, animating: .linear(duration: 1))
        #expect(bottomRule(turned) == 4, "turned back from where it was: \(turned)")
        #expect(row(of: "B", in: turned) == 5, "\(turned)")
        let end = frames.draw(Section(showing: true), atMillis: 2600)
        #expect(bottomRule(end) == 6 && row(of: "B", in: end) == 7, "\(end)")
    }

    @Test("A box at rest keeps nothing in the animation store")
    func restingBoxAsksNothing() {
        let frames = Frames()
        _ = frames.draw(Section(showing: true), atMillis: 0)
        // The transition's own arrival is all the store holds.
        let held = frames.storage.animations.count
        _ = frames.draw(Section(showing: true), atMillis: 100, animating: .linear(duration: 1))
        #expect(frames.storage.animations.count == held)
    }
}
