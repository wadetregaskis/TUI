//  🖥️ TUI — A Terminal UI framework for Swift
//  DynamicPropertyEnumMetatypeTests.swift
//
//  An enum view whose case holds a metatype of one type (`Int.Type`) before a
//  counted value (H-77, UNSAFE-1). Swift stores such a metatype THIN, in no
//  bytes, so `case typed(Int.Type, String)` keeps its `String` at offset 0;
//  the runtime reports the case's payload as the tuple `(Int.Type, String)`,
//  the metatype a pointer and the string at 8. The property walk learned each
//  case's payload type by asking the runtime for a copy of the payload
//  (`swift_reflectionMirror_subscript`, what `Mirror` calls), which moves and
//  copies it by that tuple's layout: it read a `String` from the bytes after
//  the real one and crashed. The same ten lines with `Mirror` crash on
//  macOS 15.8.3 (Swift 6.2.4's runtime), with or without `MallocScribble=1`
//  or ASan (SEGV in `tuple_destroy`, under `EnumImpl::subscript`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// An app property whose `update()` counts in a stored value of its own.
private struct UpdateCounter: DynamicProperty {
    var count = 0

    mutating func update() {
        count += 1
    }
}

/// An enum view with a case holding a metatype before a string, beside one
/// holding a property.
private enum MetatypePage: View {
    case typed(Int.Type, String)
    case counting(UpdateCounter)
    case empty

    var body: some View {
        switch self {
        case .typed(_, let title): Text(verbatim: title)
        case .counting(let counter): Text(verbatim: "count \(counter.count)")
        case .empty: Text(verbatim: "empty")
        }
    }
}

/// The same shape in an `indirect` case, whose payload the walk reads on a
/// copy the runtime makes.
private enum IndirectMetatypePage: View {
    indirect case typed(Int.Type, String)
    case empty

    var body: some View {
        switch self {
        case .typed(_, let title): Text(verbatim: title)
        case .empty: Text(verbatim: "empty")
        }
    }
}

/// A generic enum view, whose payload's declared type names a type
/// parameter: what the case's mangled type is resolved against.
private enum GenericPage<Value: DynamicProperty>: View {
    case holding(Value, String)

    var body: some View {
        switch self {
        case .holding(let value, let title):
            Text(verbatim: "\(title) \((value as? UpdateCounter)?.count ?? -1)")
        }
    }
}

@MainActor
@Suite("An enum view whose case holds a metatype")
struct DynamicPropertyEnumMetatypeTests {
    /// Longer than a small string's fifteen bytes, so the string is on the heap
    /// and a copy at the wrong layout retains a stray word.
    private static let title = String(repeating: "t", count: 40)

    private func lines<V: View>(_ view: V) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: 50, height: 1)).lines.map {
            $0.stripped.trimmingCharacters(in: .whitespaces)
        }
    }

    @Test("A case holding a metatype before a heap string draws, and its string is the one it holds")
    func metatypeBeforeStringDraws() {
        #expect(lines(MetatypePage.typed(Int.self, Self.title)) == [Self.title])
    }

    @Test("An indirect case holding a metatype before a heap string draws")
    func indirectMetatypeBeforeStringDraws() {
        #expect(lines(IndirectMetatypePage.typed(Int.self, Self.title)) == [Self.title])
    }

    @Test("Another case of the same enum still has its payload's property updated")
    func siblingCaseStillUpdated() {
        #expect(lines(MetatypePage.counting(UpdateCounter())) == ["count 1"])
        #expect(lines(MetatypePage.empty) == ["empty"])
    }

    @Test("A generic enum view's payload, typed by its parameter, has its property updated")
    func genericPayloadUpdated() {
        #expect(lines(GenericPage.holding(UpdateCounter(), "held")) == ["held 1"])
    }
}
