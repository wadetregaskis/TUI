//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEligibilityTests.swift
//
//  Which memoized rows can be re-checked by their value when a parent writes
//  (Option C, C4p3): an `Equatable` view the type walk accepts.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUICore
@testable import TUIView

@Observable
private final class RowModel {
    var title = ""
}

/// Row values of the shapes Option C's reviews named. Not views: eligibility is
/// a question about a type, and these keep the fixtures free of rendering.
private struct PlainRow: Equatable {
    let title: String
    let count: Int
}

private struct NotEquatableRow {
    let title: String
}

private struct BindingRow: Equatable {
    @Binding var done: Bool
    let title: String
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.title == rhs.title }
}

private struct NestedBindingRow: Equatable {
    struct Inner { var flag: Binding<Bool>? }
    let inner: Inner
    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

private struct ExistentialRow: Equatable {
    let payload: any Sendable
    let title: String
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.title == rhs.title }
}

private struct ModelRow: Equatable {
    let model: RowModel
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }
}

private struct BindableRow: Equatable {
    @Bindable var model: RowModel
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }
}

private struct ActionRow: Equatable {
    let title: String
    let action: () -> Void
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.title == rhs.title }
}

@MainActor
@Suite("Which rows can be re-checked by their value")
struct RowEligibilityTests {

    @Test(
        "Equatable rows of plain values, reference models, Bindable, or closures are eligible",
        arguments: [
            ("PlainRow", PlainRow.self as Any.Type),
            ("ModelRow", ModelRow.self),
            ("BindableRow", BindableRow.self),
            ("ActionRow", ActionRow.self),
        ]
    )
    func eligibleRowShapes(label: String, type: Any.Type) {
        #expect(RevalidationState().eligibility(ofRowsOf: type) == .eligible, "\(label)")
    }

    @Test("A row that is not Equatable cannot: there is no == to re-check it by")
    func notEquatable() {
        #expect(RevalidationState().eligibility(ofRowsOf: NotEquatableRow.self) == .notEquatable)
    }

    @Test(
        "A Binding is refused, held directly or inside a field",
        arguments: [
            ("BindingRow", BindingRow.self as Any.Type),
            ("NestedBindingRow", NestedBindingRow.self),
        ]
    )
    func bindings(label: String, type: Any.Type) {
        let eligibility = RevalidationState().eligibility(ofRowsOf: type)
        guard case .refused(.readsItsSource) = eligibility else {
            Issue.record("\(label) was accepted: \(eligibility)")
            return
        }
    }

    @Test("An existential is refused: a hand-written == over it cannot see all of it")
    func existential() {
        let eligibility = RevalidationState().eligibility(ofRowsOf: ExistentialRow.self)
        guard case .refused(.existential) = eligibility else {
            Issue.record("a row holding an existential was accepted: \(eligibility)")
            return
        }
    }

    @Test("Each type is decided once")
    func decidedOnce() {
        let state = RevalidationState()
        _ = state.eligibility(ofRowsOf: PlainRow.self)
        let walks = state.typeWalk.walks
        _ = state.eligibility(ofRowsOf: PlainRow.self)
        #expect(state.typeWalk.walks == walks)
    }
}
