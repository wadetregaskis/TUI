//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewBuilderOptionalExpressionTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

/// Builds `content` as a `@ViewBuilder` closure does, and hands back what it
/// built, so a test can name the built type.
@MainActor
private func built<Content: View>(@ViewBuilder _ content: () -> Content) -> Content {
    content()
}

/// A view model whose view an optional chain reaches.
private struct Model {
    var view: Text { Text("chained") }
}

/// A view when asked for one, and `nil` otherwise.
private func maybe(_ present: Bool, _ title: String = "maybe") -> Text? {
    present ? Text(title) : nil
}

/// An optional view of a type the caller cannot name.
private func opaque() -> (some View)? {
    Text("opaque")
}

/// A builder of the app's own that passes an optional view through.
@ViewBuilder
private func passing(_ view: Text?) -> Text? {
    view
}

/// What a view draws, one string a line, colour stripped.
@MainActor
private func drawn(_ view: some View) -> [String] {
    renderToBuffer(view, context: makeRenderContext(width: 20, height: 8)).lines.map(\.stripped)
}

/// Every way an optional view reaches a `@ViewBuilder` closure builds the
/// optional itself, `Optional<V>`, and draws its view or nothing.
///
/// `ViewBuilder` has two `buildExpression`s: SwiftUI's `(Content) -> Content`
/// and a TUI-only `(Content?) -> Content?`. `Optional` is a `View` when its
/// wrapped type is, so SwiftUI's alone takes every optional expression, with
/// the same type and value as the second gives. These pin that, so the result
/// is the same with the second overload and without it — and is SwiftUI's
/// (each type below is the one SwiftUI's `ViewBuilder` builds, measured on
/// macOS 26's SDK).
///
/// What the second overload does differently is not pinned here, because it
/// is about expressions that are not optional, or do not compile without it:
/// a bare implicit member, `.some(view)` as a statement, compiles only through
/// it (SwiftUI: "type 'View' has no member 'some'"); and where the solver ties
/// the two, it prefers the second, so a view that is not optional can be built
/// wrapped in one. `_EditorPanelChrome.body` is `Optional<Dialog<…>>` and a
/// sidebar `TabView`'s branch `Optional<EnvironmentModifier<…>>` with it, and
/// the bare types without it, as in SwiftUI; so is `counted { Text("x") }`
/// for `func counted<C: View>(@ViewBuilder _ content: () -> C) -> C`.
@MainActor
@Suite("An optional expression in a @ViewBuilder builds the optional")
struct ViewBuilderOptionalExpressionTests {
    @Test("A variable of an optional view")
    func variable() {
        let present: Text? = Text("here")
        let absent: Text? = nil
        let some = built { present }
        let none = built { absent }
        #expect(type(of: some) == Text?.self)
        #expect(drawn(some) == ["here"])
        #expect(drawn(none).isEmpty)
    }

    @Test("An optional chain to a view")
    func optionalChain() {
        let model: Model? = Model()
        let gone: Model? = nil
        let some = built { model?.view }
        #expect(type(of: some) == Text?.self)
        #expect(drawn(some) == ["chained"])
        let none = built { gone?.view }
        #expect(drawn(none).isEmpty)
    }

    @Test("A function that returns an optional view")
    func functionResult() {
        let some = built { maybe(true) }
        #expect(type(of: some) == Text?.self)
        #expect(drawn(some) == ["maybe"])
        let none = built { maybe(false) }
        #expect(drawn(none).isEmpty)
    }

    @Test("An optional value mapped to a view")
    func mapped() {
        let name: String? = "mapped"
        let missing: String? = nil
        let some = built { name.map { Text($0) } }
        #expect(type(of: some) == Text?.self)
        #expect(drawn(some) == ["mapped"])
        let none = built { missing.map { Text($0) } }
        #expect(drawn(none).isEmpty)
    }

    @Test("An optional view chosen by a conditional expression, try? and as?")
    func otherOptionalExpressions() {
        let flag = true
        let ternary = built { flag ? Text("ternary") : nil }
        let erased: Any = Text("cast")
        let cast = built { erased as? Text }
        let explicit = built { Optional.some(Text("explicit")) }
        #expect(type(of: ternary) == Text?.self)
        #expect(type(of: cast) == Text?.self)
        #expect(type(of: explicit) == Text?.self)
        #expect(drawn(ternary) == ["ternary"])
        #expect(drawn(cast) == ["cast"])
        #expect(drawn(explicit) == ["explicit"])
    }

    @Test("if let and an if without an else build the optional through buildOptional")
    func ifStatements() {
        let name: String? = "bound"
        let flag = true
        let bound = built {
            if let name {
                Text(name)
            }
        }
        let conditional = built {
            if flag {
                Text("shown")
            }
        }
        #expect(type(of: bound) == Text?.self)
        #expect(type(of: conditional) == Text?.self)
        #expect(drawn(bound) == ["bound"])
        #expect(drawn(conditional) == ["shown"])
    }

    @Test("An optional opaque view")
    func optionalOpaque() {
        let some = built { opaque() }
        #expect(type(of: some) == type(of: opaque()))
        #expect(drawn(some) == ["opaque"])
    }

    @Test("A doubly optional view, and an optional AnyView")
    func nestedAndErased() {
        let nested: Text?? = .some(Text("inner"))
        let hollow: Text?? = .some(nil)
        let erased: AnyView? = AnyView(Text("erased"))
        let doubled = built { nested }
        let emptied = built { hollow }
        let erasedBuilt = built { erased }
        #expect(type(of: doubled) == Text??.self)
        #expect(type(of: erasedBuilt) == AnyView?.self)
        #expect(drawn(doubled) == ["inner"])
        #expect(drawn(emptied).isEmpty)
        #expect(drawn(erasedBuilt) == ["erased"])
    }

    @Test("An optional view in ForEach, Group and a builder of the app's own")
    func inContainers() {
        let present: Text? = Text("grouped")
        let rows = built {
            ForEach(0..<3, id: \.self) { index in
                maybe(index != 1, "row \(index)")
            }
        }
        let group = built { Group { present } }
        let own = built { passing(present) }
        #expect(type(of: rows) == ForEach<Range<Int>, Int, Text?>.self)
        #expect(type(of: group) == Group<Text?>.self)
        #expect(type(of: own) == Text?.self)
        #expect(drawn(VStack { rows }) == ["row 0", "row 2"])
        #expect(drawn(group) == ["grouped"])
        #expect(drawn(own) == ["grouped"])
    }

    @Test("Optional views among others, of every block arity")
    func blockArities() {
        let present: Text? = Text("b")
        let absent: Text? = nil
        let flag = true
        let two = built {
            present
            Text("c")
        }
        let four = built {
            Text("a")
            present
            absent
            if flag {
                Text("d")
            }
        }
        #expect(type(of: two) == TupleView<Text?, Text>.self)
        #expect(type(of: four) == TupleView<Text, Text?, Text?, Text?>.self)
        #expect(drawn(VStack { two }) == ["b", "c"])
        #expect(drawn(VStack { four }) == ["a", "b", "d"])
    }
}
