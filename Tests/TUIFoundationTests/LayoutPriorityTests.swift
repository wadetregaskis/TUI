//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutPriorityTests.swift
//
//  The built-in stacks give space by `layoutPriority(_:)`, as SwiftUI's do
//  (deviation L12, fixed by the owner's ruling of 2026-10-13: "we should
//  support layout priority properly"). Each case is one SwiftUI measured on
//  macOS 15.8 (`Tools/SwiftUIProbes/Layout priority/priority.out`), a
//  character of its monospaced font standing for a cell.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Layout priority in the built-in stacks")
struct LayoutPriorityTests {
    private let tenA = "aaaaaaaaaa"
    private let tenB = "bbbbbbbbbb"

    private func lines<V: View>(_ view: V, width: Int, height: Int = 3) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height)).lines.map(\.stripped)
    }

    private func row<V: View>(width: Int, @ViewBuilder _ content: () -> V) -> String {
        lines(HStack(spacing: 0) { content() }, width: width).first ?? ""
    }

    @Test("A child with priority keeps its width and its sibling truncates (SwiftUI: b-priority, a-priority)")
    func priorityKeepsItsWidth() {
        let second = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1)
        }
        #expect(second.hasSuffix(tenB), "\(second)")
        #expect(!second.contains(tenA), "\(second)")
        let first = row(width: 12) {
            Text(tenA).lineLimit(1).layoutPriority(1)
            Text(tenB).lineLimit(1)
        }
        #expect(first.hasPrefix(tenA), "\(first)")
        #expect(!first.contains(tenB), "\(first)")
    }

    @Test("Higher priorities are offered space first, each leaving the lower their minimums (SwiftUI: three-levels)")
    func threeLevels() {
        let drawn = row(width: 15) {
            Text(tenA).lineLimit(1).layoutPriority(2)
            Text(tenB).lineLimit(1)
            Text("cccccccccc").lineLimit(1).layoutPriority(1)
        }
        // SwiftUI: a 10, b 1, c 4.
        #expect(drawn.hasPrefix(tenA), "\(drawn)")
        #expect(drawn.contains("ccc"), "\(drawn)")
        #expect(!drawn.contains("bb"), "\(drawn)")
    }

    @Test("A negative priority gives way to the default (SwiftUI: negative)")
    func negative() {
        let drawn = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(-1)
        }
        #expect(drawn.hasPrefix(tenA), "\(drawn)")
        // The mirror, which a row that ignored priorities would get wrong: it
        // keeps the leading child whole.
        let mirrored = row(width: 12) {
            Text(tenA).lineLimit(1).layoutPriority(-1)
            Text(tenB).lineLimit(1)
        }
        #expect(mirrored.hasSuffix(tenB), "\(mirrored)")
        #expect(!mirrored.contains(tenA), "\(mirrored)")
    }

    @Test("A priority survives a modifier that keeps the layout (SwiftUI: after-foreground … after-tag, in-group)")
    func throughModifiers() {
        let styled = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).foregroundStyle(.red)
        }
        #expect(styled.hasSuffix(tenB), "kept through foregroundStyle: \(styled)")
        let font = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).font(.headline)
        }
        #expect(font.hasSuffix(tenB), "kept through font: \(font)")
        let faded = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).opacity(0.9)
        }
        #expect(faded.hasSuffix(tenB), "kept through opacity: \(faded)")
        let filled = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).background(Color.yellow)
        }
        #expect(filled.hasSuffix(tenB), "kept through background: \(filled)")
        let identified = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).id(1)
        }
        #expect(identified.hasSuffix(tenB), "kept through id: \(identified)")
        let tagged = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).tag(1)
        }
        #expect(tagged.hasSuffix(tenB), "kept through tag: \(tagged)")
        let grouped = row(width: 12) {
            Text(tenA).lineLimit(1)
            Group { Text(tenB).lineLimit(1).layoutPriority(1) }
        }
        #expect(grouped.hasSuffix(tenB), "kept inside a Group: \(grouped)")
        let outside = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).padding(0).layoutPriority(1)
        }
        #expect(outside.hasSuffix(tenB), "written after padding: \(outside)")
    }

    @Test("A priority is lost under a modifier that lays the view out anew (SwiftUI: modifier-after, after-frame)")
    func lostUnderLayoutModifiers() {
        let padded = row(width: 12) {
            Text(tenA).lineLimit(1)
            Text(tenB).lineLimit(1).layoutPriority(1).padding(0)
        }
        // Lost, the two are of one priority and share the row, as SwiftUI's
        // do (modifier-after: 6 and 5).
        #expect(padded == "aaaaa…bbbbb…", "lost under padding: \(padded)")
        // A frame makes the child flexible, which a row draws the same with or
        // without the priority, so the read itself is what shows it lost.
        #expect(ChildView(Text(tenB).layoutPriority(1).frame(minWidth: 0)).layoutPriority == 0)
        #expect(ChildView(Text(tenB).layoutPriority(1).padding(0)).layoutPriority == 0)
    }

    @Test("A child's priority is read through the modifiers that keep it")
    func priorityRead() {
        #expect(ChildView(Text(tenB)).layoutPriority == 0)
        #expect(ChildView(Text(tenB).layoutPriority(2)).layoutPriority == 2)
        #expect(ChildView(Text(tenB).layoutPriority(2).foregroundStyle(.red)).layoutPriority == 2)
        #expect(ChildView(Text(tenB).layoutPriority(2).background(Color.yellow)).layoutPriority == 2)
        #expect(ChildView(Text(tenB).layoutPriority(2).id(1)).layoutPriority == 2)
        #expect(ChildView(Text(tenB).layoutPriority(2).opacity(0.9)).layoutPriority == 2)
    }

    @Test("A flexible child with priority leaves its sibling only its minimum (SwiftUI: flex-priority-vs-text)")
    func flexibleWithPriority() {
        let drawn = row(width: 40) {
            Text(tenA).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            Text(tenB).lineLimit(1)
        }
        #expect(!drawn.contains("bb"), "\(drawn)")
        let without = row(width: 40) {
            Text(tenA).frame(maxWidth: .infinity, alignment: .leading)
            Text(tenB).lineLimit(1)
        }
        #expect(without.hasSuffix(tenB), "without a priority the text keeps its width: \(without)")
    }

    private let threeLines = "one\ntwo\nthree"
    private let otherThree = "four\nfive\nsix"

    private func column<V: View>(height: Int, @ViewBuilder _ content: () -> V) -> [String] {
        lines(VStack(alignment: .leading, spacing: 0) { content() }, width: 20, height: height).map {
            String($0.reversed().drop { $0 == " " }.reversed())
        }
    }

    @Test("A multi-line Text offered fewer rows answers fewer lines, one at least (SwiftUI: vpriority.out, min)")
    func textAnswersAnOfferedHeight() {
        let context = makeRenderContext(width: 20, height: 10)
        func height<V: View>(_ view: V, _ offer: Int?) -> Int {
            measureChild(view, proposal: ProposedViewSize(width: 20, height: offer), context: context).height
        }
        #expect(height(Text(threeLines), 0) == 1)
        #expect(height(Text(threeLines), 2) == 2)
        #expect(height(Text(threeLines), nil) == 3)
        #expect(height(Text(threeLines), 5) == 3)
        #expect(height(Text(threeLines).lineLimit(3), 0) == 1)
        #expect(height(Text(threeLines).lineLimit(2...), 0) == 2)
        #expect(height(Text(threeLines).lineLimit(3, reservesSpace: true), 0) == 3)
        #expect(height(Text(threeLines).fixedSize(horizontal: false, vertical: true), 0) == 3)
    }

    @Test("A column gives a multi-line Text's lines by priority (SwiftUI: v-b-priority, v-a-priority)")
    func columnOfTextsByPriority() {
        let second = column(height: 4) {
            Text(threeLines)
            Text(otherThree).layoutPriority(1)
        }
        // The text cut to one line folds the rest into it, truncated, as a
        // `lineLimit(1)` does.
        #expect(second[0].hasPrefix("one") && Array(second.dropFirst()) == ["four", "five", "six"], "\(second)")
        let first = column(height: 4) {
            Text(threeLines).layoutPriority(1)
            Text(otherThree)
        }
        #expect(Array(first.prefix(3)) == ["one", "two", "three"] as [String], "\(first)")
        #expect(first.count == 4 && first[3].hasPrefix("four"), "\(first)")
    }

    @Test("Without a priority a column shares its rows; a text that cannot shrink keeps them (SwiftUI: v-equal, v-b-priority-a-fixed, v-b-priority-a-reserves)")
    func columnOfTextsShares() throws {
        let equal = column(height: 4) {
            Text(threeLines)
            Text(otherThree)
        }
        #expect(equal.count == 4 && equal[0] == "one" && equal[1].hasPrefix("two") && equal[2] == "four", "\(equal)")
        #expect(equal[3].hasPrefix("five"), "\(equal)")
        let fixed = column(height: 4) {
            Text(threeLines).fixedSize(horizontal: false, vertical: true)
            Text(otherThree).layoutPriority(1)
        }
        try #require(fixed.count == 4 && Array(fixed.prefix(3)) == ["one", "two", "three"], "\(fixed)")
        #expect(fixed[3].hasPrefix("four"), "\(fixed)")
        let reserving = column(height: 4) {
            Text(threeLines).lineLimit(2...)
            Text(otherThree).layoutPriority(1)
        }
        #expect(reserving.count == 4 && reserving[0] == "one" && reserving[2] == "four", "\(reserving)")
        #expect(reserving[3].hasPrefix("five"), "\(reserving)")
    }

    /// The column's distribution is the row's, along the other axis, as the
    /// columns of `Text`s above show (`vpriority.out`).
    @Test("The distribution offers the higher priority its length first, the lower keeping their minimums")
    func distributionByPriority() {
        // Two fixed children of 3 that cannot shrink, in 4: leading first
        // without priorities…
        #expect(LinearSpace.distribute(naturalSizes: [3, 3], isFlexible: [false, false], available: 4) == [3, 1])
        // …and the second first with one, the first keeping its minimum of 1.
        #expect(
            LinearSpace.distribute(
                naturalSizes: [3, 3], isFlexible: [false, false], available: 4,
                priorities: [0, 1], minimumSize: { _ in 1 }) == [1, 3])
        // Three levels, as SwiftUI's three-levels case: 10, 1, 4 in 15.
        #expect(
            LinearSpace.distribute(
                naturalSizes: [10, 10, 10], isFlexible: [false, false, false], available: 15,
                priorities: [2, 0, 1], minimumSize: { _ in 1 }) == [10, 1, 4])
        // Gaps are charged between the children that occupy the axis.
        #expect(
            LinearSpace.distribute(
                naturalSizes: [3, 3], isFlexible: [false, false], available: 5, spacing: 1,
                priorities: [0, 1], minimumSize: { _ in 1 }) == [1, 3])
    }

    @Test("Where not even the minimums fit, the highest priority stays and the lowest go")
    func tooTightForTheMinimums() {
        func deal(_ priorities: [Double], in available: Int, spacing: Int) -> [Int] {
            LinearSpace.distribute(
                naturalSizes: priorities.map { _ in 1 }, isFlexible: priorities.map { _ in false }, available: available,
                spacing: spacing, priorities: priorities, minimumSize: { _ in 1 })
        }
        #expect(deal([1, 0, 0, 0], in: 5, spacing: 1) == [1, 1, 1, 0])
        #expect(deal([0, 0, 0, 1], in: 5, spacing: 1) == [1, 1, 0, 1])
        // More gaps than room, which left nothing for anything.
        #expect(deal([1] + [Double](repeating: 0, count: 11), in: 5, spacing: 1) == [1, 1, 1] + [Int](repeating: 0, count: 9))
        #expect(deal([1] + [Double](repeating: 0, count: 10), in: 5, spacing: 0) == [1, 1, 1, 1, 1] + [Int](repeating: 0, count: 6))
        #expect(deal([0, 1], in: 1, spacing: 3) == [0, 1])
        #expect(deal([0, 1], in: 0, spacing: 0) == [0, 0])
    }

    @Test("A crowded column keeps its title")
    func titleStays() {
        let drawn = lines(
            VStack(spacing: 1) {
                Text("Title").layoutPriority(1)
                Text("One")
                Text("Two")
                Text("Three")
            }, width: 8, height: 5)
        #expect(drawn.contains { $0.contains("Title") }, "\(drawn)")
        #expect(drawn.contains { $0.contains("One") } && drawn.contains { $0.contains("Two") }, "\(drawn)")
    }

    @Test("A lower child's minimum is measured only where it decides something")
    func minimumMeasuredOnlyWhenItDecides() {
        var asked: [Int] = []
        func deal(_ naturals: [Int], fills: [Bool], in available: Int, priorities: [Double]) -> [Int] {
            asked = []
            return LinearSpace.distribute(
                naturalSizes: naturals, isFlexible: fills, available: available, spacing: 2,
                priorities: priorities, minimumSize: { index in
                    asked.append(index)
                    return 1
                })
        }
        // A board given its room first beside a sidebar, both whole: nothing
        // to reserve, so the sidebar is not asked for its minimum.
        #expect(deal([22, 20], fills: [false, false], in: 60, priorities: [1, 0]) == [22, 20])
        #expect(asked.isEmpty, "measured the minimums of \(asked)")
        // Three levels that all fit, as many.
        #expect(deal([5, 6, 7], fills: [false, false, false], in: 40, priorities: [2, 0, 1]) == [5, 6, 7])
        #expect(asked.isEmpty, "measured the minimums of \(asked)")
        // One cell short: the sidebar keeps its minimum, and the board its room.
        #expect(deal([22, 20], fills: [false, false], in: 43, priorities: [1, 0]) == [22, 19])
        #expect(asked == [1])
        // A higher child that fills takes all it is offered, so what the lower
        // one reserves decides its share even though everything would fit.
        #expect(deal([22, 20], fills: [true, false], in: 60, priorities: [1, 0]) == [57, 1])
        #expect(asked == [1])
    }

    @Test("HStackLayout gives space by priority as HStack does")
    func stackLayout() {
        let drawn =
            lines(
                HStackLayout(spacing: 0) {
                    Text(tenA).lineLimit(1)
                    Text(tenB).lineLimit(1).layoutPriority(1)
                }, width: 12
            ).first ?? ""
        #expect(drawn.hasSuffix(tenB), "\(drawn)")
    }

    @Test("Without priorities nothing changes, and no minimum is measured")
    func noPrioritiesNoChange() {
        let children = [ChildView]()
        #expect(ChildView.layoutPriorities(of: children) == nil)
        #expect(LinearSpace.distribute(naturalSizes: [10, 10], isFlexible: [false, false], available: 12) == [10, 2])
    }

    @Test("Gap beside zero-width Spacer is given back under layoutPriority")
    func zeroWidthSpacerUnderPriorityGivesBackGap() {
        let drawn = lines(
            HStack(spacing: 1) {
                Text("abc").layoutPriority(1)
                Spacer(minLength: 0)
            }, width: 3, height: 1
        ).first ?? ""
        #expect(drawn == "abc", "Expected 'abc', got '\(drawn)'")

        #expect(
            LinearSpace.distribute(
                naturalSizes: [3, 0], isFlexible: [false, true], available: 3, spacing: 1,
                isSpacer: { $0 == 1 }, priorities: [1, 0], minimumSize: { _ in 0 }
            ) == [3, 0]
        )
    }

    @Test("A Spacer left out under layoutPriority gets nothing on the second deal, so the row still fits")
    func zeroWidthSpacerStaysOutOnSecondDeal() {
        // Before: [3, 1, 2] and two gaps, 8 cells in 7, and "de" clipped.
        let isSpacer = { (index: Int) -> Bool in index == 1 }
        let noMinimum = { (_: Int) -> Int? in 0 }
        let three: [Int] = LinearSpace.distribute(
            naturalSizes: [3, 0, 2], isFlexible: [false, true, false], available: 7, spacing: 1,
            isSpacer: isSpacer, priorities: [1, 0, 0], minimumSize: noMinimum)
        #expect(three == [3, 0, 2] as [Int])
        let two: [Int] = LinearSpace.distribute(
            naturalSizes: [3, 0], isFlexible: [false, true], available: 4, spacing: 1,
            isSpacer: isSpacer, priorities: [1, 0], minimumSize: noMinimum)
        #expect(two == [3, 0] as [Int])
        let drawn = lines(
            HStack(spacing: 1) {
                Text("abc").layoutPriority(1)
                Spacer(minLength: 0)
                Text("de")
            }, width: 7, height: 1
        ).first ?? ""
        #expect(drawn.hasPrefix("abc de"), "got '\(drawn)'")
    }

    @Test("A NaN layoutPriority is treated as 0 rather than vanishing or breaking sort order")
    func nanLayoutPriorityActsAsZero() {
        let drawn = row(width: 10) {
            Text("Keep")
            Text("Gone").layoutPriority(.nan)
        }
        #expect(drawn.contains("Keep"), "got '\(drawn)'")
        #expect(drawn.contains("Gone"), "NaN priority vanished: '\(drawn)'")
        #expect(ChildView(Text("Gone").layoutPriority(.nan)).layoutPriority == 0)

        let priorities: [Double] = [
            1, .nan, 0, .nan, 2, 0, .nan, -1, 1, .nan,
            0, 2, .nan, -1, 0, .nan, 1, 0, .nan, 0,
        ]
        let normalized = priorities.map { $0.isNaN ? 0 : $0 }
        let naturals = [Int](repeating: 4, count: priorities.count)
        let flexible = [Bool](repeating: false, count: priorities.count)
        let room = LinearSpace.distribute(
            naturalSizes: naturals, isFlexible: flexible, available: 40,
            priorities: priorities, minimumSize: { _ in 1 })
        let expectedRoom = LinearSpace.distribute(
            naturalSizes: naturals, isFlexible: flexible, available: 40,
            priorities: normalized, minimumSize: { _ in 1 })
        #expect(room == expectedRoom)

        let tight = LinearSpace.distribute(
            naturalSizes: naturals, isFlexible: flexible, available: 10,
            priorities: priorities, minimumSize: { _ in 1 })
        let expectedTight = LinearSpace.distribute(
            naturalSizes: naturals, isFlexible: flexible, available: 10,
            priorities: normalized, minimumSize: { _ in 1 })
        #expect(tight == expectedTight)
    }
}
