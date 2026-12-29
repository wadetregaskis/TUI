//  🖥️ TUI — A Terminal UI framework for Swift
//  Button+PlainActions.swift
//
//  A button's action given as a closure value, and how a @MainActor one is
//  kept.
//
//  Created by Wade Tregaskis
//  License: MIT

extension Button {
    /// `action`, as the plain closure a ``Button`` keeps.
    ///
    /// A cast rather than a conversion only because a nonisolated initialiser may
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
    static func mainActorAction(_ action: @escaping @MainActor () -> Void) -> () -> Void {
        unsafe unsafeBitCast(action, to: (() -> Void).self)
    }
}

// Each `Button` initializer taking a `@MainActor` action has a twin here taking
// an `@isolated(any)` one (`init(action:label:)` shares
// `init(role:action:label:)`'s, see there), for the closure VALUES SwiftUI
// takes without a word and the `@MainActor` one doesn't:
// - A plain `() -> Void`. SwiftUI's module is built in the Swift 5 language
//   mode, where its `@MainActor () -> Void` parameter is not `Sendable`, so a
//   plain value converts to it. TUI is built in the Swift 6 mode, where the
//   same spelling is `Sendable` (SE-0434), so a plain value doesn't: an error
//   in a Swift 6 client, a warning in a Swift 5 one.
// - A `@MainActor` method or closure value, in a module built in the Swift 5
//   mode, where it isn't `Sendable` either: "converting non-Sendable function
//   value to '@MainActor @Sendable () -> Void' may introduce data races", in a
//   `@MainActor` type's `Button("Duplicate", action: duplicate)`.
// `MainActorClosure.plainAction(_:)` keeps either as the plain closure a button holds, run on
// the main actor as the `@MainActor` one is; an action isolated to another
// actor runs there.
//
// How they rank. The compiler costs a closure LITERAL given to a `@MainActor`
// parameter a function conversion (the literal is typed without its global
// actor, then converted), and one given to an `@isolated(any)` parameter the
// same; a `@MainActor` closure converts to `@isolated(any)` but not back, so the
// `@MainActor` initializer is the more specialised and takes every literal,
// which is the main actor's wherever it is written. A value converts to the
// twin. Which of the two a `@MainActor` value takes depends on the language
// mode and on whether it is `Sendable` (measured, not designed): a `@MainActor`
// type's method takes the `@MainActor` initializer in a Swift 6 client and the
// twin in a Swift 5 one, and a non-`Sendable` type's `@MainActor` method the
// twin in both. Either runs it on the main actor, at once.
//
// A twin is disfavoured exactly where its `@MainActor` initializer is: for a
// `String` title, so that a literal title stays a key. A key's, a role's and a
// label's twins are not: disfavoured, they lost a Swift 5 client's `@MainActor`
// value, and its warning, to the `@MainActor` initializer, and a literal title
// with a plain value to the `String` title's twin, which draws it as written.
//
// Why a plain twin can't take the place of these. The `@MainActor` initializer
// for a `String` title is itself disfavoured, and a plain parameter costs a
// literal nothing, so a disfavoured plain twin took every literal, which then
// wasn't the main actor's (`Button(title) { model.add() }` refused), and it took
// `Button("Save", action: value)` from the key's twin, drawing the title as
// written. And the key's plain twins, disfavoured, left a Swift 5 client's
// `@MainActor` value to the `@MainActor` initializer, and to its warning; and
// in a Swift 6 client they lost a non-`Sendable` type's `@MainActor` method
// given with a literal title to the `String` title's twin, which drew the
// title as written.
//
// Shapes tried, in a two-module model of these inits, each in a Swift 5 client,
// a Swift 6 one and a Swift 6 one with main-actor default isolation, in
// statements and in view builders, warnings as errors, on Swift 6.2.4, 6.3.3
// and 6.4.3 (alike unless a line says not):
// - A plain generic twin for a `String` title, disfavoured: a literal title with
//   a value drawn as written, and `Button(title) { model.add() }` not the main
//   actor's.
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
// - `sending` on the `@MainActor` init: no change.
// - `@preconcurrency` on the `@MainActor` inits, as SwiftUI declares them: for
//   a `String` title every check passes on 6.4.3, but 6.2.4 and 6.3.3 still
//   refuse a plain value; and on none of the three does it quiet a Swift 5
//   client's `@MainActor` value, as the parameter TUI's module declares is
//   still `Sendable`. Nor can it stand beside a plain twin: it mangles the
//   parameter without its global actor, so the two are one symbol.
// - An `init!` twin: every such `let button = Button(…)` became optional.
// - An `@isolated(any)` twin beside a plain one of the same shape: a
//   redeclaration, as the attribute is no part of an overload's signature. So
//   the key's, role's and label's plain twins became these.
// - Those twins disfavoured, as the plain ones were: see above.
// - A twin of `init(action:label:)`'s own shape: see
//   `init(role:action:label:)`'s twin.
//
// Hidden from the documentation: a twin adds nothing to read, and its
// `@MainActor` initializer is the one to link to.
//
// The cost, only for the values these take: converting a plain value to
// `@isolated(any)` allocates the context that holds its isolation, once per
// button made, and the action is called through that context. Nothing hashes a
// button's action into a size (`_SizedWithoutItsActions`), so no memo misses.
// TUI's own buttons that hold a plain value hand it to the `storedAction:`
// initializers or through `MainActorClosure.assumedAction(_:)` instead.
extension Button {
    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public init(_ titleKey: LocalizedStringKey, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), titleKey: titleKey, role: nil)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), titleKey: titleKey, role: role)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public init(role: ButtonRole, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), role: role)
    }

    // The twin of `init(action:label:)` as well, through the defaulted `role`.
    // A twin of that init's own shape lost every value given inside a closure,
    // a view builder's included, in a Swift 5 client, plain or `@MainActor`,
    // to the `@MainActor` init, and so drew its warning; with a role in the
    // call, given or defaulted, the value takes the twin (measured on 6.2.4,
    // 6.3.3 and 6.4.3, in statements and in view builders).

    /// As the initialisers taking a `@MainActor` action and a label, with or
    /// without a role, for a closure value that is not one.
    @_documentation(visibility: private)
    public init<Label: View>(
        role: ButtonRole? = nil, action: @escaping @isolated(any) () -> Void, @ViewBuilder label: () -> Label
    ) {
        self.init(storedAction: MainActorClosure.plainAction(action), role: role, label: label)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public init(_ titleKey: LocalizedStringKey, systemImage: String, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), role: nil) {
            Label(titleKey, systemImage: systemImage)
        }
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    public init(
        _ titleKey: LocalizedStringKey, systemImage: String, role: ButtonRole?,
        action: @escaping @isolated(any) () -> Void
    ) {
        self.init(storedAction: MainActorClosure.plainAction(action), role: role) {
            Label(titleKey, systemImage: systemImage)
        }
    }
}

// The twins for a title that is a `String` (any `StringProtocol`), disfavoured
// as their `@MainActor` initializers are.
extension Button {
    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), title: title, role: nil)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping @isolated(any) () -> Void) {
        self.init(storedAction: MainActorClosure.plainAction(action), title: title, role: role)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, action: @escaping @isolated(any) () -> Void
    ) {
        self.init(title, systemImage: systemImage, role: nil, action: action)
    }

    /// As the initialiser of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, systemImage: String, role: ButtonRole?, action: @escaping @isolated(any) () -> Void
    ) {
        self.init(storedAction: MainActorClosure.plainAction(action), role: role) {
            Label(title, systemImage: systemImage)
        }
    }
}
