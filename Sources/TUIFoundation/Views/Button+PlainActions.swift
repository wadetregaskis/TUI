//  🖥️ TUI — A Terminal UI framework for Swift
//  Button+PlainActions.swift
//
//  A button's action given as a plain closure value, and how a @MainActor one
//  is kept.
//
//  Created by Wade Tregaskis
//  License: MIT

/// `action`, as the plain closure a ``Button`` keeps.
///
/// A cast rather than a conversion only because a nonisolated initializer may
/// not write the conversion. `@MainActor` is no part of a synchronous closure's
/// representation: in a `@MainActor` context the compiler converts one with
/// `convert_function`, no thunk and no allocation (read in the SIL of Swift
/// 6.2.4, 6.3.3 and 6.4.0), and this is the same two words.
///
/// It is sound because the result is only ever called on the main actor:
/// ``Button``'s field is private, and ``Button/action`` is `@MainActor`.
///
/// It is not a wrapping closure, which would allocate per button per body and
/// give the memos, which hash a button's bytes, a new address each time. It is
/// not a second field, which would cost every button 16 bytes
/// (`ControlLayoutPaddingTests` pins 121).
func mainActorAction(_ action: @escaping @MainActor () -> Void) -> () -> Void {
    unsafe unsafeBitCast(action, to: (() -> Void).self)
}

/// `action`, given to one of the `String`-title twins below, as the plain
/// closure a ``Button`` keeps.
///
/// An `@isolated(any)` closure is an ordinary closure whose context begins with
/// its isolation, so the cast keeps the same function; called through the plain
/// type it runs where it is called, without the hop an `await` would make. That
/// is right for the isolations a button's action can have: none, a plain closure
/// value, which SwiftUI also calls on the main actor; or the main actor. An
/// action isolated to another actor is run there instead, as soon as it can be,
/// as an `await` would run it.
func plainAction(_ action: @escaping @isolated(any) () -> Void) -> () -> Void {
    let isolation = action.isolation
    guard isolation == nil || isolation === MainActor.shared else {
        // A function with an isolation only runs isolated to it, so a task may
        // hold it as safely as its maker did: the cast says only that, as no
        // conversion adds `Sendable`.
        let elsewhere = unsafe unsafeBitCast(action, to: (@isolated(any) @Sendable () -> Void).self)
        return { Task { await elsewhere() } }
    }
    return unsafe unsafeBitCast(action, to: (() -> Void).self)
}

// Each `Button` initializer taking a `@MainActor` action has one here taking a
// plain closure, so that `let action: () -> Void; Button("x", action: action)`
// compiles. SwiftUI's single overload takes both through `@preconcurrency`,
// which also turns real races into warnings; here region isolation refuses them.
// Disfavored, so that a closure literal is `@MainActor` wherever it is written.
// Hidden from the documentation: it adds nothing to read, and its twin is the
// one to link to.
//
// A title that is a `String` has its own twins, at the end: see there.
extension Button {
    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) {
        self.init(storedAction: action, titleKey: titleKey, role: nil)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(storedAction: action, titleKey: titleKey, role: role)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init(role: ButtonRole, action: @escaping () -> Void) {
        self.init(storedAction: action, role: role)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.init(storedAction: action, role: nil, label: label)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<Label: View>(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.init(storedAction: action, role: role, label: label)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init(_ titleKey: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.init(titleKey, systemImage: systemImage, role: nil, action: action)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init(_ titleKey: LocalizedStringKey, systemImage: String, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(storedAction: action, role: role) {
            Label(titleKey, systemImage: systemImage)
        }
    }
}

// The twins for a title that is a `String` (any `StringProtocol`) take an
// `@isolated(any)` action, not a plain one.
//
// A plain twin can't be ranked. The `@MainActor` init for a `String` title is
// itself disfavoured, so that a literal title is a key; and the compiler costs a
// closure LITERAL given to a `@MainActor` parameter a function conversion (the
// literal is typed without its global actor, then converted), where a plain
// parameter costs nothing. So a disfavoured plain twin took every literal,
// which then wasn't the main actor's (`Button(title) { model.add() }` refused),
// and it took `Button("Save", action: value)` from the key's plain twin, a
// literal preferring `String`, drawing the title as written.
//
// A literal given to an `@isolated(any)` parameter costs the same conversion,
// and a `@MainActor` closure converts to `@isolated(any)` but not back, so the
// `@MainActor` init is the more specialised and still takes every literal; and
// that conversion outranks a literal title's cost of being a key, so
// `Button("Save", action: value)` stays the key's. A plain value converts.
//
// Shapes tried, in a two-module model of these inits, each in a Swift 5 client,
// a Swift 6 one and a Swift 6 one with main-actor default isolation, warnings
// as errors, on Swift 6.2.4, 6.3.3 and 6.4.3 (alike unless a line says not):
// - A plain generic twin, disfavoured: a literal title with a value drawn as
//   written, and `Button(title) { model.add() }` not the main actor's.
// - The same with the key's plain twin favoured: every literal given with a
//   literal title took the key's plain twin too.
// - A plain `String` twin, disfavoured or not: as the generic one (on 6.3.3
//   and 6.4.3 it took a literal with a literal title too), and a `Substring`
//   title still refused.
// - A plain twin taking `(() -> Void)?`, an `@autoclosure`, a throwing closure,
//   an extra `isolation: isolated (any Actor)? = #isolation`, or a defaulted
//   closure after the action: the same. Each costs a literal less than the
//   `@MainActor` init's conversion, or nothing.
// - The `@MainActor` init for a `String` title not disfavoured: it took
//   literal titles from the key's.
// - `sending` on the `@MainActor` init: no change. `@preconcurrency` on it:
//   every check passes on 6.4.3, but 6.2.4 and 6.3.3 still refuse a value.
// - An `init!` twin: every such `let button = Button(…)` became optional.
// - An `@isolated(any)` twin for a key beside its plain one: a redeclaration,
//   as the attribute is no part of an overload's signature. A key keeps its
//   plain twins, so a `@MainActor` value in a Swift 5 client may still draw a
//   warning with a literal title, as before.
//
// The cost, only for the forms these take: converting a plain value to
// `@isolated(any)` allocates the context that holds its isolation, once per
// button made, and the action is called through that context. Nothing hashes a
// button's action into a size (`_SizedWithoutItsActions`), so no memo misses.
extension Button {
    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: plainAction(action), title: title, role: nil)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: plainAction(action), title: title, role: role)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, action: @escaping @isolated(any) () -> Void
    ) {
        self.init(title, systemImage: systemImage, role: nil, action: action)
    }

    /// As the initializer of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, role: ButtonRole?, action: @escaping @isolated(any) () -> Void
    ) {
        self.init(storedAction: plainAction(action), role: role) {
            Label(title, systemImage: systemImage)
        }
    }
}
