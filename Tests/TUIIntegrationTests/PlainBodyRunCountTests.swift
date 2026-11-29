//  🖥️ TUI — A Terminal UI framework for Swift
//  PlainBodyRunCountTests.swift
//
//  How many times a plain composite's `body` runs in a frame, and on whose
//  behalf: the real render loop (`HeadlessApp`), a leaf's `@State` written
//  between frames, each run classified by the stack that made it. The study
//  that read these lines is recorded in Documentation/Historical/State and
//  dynamic properties/When a body runs - the plain-body memo.md.
//
//  Created by Wade Tregaskis
//  License: MIT

// Each run is classified by the call stack, which wasip1 cannot read
// (`Thread.callStackSymbols`).
#if !canImport(WASILibc)

import Foundation
import Observation
import Testing
import TUITestProcess

@testable import TUI
@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

// MARK: - The log

/// Every body run in the scene, by tag, with who asked for it. Global rather
/// than a field of the views, so a view under test holds nothing a plain view
/// would not; the tests run one at a time on the main actor and clear it.
@MainActor
private enum BodyLog {
    static var runs: [String: [String]] = [:]
    static var write: (() -> Void)?
    /// Written only when a test says so: the stack walk is slow.
    static var classifying = true

    static func note(_ tag: String) {
        runs[tag, default: []].append(classifying ? cause() : "?")
    }

    /// What one frame's symbol names, of the three functions `cause()` looks for.
    private struct Names {
        let measure: Bool
        let evaluate: Bool
        let drawMeasure: Bool

        init(_ symbol: String) {
            measure = symbol.contains("measureCompositeBody")
            evaluate = symbol.contains("evaluateCompositeBody")
            drawMeasure = symbol.contains("measureFixedByRendering")
        }
    }

    /// What each return address seen names. Symbolicating the whole stack at
    /// every body run (`Thread.callStackSymbols`) was most of what this suite
    /// cost (89 s of a serial run), while the stack's addresses are cheap to
    /// read and the same few hundred functions ask for every body: so each
    /// address is symbolicated once, and a stack is read from its addresses.
    private static var names: [UInt: Names] = [:]

    /// Who asked: the first framework function that says, reading the stack
    /// from the body outwards.
    private static func cause() -> String {
        let addresses = Thread.callStackReturnAddresses.map(\.uintValue)
        let unnamed = addresses.filter { names[$0] == nil }
        if !unnamed.isEmpty {
            #if canImport(Darwin)
                // Only the addresses not seen yet, each named by the lookup
                // `backtrace_symbols` (and so `callStackSymbols`) makes for a
                // frame, `dladdr`: a new view's body costs a lookup or two,
                // not the whole stack's.
                for address in unnamed { names[address] = Names(Self.symbol(at: address)) }
            #else
                let symbols = Thread.callStackSymbols
                // The same stack but for its innermost frames, this function's
                // and Foundation's, which name none of the three: frame by
                // frame, when the two are as deep. Should they ever not be,
                // this stack is read from its symbols alone, as it always was.
                guard symbols.count == addresses.count else { return cause(of: symbols.map(Names.init)) }
                for (address, symbol) in zip(addresses, symbols) { names[address] = Names(symbol) }
            #endif
        }
        return cause(of: addresses.compactMap { names[$0] })
    }

    #if canImport(Darwin)
        /// The symbol `address` falls in, as `dladdr` finds it for
        /// `backtrace_symbols`; `""` where there is none to name.
        private static func symbol(at address: UInt) -> String {
            var info = unsafe Dl_info()
            guard unsafe dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0,
                let name = unsafe info.dli_sname
            else { return "" }
            return unsafe String(cString: name)
        }
    #endif

    private static func cause(of stack: [Names]) -> String {
        let underDrawMeasure = stack.contains(where: \.drawMeasure)
        for frame in stack {
            if frame.measure { return "measure" }
            if frame.evaluate { return underDrawMeasure ? "render-to-measure" : "render" }
        }
        return "other"
    }

    static func reset() {
        runs = [:]
        write = nil
    }

    static func take() -> [String: [String]] {
        defer { runs = [:] }
        return runs
    }
}

// MARK: - The views

/// A leaf holding the state a frame's key press writes.
private struct Leaf: View {
    @State private var count = 0

    var body: some View {
        BodyLog.note("leaf")
        BodyLog.write = { count += 1 }
        return Text(verbatim: "leaf \(count)")
    }
}

/// A plain sibling: one small value field.
private struct Plain: View {
    let tag: String

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: tag)
    }
}

private struct WithState: View {
    let tag: String
    @State private var untouched = 0

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: "\(tag) \(untouched)")
    }
}

@Observable
private final class Model {
    var value = 0
}

private struct ReadsObservable: View {
    let tag: String
    let model: Model

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: "\(tag) \(model.value)")
    }
}

private struct WithClosure: View {
    let tag: String
    let action: () -> Void

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: tag)
    }
}

private struct ReadsEnvironment: View {
    let tag: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: "\(tag) \(isEnabled)")
    }
}

private struct HoldsArray: View {
    let tag: String
    let items: [Int]

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: "\(tag) \(items.count)")
    }
}

/// Comparable by the app's own word: the memo that exists today.
private struct EquatablePlain: View, Equatable {
    let tag: String

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: tag)
    }
}

/// A row of a `ForEach` over `Equatable` elements: the other memo that exists.
private struct RowOf: View {
    let tag: String

    var body: some View {
        BodyLog.note(tag)
        return Text(verbatim: tag)
    }
}

/// A nest whose stored value has stable bytes and holds no closure.
private struct PodNest3: View {
    let seed: Int
    var body: some View {
        BodyLog.note("pod3")
        return VStack { Text(verbatim: "3"); PodNest2(seed: seed + 1) }
    }
}
private struct PodNest2: View {
    let seed: Int
    var body: some View {
        BodyLog.note("pod2")
        return VStack { Text(verbatim: "2"); PodNest1(seed: seed + 1) }
    }
}
private struct PodNest1: View {
    let seed: Int
    var body: some View {
        BodyLog.note("pod1")
        return Text(verbatim: "1 \(seed)")
    }
}

/// The same, each level holding a fresh array its parent's body made.
private struct ArrayNest3: View {
    let items: [Int]
    var body: some View {
        BodyLog.note("arr3")
        return VStack { Text(verbatim: "3"); ArrayNest2(items: items + [2]) }
    }
}
private struct ArrayNest2: View {
    let items: [Int]
    var body: some View {
        BodyLog.note("arr2")
        return VStack { Text(verbatim: "2"); ArrayNest1(items: items + [1]) }
    }
}
private struct ArrayNest1: View {
    let items: [Int]
    var body: some View {
        BodyLog.note("arr1")
        return Text(verbatim: "1 \(items.count)")
    }
}

/// A leaf whose `onChange` writes state of its own: its frame is walked again
/// (`FrameSettling`).
private struct SettlingLeaf: View {
    @State private var count = 0
    @State private var derived = 0

    var body: some View {
        BodyLog.note("leaf")
        BodyLog.write = { count += 1 }
        return Text(verbatim: "leaf \(count) \(derived)")
            .onChange(of: count) { _, new in derived = new }
    }
}

/// The state above the siblings, and read by neither of them.
private struct ParentWrites<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var count = 0

    var body: some View {
        BodyLog.note("parent")
        BodyLog.write = { count += 1 }
        return VStack {
            Text(verbatim: "parent \(count)")
            content
        }
    }
}

/// Parent state with the siblings built in its body, as they normally are:
/// their values are made again when it runs.
private struct ParentBuilds: View {
    @State private var count = 0

    var body: some View {
        BodyLog.note("parent")
        BodyLog.write = { count += 1 }
        return VStack {
            Text(verbatim: "parent \(count)")
            Plain(tag: "a")
            Plain(tag: "b")
        }
    }
}

/// A static tree of composites, 64 leaves, as `fan-leaf` in the comparison.
private struct FanThree: View {
    let seed: Int
    var body: some View {
        BodyLog.note("fan")
        return VStack {
            FanTwo(seed: seed &* 4)
            FanTwo(seed: seed &* 4 &+ 1)
            FanTwo(seed: seed &* 4 &+ 2)
            FanTwo(seed: seed &* 4 &+ 3)
        }
    }
}
private struct FanTwo: View {
    let seed: Int
    var body: some View {
        BodyLog.note("fan")
        return HStack {
            FanOne(seed: seed &* 4)
            FanOne(seed: seed &* 4 &+ 1)
            FanOne(seed: seed &* 4 &+ 2)
            FanOne(seed: seed &* 4 &+ 3)
        }
    }
}
private struct FanOne: View {
    let seed: Int
    var body: some View {
        BodyLog.note("fan")
        return HStack {
            FanLeaf(seed: seed &* 4)
            FanLeaf(seed: seed &* 4 &+ 1)
            FanLeaf(seed: seed &* 4 &+ 2)
            FanLeaf(seed: seed &* 4 &+ 3)
        }
    }
}
private struct FanLeaf: View {
    let seed: Int
    var body: some View {
        BodyLog.note("fan")
        return Text(verbatim: "\(seed % 10)")
    }
}

/// Every leaf of the tree changes with the state above it: nothing can be saved.
private struct ChurnPage: View {
    @State private var tick = 0

    var body: some View {
        BodyLog.write = { tick += 1 }
        return VStack {
            ForEach(0..<16, id: \.self) { row in
                ChurnRow(value: row &+ tick)
            }
        }
    }
}

private struct ChurnRow: View {
    let value: Int

    var body: some View {
        BodyLog.note("churn")
        return HStack {
            Text(verbatim: "\(value)")
            Text(verbatim: "\(value &* 2)")
        }
    }
}

// MARK: - The scenarios

private struct ProbeApp<Content: View>: App {
    let content: Content
    // swiftlint:disable:next unavailable_function
    init() { fatalError("built with its content") }
    init(content: Content) { self.content = content }
    var body: some Scene { WindowGroup { content } }
}

@MainActor
@Suite("How many times a plain body runs in a frame", .serialized)
struct PlainBodyRunCountTests {
    /// What one frame ran, tag by tag.
    struct Frame {
        let runs: [String: [String]]

        func summary(_ tag: String) -> String {
            let list = runs[tag] ?? []
            var byCause: [String: Int] = [:]
            for cause in list { byCause[cause, default: 0] += 1 }
            let causes = byCause.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
            return "\(list.count) (\(causes))"
        }

        func count(_ tag: String) -> Int { runs[tag]?.count ?? 0 }
    }

    struct Report {
        let cold: Frame
        let idle: Frame
        let written: Frame
        let walksOfWritten: Int
    }

    /// A cold frame, a frame with nothing written, then a written one, and a
    /// line a reader can compare against the study's table.
    @discardableResult
    private func run<V: View>(_ name: String, tags: [String], @ViewBuilder _ content: () -> V) -> Report {
        BodyLog.reset()
        let app = HeadlessApp(ProbeApp(content: content()), width: 60, height: 20)
        app.frame(atNanos: 0)
        // A body that wrote or a type first learned reading settles here; the
        // lines below read frames past that.
        app.frame(atNanos: 16_700_000)
        let cold = Frame(runs: BodyLog.take())
        app.frame(atNanos: 33_400_000)
        let idle = Frame(runs: BodyLog.take())
        BodyLog.write?()
        let before = app.effectSettling
        app.frame(atNanos: 50_100_000)
        let written = Frame(runs: BodyLog.take())
        let after = app.effectSettling
        let walks = 1 + (after.rewalks - before.rewalks)
        for tag in tags {
            print(
                "[bodyruns] \(name) \(tag): written=\(written.summary(tag)) idle=\(idle.summary(tag))"
                    + " first-two=\(cold.summary(tag)) walks=\(walks)")
        }
        return Report(cold: cold, idle: idle, written: written, walksOfWritten: walks)
    }

    @Test("Siblings in stacks, and each kind of field")
    func siblings() {
        run("vstack", tags: ["leaf", "a", "b"]) {
            VStack {
                Leaf()
                Plain(tag: "a")
                Plain(tag: "b")
            }
        }
        run("hstack", tags: ["leaf", "a", "b"]) {
            HStack {
                Leaf()
                Plain(tag: "a")
                Plain(tag: "b")
            }
        }
        run("zstack", tags: ["leaf", "a", "b"]) {
            ZStack {
                Leaf()
                Plain(tag: "a")
                Plain(tag: "b")
            }
        }
        run("modifiers", tags: ["padding", "frame", "maxframe", "border", "bg", "fixed"]) {
            VStack {
                Leaf()
                Plain(tag: "padding").padding(1)
                Plain(tag: "frame").frame(width: 20)
                Plain(tag: "maxframe").frame(maxWidth: .infinity)
                Plain(tag: "border").border()
                Plain(tag: "bg").background(Color.red)
                Plain(tag: "fixed").fixedSize()
            }
        }
        run("state", tags: ["s"]) {
            VStack {
                Leaf()
                WithState(tag: "s")
            }
        }
        let model = Model()
        run("observable", tags: ["o"]) {
            VStack {
                Leaf()
                ReadsObservable(tag: "o", model: model)
            }
        }
        run("closure", tags: ["c"]) {
            VStack {
                Leaf()
                WithClosure(tag: "c", action: {})
            }
        }
        run("environment", tags: ["e"]) {
            VStack {
                Leaf()
                ReadsEnvironment(tag: "e")
            }
        }
        run("array", tags: ["r"]) {
            VStack {
                Leaf()
                HoldsArray(tag: "r", items: [1, 2, 3])
            }
        }
    }

    @Test("A parent's write, and the two memos that exist")
    func parentAndMemos() {
        run("parent-content", tags: ["parent", "a", "b"]) {
            ParentWrites {
                Plain(tag: "a")
                Plain(tag: "b")
            }
        }
        run("parent-builds", tags: ["parent", "a", "b"]) { ParentBuilds() }
        run("equatable", tags: ["q"]) {
            VStack {
                Leaf()
                EquatablePlain(tag: "q").equatable()
            }
        }
        run("foreach", tags: ["row-1", "row-2"]) {
            VStack {
                Leaf()
                ForEach([1, 2], id: \.self) { RowOf(tag: "row-\($0)") }
            }
        }
    }

    @Test("Nesting: a value with stable bytes, and one with a fresh address")
    func nesting() {
        run("nest-pod", tags: ["pod3", "pod2", "pod1"]) {
            VStack {
                Leaf()
                PodNest3(seed: 0)
            }
        }
        run("nest-array", tags: ["arr3", "arr2", "arr1"]) {
            VStack {
                Leaf()
                ArrayNest3(items: [3])
            }
        }
    }

    @Test("A frame walked again, and containers that measure otherwise")
    func walksAndContainers() {
        run("settling", tags: ["leaf", "a"]) {
            VStack {
                SettlingLeaf()
                Plain(tag: "a")
            }
        }
        run("scrollview", tags: ["a"]) {
            ScrollView {
                VStack {
                    Leaf()
                    Plain(tag: "a")
                }
            }
        }
        run("lazyvstack", tags: ["a"]) {
            ScrollView {
                LazyVStack {
                    Leaf()
                    Plain(tag: "a")
                }
            }
        }
        run("list", tags: ["a"]) {
            VStack {
                Leaf()
                List {
                    Plain(tag: "a")
                }
            }
        }
        run("overlay", tags: ["base", "over"]) {
            VStack {
                Leaf()
                Plain(tag: "base").overlay { Plain(tag: "over") }
            }
        }
        run("button-label", tags: ["a"]) {
            VStack {
                Leaf()
                Button(action: {}, label: { Plain(tag: "a") })
            }
        }
        run("viewthatfits", tags: ["a", "b"]) {
            VStack {
                Leaf()
                ViewThatFits {
                    Plain(tag: "a")
                    Plain(tag: "b")
                }
            }
        }
        run("group-hstack", tags: ["a"]) {
            HStack {
                Leaf()
                Group { Plain(tag: "a") }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// One written frame's allocations and body runs, past the warm-up, with no
    /// stack walks to count.
    private func price<V: View>(_ name: String, tag: String, @ViewBuilder _ content: () -> V) {
        BodyLog.reset()
        BodyLog.classifying = false
        defer { BodyLog.classifying = true }
        let app = HeadlessApp(ProbeApp(content: content()), width: 100, height: 30)
        var nanos: Int64 = 0
        for _ in 0..<4 {
            app.frame(atNanos: nanos)
            nanos += 16_700_000
        }
        _ = BodyLog.take()
        var counts: [Int] = []
        var bodies: [Int] = []
        for _ in 0..<5 {
            BodyLog.write?()
            let frameAt = nanos
            counts.append(AllocationCount.during { app.frame(atNanos: frameAt) })
            bodies.append(BodyLog.take()[tag]?.count ?? 0)
            nanos += 16_700_000
        }
        let cache = app.renderCache
        print(
            "[price] \(name): allocations \(counts) bodies(\(tag)) \(bodies)"
                + " stores=\(cache.stats.stores) hits=\(cache.stats.hits) misses=\(cache.stats.misses)"
                + " subtreeClears=\(cache.stats.subtreeClears)")
    }

    @Test("What a written frame allocates")
    func prices() {
        price("fan64-leaf", tag: "fan") {
            VStack {
                Leaf()
                FanThree(seed: 1)
            }
        }
        price("churn16", tag: "churn") { ChurnPage() }
        price("parent-builds", tag: "a") { ParentBuilds() }
    }
}

#endif
