//  🖥️ TUI — A Terminal UI framework for Swift
//  DynamicProperty.swift
//
//  SwiftUI's protocol for a stored property that the framework updates before a
//  view's body runs — what lets an app write its own property wrapper out of
//  `@State`, `@Environment` and friends.
//
//  Created by Wade Tregaskis
//  License: MIT

// SwiftUI behaviours noted below were measured on macOS 15 (enum case
// reset, `@Observable` reads in `update()`, `unowned` vs `weak` references,
// and class-hosted properties).
/// A stored property of a view that the framework brings up to date before
/// the view's `body` runs.
///
/// Conform a property wrapper to `DynamicProperty` so that the `@State`,
/// `@Environment`, and other dynamic properties it holds behave as they would
/// directly on the view: state is kept for the view's position in the tree,
/// and the environment is the one in force there.
///
/// ```swift
/// @propertyWrapper
/// struct Shouting: DynamicProperty {
///     @Environment(\.locale) private var locale
///     let text: String
///
///     var wrappedValue: String { text.uppercased(with: locale) }
/// }
/// ```
///
/// ## Discovery and Storage
///
/// TUI discovers dynamic properties from a view's declared field types once per
/// view type, as SwiftUI does: a custom `Mirror` changes nothing, and fields
/// that cannot hold a dynamic property are never inspected. Each `@State` is
/// keyed by its declaration position and the view's place in the tree; in an
/// `enum`, switching to a different case resets the `@State` values carried by
/// that case to their defaults.
///
/// ## Calling `update()`
///
/// ``update()`` runs before every evaluation of the view's `body`, after nested
/// dynamic properties have been populated, and mutations made to the property's
/// stored fields are visible to `body`. Any `@Observable` properties read
/// inside `update()` are tracked, so subsequent changes trigger a re-render.
///
/// ## Container and Reference-Type Rules
///
/// - **Structs, optionals, and enums**: mutations in `update()` are written
///   back into the view. In an `indirect` enum case — and in all enum payloads
///   on WebAssembly and Windows — `update()` runs on a copy, so only mutations
///   through reference types persist.
/// - **`unowned` and `weak` references**: an `unowned` property is updated in
///   place; a `weak` property is not updated, matching SwiftUI.
/// - **Class properties**: TUI also discovers dynamic properties inside
///   optionals, existentials, stored modifiers, and class properties (where
///   SwiftUI installs none). A class object's `@State` belongs to the object
///   itself, redrawing every view holding it when changed (unless a fresh
///   instance is created on every render, in which case it adopts the view's
///   place). Its `@Environment` reflects each holding view while that view's
///   body runs, and the first holding view's environment inside deferred
///   closures.
public protocol DynamicProperty {
    /// Brings the property's own stored values up to date.
    ///
    /// Called before the view's `body` is evaluated. The default does nothing.
    mutating func update()
}

extension DynamicProperty {
    /// Does nothing: most dynamic properties have nothing to update.
    public mutating func update() {}
}

/// The dynamic properties TUI itself provides, which the property walks
/// handle directly and need not look inside.
package protocol FrameworkDynamicProperty: DynamicProperty {}

/// A dynamic property TUI itself provides that holds properties the walks
/// must reach — `@GestureState` keeps its value in a `@State` — but whose
/// ``DynamicProperty/update()`` does nothing: descended into as an app's
/// property is, but not counted as one, so that `update()` is never run.
package protocol FrameworkPropertyContainer: DynamicProperty {}

extension State: FrameworkDynamicProperty {}
extension Binding: FrameworkDynamicProperty {}
extension Environment: FrameworkDynamicProperty {}
