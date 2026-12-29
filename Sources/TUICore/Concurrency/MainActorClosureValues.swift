//  🖥️ TUI — A Terminal UI framework for Swift
//  MainActorClosureValues.swift
//
//  A closure value given where SwiftUI takes a main-actor closure, kept as
//  the main-actor closure TUI's own API holds.
//
//  Created by Wade Tregaskis
//  License: MIT

// SwiftUI declares its handlers `@MainActor () -> Void` in a module built in
// the Swift 5 language mode, where that type is not `Sendable`, so a plain
// closure VALUE converts to it, and so does a `@MainActor` method or closure
// value from a module built in that mode, which isn't `Sendable` there
// either. TUI is built in the Swift 6 mode, where the same spelling is
// `Sendable` (SE-0434): a plain value does not convert, and a Swift 5 module's
// `@MainActor` one converts with a warning. So each such API has a hidden twin
// taking an `@isolated(any)` closure, which hands it on through
// `MainActorClosure.plainAction(_:)` or `MainActorClosure.plainHandler(_:)` and one of the casts below. A closure
// LITERAL costs the same conversion to either, and the main-actor overload is
// the more specialised, so a literal is still the main actor's wherever it is
// written. `Button+PlainActions.swift` has the record of how they rank.
//
// These are casts, not conversions, because no conversion adds `Sendable` or
// a global actor. Neither is any part of a synchronous closure's
// representation, so the result is the same two words. They are sound for
// the same reason SwiftUI's own parameter is: what keeps the result only ever
// calls it on the main actor. What they don't do is make the value safe to
// call anywhere else, which is why they are not public.

/// Making a closure value the main-actor closure an API keeps, or a plain one.
package enum MainActorClosure {
    /// `action`, a closure value, as the main-actor closure an API keeps.
    ///
    /// See the note at the top of this file.
    package static func assumedAction(_ action: @escaping () -> Void) -> @MainActor () -> Void {
        unsafe unsafeBitCast(action, to: (@MainActor () -> Void).self)
    }

    /// `handler`, a closure value given one value, as the main-actor closure an
    /// API keeps.
    ///
    /// See the note at the top of this file.
    package static func assumedHandler<Value>(
        _ handler: @escaping (Value) -> Void
    ) -> @MainActor (Value) -> Void {
        unsafe unsafeBitCast(handler, to: (@MainActor (Value) -> Void).self)
    }

    /// `action`, given as an `@isolated(any)` closure, as a plain closure to call
    /// on the main actor.
    ///
    /// An `@isolated(any)` closure is an ordinary closure whose context begins with
    /// its isolation, so the cast keeps the same function; called through the plain
    /// type it runs where it is called, without the hop an `await` would make. That
    /// is right for the isolations such an action can have: none, a plain closure
    /// value, which SwiftUI also calls on the main actor; or the main actor. An
    /// action isolated to another actor is run there instead, as soon as it can be,
    /// as an `await` would run it.
    package static func plainAction(_ action: @escaping @isolated(any) () -> Void) -> () -> Void {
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

    /// `handler`, given as an `@isolated(any)` closure taking one value, as a
    /// plain closure to call on the main actor: ``plainAction(_:)`` for a handler.
    package static func plainHandler<Value: Sendable>(
        _ handler: @escaping @isolated(any) (Value) -> Void
    ) -> (Value) -> Void {
        let isolation = handler.isolation
        guard isolation == nil || isolation === MainActor.shared else {
            // As in `plainAction(_:)`.
            let elsewhere = unsafe unsafeBitCast(handler, to: (@isolated(any) @Sendable (Value) -> Void).self)
            return { value in Task { await elsewhere(value) } }
        }
        return unsafe unsafeBitCast(handler, to: ((Value) -> Void).self)
    }
}
