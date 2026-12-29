//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueHashArrayTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

// MARK: - Shapes

/// `array`'s elements in a buffer of their own: `Array(_:)` of an array, or of
/// a contiguous array, shares its buffer, and a copy is what the tests need.
private func copied<Element>(_ array: [Element]) -> [Element] {
    array.indices.map { array[$0] }
}

/// A payload enum that has not opted in: its plan bypasses, so an array of it
/// is hashed by its buffer's address.
private enum UnplannedChoice {
    case number(Int)
    case word(UInt32)
}

/// A tree: a type that holds an array of itself.
private struct Branch {
    let name: String
    let children: [Self]
}

/// How many times a ``WordsRow``'s body ran: held by reference, so every row
/// holding one counter hashes it alike.
@MainActor
private final class BodyRuns {
    var count = 0
}

/// A row of numbered words, from an array its maker builds afresh, as the mail
/// client's body hands its `ForEach` `Array(items.enumerated())`. An array of
/// tuples, so not `Equatable`: nothing but the value hash tells two apart.
private struct WordsRow: View {
    let pairs: [(offset: Int, element: String)]
    let runs: BodyRuns

    init(_ words: [String], runs: BodyRuns) {
        self.pairs = Array(words.enumerated())
        self.runs = runs
    }

    var body: some View {
        runs.count += 1
        return Text(verbatim: pairs.map { "\($0.offset) \($0.element)" }.joined(separator: " "))
    }
}

// MARK: - Tests

/// An array's bytes are its buffer's address, so two equal arrays made apart —
/// as a body makes `Array(items.enumerated())` each time it runs — hashed
/// apart, and whether a view holding one was served from a memo was the
/// allocator's choice: a release build, which frees sooner and so was handed
/// the old buffer back, was served where a debug build was not (`Stress
/// --check-counts`, `mail-idle open`, 8154 bodies against 8155, of which this
/// is half: ARRAY-HASH). So an array is hashed by its elements, up to
/// ``ValueHashPlans/arrayElementsHashed`` of them, as a string is by its code units.
@MainActor
@Suite("An array hashes by its elements, not its buffer's address")
struct ValueHashArrayTests {
    private let plans = ValueHashPlans()

    private func hash<T>(_ value: T) -> Int? {
        withUnsafePointer(to: value) { unsafe plans.valueHash(at: $0) }
    }

    private func buffer<T>(_ array: [T]) -> UInt? {
        array.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
    }

    @Test("Equal arrays made apart hash alike, and different ones apart")
    func equalArraysHashAlike() throws {
        let words = ["volatile", "harbor", "beacon", "a string past fifteen code units"]
        let first = copied(words)
        let same = copied(words)
        // Two buffers, or the test proves nothing.
        try #require(buffer(first) != nil && buffer(first) != buffer(same))
        let firstHash = try #require(hash(first))
        #expect(hash(same) == firstHash)
        #expect(hash(words.map { $0 + "!" }) != firstHash)
        #expect(hash(first + ["more"]) != firstHash)
        #expect(hash(Array(first.reversed())) != firstHash)
        // The empty array, and one whose element is an empty string.
        #expect(hash([String]()) != hash([""]))
        // Elements of plain data, read as one run, and a tuple of a word and a
        // string, as `enumerated()` makes.
        #expect(hash(Array(0..<10)) == hash(copied(Array(0..<10))))
        #expect(hash(Array(0..<10)) != hash(Array(1..<11)))
        #expect(hash([1, 2]) != hash([2, 1]))
        let pairs = Array(words.enumerated())
        let pairsAgain = Array(words.enumerated())
        try #require(buffer(pairs) != buffer(pairsAgain))
        #expect(hash(pairs) != nil && hash(pairs) == hash(pairsAgain))
        #expect(hash(pairs) != hash(Array(words.reversed().enumerated())))
        // Arrays of arrays.
        #expect(hash([first, same]) == hash([same, first]))
        #expect(hash([first, same]) != hash([first]))
        withExtendedLifetime((first, same, pairs, pairsAgain)) {}
    }

    @Test("A contiguous array and a slice hash by their elements too")
    func contiguousArraysAndSlices() throws {
        let first = ContiguousArray((0..<6).map { "row \($0) of a long-enough list" })
        let same = ContiguousArray((0..<6).map { "row \($0) of a long-enough list" })
        #expect(hash(first) != nil && hash(first) == hash(same))
        #expect(hash(first) != hash(ContiguousArray(first.dropLast())))
        let array = Array(first)
        // A slice of one array and an equal slice of another, at the same
        // indices, alike; at other indices, apart, though `==`: a body that
        // reads its indices draws them differently.
        let slice = array[1..<4]
        // Not `Array(_:)`, which shares a contiguous array's buffer.
        let sameSlice = copied(array)[1..<4]
        func base(_ slice: ArraySlice<String>) -> UInt? {
            slice.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
        }
        try #require(base(slice) != base(sameSlice))
        #expect(hash(slice) != nil && hash(slice) == hash(sameSlice))
        let shifted = (Array(repeating: "", count: 3) + array)[4..<7]
        try #require(slice == shifted && slice.startIndex != shifted.startIndex)
        #expect(hash(slice) != hash(shifted))
        #expect(hash(slice) != hash(array[1..<3]))
    }

    @Test("Past the limit, or of elements that bypass, an array is hashed by its bytes")
    func addressFallbacks() {
        // Past the limit: its buffer's address, the same value alike.
        let long = Array(0...ValueHashPlans.arrayElementsHashed)
        let longCopy = long
        #expect(hash(long) != nil && hash(long) == hash(longCopy))
        #expect(hash(long) != hash(Array(0..<ValueHashPlans.arrayElementsHashed)))
        // Elements with no plan: the address too, never a bypass.
        let choices: [UnplannedChoice] = [.number(1), .word(2)]
        #expect(plans.plan(for: UnplannedChoice.self).shape == .bypass)
        let sameChoices = choices
        #expect(hash(choices) != nil && hash(choices) == hash(sameChoices))
    }

    @Test("A view holding an array made afresh hashes as one holding the first")
    func viewsHoldingArrays() throws {
        let runs = BodyRuns()
        let words = ["volatile", "harbor", "beacon"]
        let first = WordsRow(words, runs: runs)
        let same = WordsRow(words, runs: runs)
        try #require(buffer(first.pairs) != buffer(same.pairs))
        let firstHash = try #require(plans.viewValueHash(first))
        #expect(plans.viewValueHash(same) == firstHash)
        #expect(plans.viewValueHash(WordsRow(["volatile"], runs: runs)) != firstHash)
        // A comparison still reads an array of tuples, which is not
        // `Equatable`, by its fields, as before it was hashed by its elements.
        #expect(plans.comparison(for: WordsRow.self) != nil)
    }

    @Test("A type holding an array of itself hashes as deep as the value goes")
    func recursiveArrays() {
        let leaf = Branch(name: "leaf", children: [])
        let tree = Branch(name: "root", children: [Branch(name: "a", children: [leaf]), leaf])
        let again = Branch(name: "root", children: [Branch(name: "a", children: [leaf]), leaf])
        #expect(hash(tree) != nil && hash(tree) == hash(again))
        #expect(hash(tree) != hash(Branch(name: "root", children: [Branch(name: "a", children: []), leaf])))
    }

    /// The plant: two rows, from equal arrays in two buffers, both alive, at one
    /// identity, in one pass. The second is the first's size, served; hashed by
    /// the address, it was measured again.
    @Test("A row made again from an equal array is served from the measure memo")
    func freshEqualArrayIsServed() throws {
        var context = makeRenderContext(width: 80, height: 24)
        let storage = StateStorage()
        context.environment.stateStorage = storage
        context.stateStorage = storage
        context.environment.installVolatileReadTracker(VolatileReadTracker())
        let runs = BodyRuns()
        let words = ["volatile", "harbor", "beacon"]
        let proposal = ProposedViewSize(width: nil, height: nil)
        let first = WordsRow(words, runs: runs)
        let same = WordsRow(words, runs: runs)
        try #require(buffer(first.pairs) != buffer(same.pairs))
        let width = measureChild(first, proposal: proposal, context: context).width
        let ranFirst = runs.count
        try #require(ranFirst > 0)
        #expect(measureChild(same, proposal: proposal, context: context).width == width)
        #expect(runs.count == ranFirst, "served, not measured again")
        // And a different array is measured.
        _ = measureChild(WordsRow(["volatile"], runs: runs), proposal: proposal, context: context)
        #expect(runs.count > ranFirst)
        withExtendedLifetime((first, same)) {}
    }
}
