//  🖥️ TUI — A Terminal UI framework for Swift
//  UmbrellaEquatableWitnessTests.swift
//
//  TUI's hand-written equalities are not spelled `static func ==`. Each is
//  `@_implements(Equatable, ==(_:_:)) static func _isEqual(_:_:)`: the
//  witness of `Equatable`'s `==`, but not an overload of the operator, so an
//  app's every `a == b` (and above all every `#expect(a == b)`, whose `==` is
//  solved inside a generic closure) has one fewer candidate per type to try.
//  What must not change is what an app's code calls. This file spells every
//  way an app compares two values, through `import TUI` alone as an app
//  writes it, and checks that each reaches the hand-written body.
//
//  Three types stand for the rest: a plain one, `ViewSize`, whose equality
//  leaves out `isNaturalSize`, and a generic one, `SliderTick`, whose
//  equality reads the value and not the label. Two values that differ only
//  there are equal by the hand-written body and by nothing else, so a
//  comparison that reached any other `==` would fail. A pack-generic one,
//  `AnimatableValues` and `TupleView`, has no such tell (its equality is
//  every element's), so for it the file checks that each spelling compiles
//  and answers right.
//
//  The orderings written out are `@_implements(Comparable, <(_:_:))
//  _isLess(_:_:)` for the same reason, and the last-but-one test spells `<`
//  and what `Comparable` builds on it the same way.
//
//  `XCTAssertEqual` is not spelled: nothing here imports XCTest, and it is
//  `T: Equatable` code, which the generic case covers. Nor is `T.==`, which
//  Swift cannot spell for any type: `.==` lexes as one operator.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUI

/// A key whose own `==` is synthesized, so comparing two keys compares their
/// sizes through `Equatable`, and whose hash leaves out what `ViewSize`'s
/// equality leaves out, so two keys equal by it land in one bucket.
private struct SizeKey: Hashable {
    let size: ViewSize

    func hash(into hasher: inout Hasher) {
        hasher.combine(size.width)
        hasher.combine(size.height)
        hasher.combine(size.isWidthFlexible)
        hasher.combine(size.isHeightFlexible)
    }
}

/// `==` in generic code, as a library of an app's own would write it.
private func genericallyEqual<T: Equatable>(_ lhs: T, _ rhs: T) -> Bool { lhs == rhs }

/// `!=` in generic code: `Equatable`'s own, which calls the requirement.
private func genericallyUnequal<T: Equatable>(_ lhs: T, _ rhs: T) -> Bool { lhs != rhs }

/// `<` in generic code.
private func genericallyLess<T: Comparable>(_ lhs: T, _ rhs: T) -> Bool { lhs < rhs }

// The main actor's, because a tick with a label makes a view.
@MainActor
@Suite("A hand-written equality behind @_implements, as an app's code reaches it")
struct UmbrellaEquatableWitnessTests {
    /// Two sizes the hand-written body calls equal and a memberwise one would
    /// not: the same box, one claiming to be a natural size.
    private let size = ViewSize(width: 3, height: 2)
    private let natural = ViewSize(width: 3, height: 2).declaringNaturalSize()
    private let other = ViewSize(width: 4, height: 2)

    /// Two ticks the hand-written body calls equal and a memberwise one would
    /// not: the same value, one with a label.
    private let tick = SliderTick(0.5)
    private let labelled = SliderTick("half", 0.5)
    private let otherTick = SliderTick(0.75)

    @Test("The operators, on a plain type and a generic one")
    func operators() {
        #expect(size.isNaturalSize != natural.isNaturalSize)
        let plainEqual = size == natural
        let plainUnequal = size != natural
        let plainOther = size == other
        #expect(plainEqual)
        #expect(!plainUnequal)
        #expect(!plainOther)
        let tickEqual = tick == labelled
        let tickUnequal = tick != labelled
        let tickOther = tick == otherTick
        #expect(tickEqual)
        #expect(!tickUnequal)
        #expect(!tickOther)
    }

    @Test("#expect's own comparison, which solves `==` inside a generic closure")
    func expectMacro() {
        #expect(size == natural)
        #expect(!(size != natural))
        #expect(size != other)
        #expect(tick == labelled)
        #expect(tick != otherTick)
    }

    @Test("`==` as a function value, stored and passed")
    func functionValues() {
        let sizesEqual: (ViewSize, ViewSize) -> Bool = (==)
        let ticksEqual: (SliderTick<Double>, SliderTick<Double>) -> Bool = (==)
        #expect(sizesEqual(size, natural))
        #expect(!sizesEqual(size, other))
        #expect(ticksEqual(tick, labelled))
        #expect([size, other].elementsEqual([natural, other], by: ==))
        #expect([tick].elementsEqual([labelled], by: ==))
    }

    @Test("`==` and `!=` in generic `Equatable` code")
    func genericCode() {
        #expect(genericallyEqual(size, natural))
        #expect(!genericallyUnequal(size, natural))
        #expect(genericallyUnequal(size, other))
        #expect(genericallyEqual(tick, labelled))
        #expect(!genericallyEqual(tick, otherTick))
    }

    @Test("Optionals: against a value, `.some`, and nil")
    func optionals() {
        let some: ViewSize? = natural
        let none: ViewSize? = nil
        #expect(some == size)
        #expect(some == .some(size))
        #expect(some != nil)
        #expect(none == nil)
        #expect(none != size)
        let someTick: SliderTick<Double>? = labelled
        #expect(someTick == tick)
        #expect(someTick == .some(tick))
        #expect(someTick != nil)
    }

    @Test("Collections: array equality, contains, firstIndex(of:)")
    func collections() {
        let sizes: [ViewSize] = [other, natural]
        let plain: [ViewSize] = [other, size]
        #expect(sizes == plain)
        #expect(sizes.contains(size))
        #expect(sizes.firstIndex(of: size) == 1)
        let ticks: [SliderTick<Double>] = [otherTick, labelled]
        #expect(ticks == [otherTick, tick])
        #expect(ticks.contains(tick))
    }

    @Test("Set and Dictionary membership, through a key's synthesized `==`")
    func hashedMembership() {
        let set: Set<SizeKey> = [SizeKey(size: natural)]
        #expect(set.contains(SizeKey(size: size)))
        #expect(!set.contains(SizeKey(size: other)))
        let dictionary = [SizeKey(size: natural): "natural"]
        #expect(dictionary[SizeKey(size: size)] == "natural")
        #expect(dictionary[SizeKey(size: other)] == nil)
    }

    @Test("A pack-generic type: every spelling compiles and answers")
    func packGeneric() {
        let pair = AnimatableValues(1.0, 2.0)
        let same = AnimatableValues(1.0, 2.0)
        let different = AnimatableValues(1.0, 3.0)
        let pairEqual = pair == same
        let pairUnequal = pair != different
        #expect(pairEqual)
        #expect(pairUnequal)
        #expect(pair == same)
        #expect(genericallyEqual(pair, same))
        #expect(!genericallyEqual(pair, different))
        let pairsEqual: (AnimatableValues<Double, Double>, AnimatableValues<Double, Double>) -> Bool = (==)
        #expect(pairsEqual(pair, same))
        let optional: AnimatableValues<Double, Double>? = pair
        #expect(optional == .some(same))
        #expect([pair, different] == [same, different])
    }

    @Test("An ordering behind @_implements: the operators, generic code, sorting")
    func ordering() {
        let small = Angle.degrees(10)
        let large = Angle.degrees(20)
        let less = small < large
        let greater = small > large
        #expect(less)
        #expect(!greater)
        #expect(small <= large)
        #expect(large >= small)
        #expect(genericallyLess(small, large))
        #expect([large, small].sorted() == [small, large])
        #expect([large, small].min() == small)
        let isLess: (Angle, Angle) -> Bool = (<)
        #expect(isLess(small, large))
        // The generic type: ticks order by value alone, so a label is no tie-break.
        #expect(tick < otherTick)
        #expect(!(labelled < tick) && !(tick < labelled))
        #expect([otherTick, labelled].sorted() == [tick, otherTick])
        #expect(genericallyLess(labelled, otherTick))
        // Synthesized for an enum: the cases in declaration order.
        #expect(ControlSize.mini < .small && ControlSize.large < .extraLarge)
        #expect(ControlSize.allCases.sorted() == ControlSize.allCases)
        #expect(DynamicTypeSize.allCases.sorted() == DynamicTypeSize.allCases)
        #expect(DynamicTypeSize.xxxLarge < .accessibility1)
    }

    @Test("A pack-generic view, whose equality is the main actor's")
    func tupleView() {
        let view = TupleView((Text("a"), Text("b")))
        let same = TupleView((Text("a"), Text("b")))
        let different = TupleView((Text("a"), Text("c")))
        let viewEqual = view == same
        let viewUnequal = view != different
        #expect(viewEqual)
        #expect(viewUnequal)
        #expect(genericallyEqual(view, same))
        #expect([view] == [same])
    }
}
