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
// closure VALUE converts to it. TUI is built in the Swift 6 mode, where the
// same spelling is `Sendable` (SE-0434) and a plain value does not convert.
// So each such API has a hidden, disfavoured twin taking a plain closure,
// which hands it on through one of these. A disfavoured twin never takes a
// closure LITERAL while the main-actor overload can, so a literal is still
// the main actor's wherever it is written.
//
// These are casts, not conversions, because no conversion adds `Sendable` or
// a global actor. Neither is any part of a synchronous closure's
// representation, so the result is the same two words. They are sound for
// the same reason SwiftUI's own parameter is: what keeps the result only ever
// calls it on the main actor. What they don't do is make the value safe to
// call anywhere else, which is why they are not public.

/// `action`, a closure value, as the main-actor closure an API keeps.
///
/// See the note at the top of this file.
package func assumedMainActorAction(_ action: @escaping () -> Void) -> @MainActor () -> Void {
    unsafe unsafeBitCast(action, to: (@MainActor () -> Void).self)
}

/// `handler`, a closure value given one value, as the main-actor closure an
/// API keeps.
///
/// See the note at the top of this file.
package func assumedMainActorHandler<Value>(
    _ handler: @escaping (Value) -> Void
) -> @MainActor (Value) -> Void {
    unsafe unsafeBitCast(handler, to: (@MainActor (Value) -> Void).self)
}
