//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentKey.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation

// MARK: - Environment Key Protocol

/// A key that names a value of your own in the environment, with the value
/// views see when no ancestor has set one.
///
/// Declare a type conforming to this protocol, then give
/// `EnvironmentValues` a property that reads and writes through it.
///
/// # Example
///
/// ```swift
/// struct MyCustomKey: EnvironmentKey {
///     static var defaultValue: String = "default"
/// }
///
/// extension EnvironmentValues {
///     var myCustomValue: String {
///         get { self[MyCustomKey.self] }
///         set { self[MyCustomKey.self] = newValue }
///     }
/// }
/// ```
public protocol EnvironmentKey {
    /// The type of the value this key names.
    associatedtype Value

    /// The value a view reads when no ancestor has set one.
    static var defaultValue: Value { get }
}

// MARK: - Render comparison markers

/// An environment key whose value a render below it cannot draw differently
/// for: a per-walk channel (the dispatchers, the focus manager), a mailbox a
/// view posts into and never draws from (the volatile-read tracker), a
/// service mirrored onto the render context (the render cache). An
/// `EnvironmentStamp` skips it, so two environments that differ only in such
/// keys compare equal. Declared at the key, so nobody building a cache can
/// leave one out; `EnvironmentStampTests` lists every conformer with why.
package protocol _RenderNeutralEnvironmentKey {}

/// An environment key that holds only ink: a value a render below it draws
/// in a different colour, and never in a different cell — the paint slots
/// and the tint. A change to one keeps the memoized sizes below it (each
/// slot's own clear says `keepingSizes: true`), and so does a re-check of a
/// kept size (`EnvironmentStamps.isEquivalentApartFromInk(_:toKept:)`): a
/// row whose ramp rotated every frame was measured again on every frame for
/// a change no size can see. A kept buffer is still compared with them.
/// Declared at the key; `EnvironmentStampTests` lists every conformer.
package protocol _InkEnvironmentKey {}

/// An environment key whose values a render below it depends on only through
/// a projection, declared at the key because its values can be of any type —
/// an app's own palette, say — that the framework cannot make conform to
/// anything. `EnvironmentStamp` compares the projection, and an environment
/// with a `nil` one is uncomparable.
package protocol _RenderProjectingEnvironmentKey {
    /// What a render below depends on in `value`, or `nil` when that cannot be
    /// compared.
    static func renderProjection(of value: Any) -> (any Equatable)?
}

// Option C, C2b.
/// A framework environment value whose `==` is not what a render below it
/// depends on — partial on purpose, or a class whose drawn state changes in
/// place — and so says what a stamp compares instead: its projection, or
/// `nil` when nothing about it can be compared.
package protocol _EnvironmentRenderComparing {
    /// What a render below depends on, or `nil` when that cannot be compared.
    var renderProjection: (any Equatable)? { get }
}

/// An environment value that is a handler the app gives, made anew by each body
/// and called only from events. Compared, one closure is never another, and every
/// memo below was off for good; so the modifier that writes one hands its subtree
/// a copy that calls through a box of the modifier's own, the same one each frame,
/// refreshed with the latest handler. What a memo kept calls that one too.
package protocol _LatestHandlerEnvironmentValue: _EnvironmentRenderComparing {
    /// A copy of this value that calls through `box`, once it is given this
    /// value's handler: the box of the copy made here last, or `nil` for a new one.
    ///
    /// Its ``renderProjection`` is the box, compared by identity.
    func calling(through box: AnyObject?) -> (value: Self, box: AnyObject)
}

// MARK: - Environment Values

/// A collection of environment values propagated through the view hierarchy.
///
/// Environment values flow down from parent views to child views.
/// Each view can read environment values and optionally override them
/// for its children.
///
/// Explicitly not `Sendable`, as SwiftUI's is explicitly not: a key's value is
/// the app's, of any type. So the compiler keeps an environment, and whatever is
/// read out of one, on the isolation it was made in.
public struct EnvironmentValues {
    /// Storage for environment values.
    ///
    /// `@usableFromInline` for the key subscript's getter, which is inlined
    /// into every accessor — see the note there.
    @usableFromInline var storage: [ObjectIdentifier: Any] = [:]

    /// Creates an empty environment values container.
    public init() {}

    /// Accesses the environment value for the given key.
    ///
    /// - Parameter key: The type of the environment key.
    /// - Returns: The value for the key, or its default value if not set.
    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value {
        // Inlinable, so each accessor — `EnvironmentValues.lineLimit` and the
        // rest, all in other modules — gets a copy specialised to its key.
        // Unspecialised, the `as?` below makes a `K.Value?` whose metadata
        // the runtime looked up on EVERY read, hit or miss, at the getter's
        // entry: 16.6% of a frame of the `scrolleager` scenario, 9% of
        // `controls`/`tap`. A pattern cast instead still looked it up.
        @inlinable get {
            // Unwrap the STORAGE lookup before the cast. Doing it in one step
            // — `storage[…] as? K.Value` — reads correctly and is wrong for
            // every Optional-valued key: a miss gives `Optional<Any>.none`,
            // which casts *successfully* to `Optional<Wrapped>.none`, so the
            // `if let` binds a nil value and `defaultValue` is never reached.
            // Silently, because the only observable difference is a default
            // nobody could see was being ignored. Every Optional key in the
            // tree happens to default to nil, so nothing was wrong today —
            // but the next one to want a real default would have got nil and
            // no diagnostic.
            guard let boxed = storage[ObjectIdentifier(key)] else {
                return K.defaultValue
            }
            // A value that WAS stored, including one deliberately set to nil,
            // is what the caller asked for.
            if let value = boxed as? K.Value {
                return value
            }
            return K.defaultValue
        }
        set {
            storage[ObjectIdentifier(key)] = newValue
        }
    }

    /// Accesses an observable object stored by its type.
    ///
    /// Objects stored via `.environment(model)` are keyed by
    /// `ObjectIdentifier(type(of: object))`, enabling type-based lookup
    /// via `@Environment(MyModel.self)`.
    ///
    /// - Parameter type: The observable object's type.
    /// - Returns: The stored object, or `nil` if not set.
    public subscript<T: Observable>(observable type: T.Type) -> T? {
        get { storage[ObjectIdentifier(type)] as? T }
        set { storage[ObjectIdentifier(type)] = newValue }
    }

    /// The object stored under `type`, looked up without knowing the type
    /// statically — the untyped twin of ``subscript(observable:)``.
    ///
    /// It exists so `@Environment(SomeModel.self)` can hold a **metatype** for
    /// its lookup instead of a closure that captures one. That is not a style
    /// preference: a closure is two words, which pushed the property wrapper to
    /// 32 bytes, past the three-word inline buffer of an existential — and the
    /// renderer projects every `@Environment` property through `Any` to resolve
    /// it, so every such property of every view was paying a heap box on every
    /// body. With a metatype the wrapper is 16 bytes and the box is inline.
    ///
    /// - Parameter type: The observable type to look up.
    /// - Returns: The stored object, or `nil` if none was injected.
    public func storedObject(ofType type: Any.Type) -> Any? {
        storage[ObjectIdentifier(type)]
    }

    /// Every value set in this environment, by its key's identity: what an
    /// `EnvironmentStamp` is built from. A copy of the storage, which is
    /// copy-on-write, so it costs a retain.
    package var storedValues: [ObjectIdentifier: Any] { storage }

    /// The storage's own word — a native `Dictionary` is one pointer to its
    /// buffer — which names this environment's storage for as long as some
    /// copy of it is alive. Two environments that share it are the same
    /// values; the converse does not hold. A per-pass memo keyed by it must
    /// keep the environment alive for the pass, or a freed buffer's address
    /// can come back for another. `EnvironmentStampTests` pins the size.
    /// A data buffer's address, never a function's, so deduplication cannot
    /// make two share it.
    package var storageWord: UInt { unsafe unsafeBitCast(storage, to: UInt.self) }  // swiftlint:disable:this function_address_identity

    /// Creates a copy of this environment with a modified value.
    ///
    /// - Parameters:
    ///   - keyPath: The key path to the value to modify.
    ///   - value: The new value.
    /// - Returns: A new EnvironmentValues with the modified value.
    public func setting<V>(_ keyPath: WritableKeyPath<Self, V>, to value: V) -> Self {
        var copy = self
        copy[keyPath: keyPath] = value
        return copy
    }
}

@available(*, unavailable)
extension EnvironmentValues: Sendable {}

extension EnvironmentValues: CustomStringConvertible {
    /// The values set in this environment, each described by itself.
    ///
    /// SwiftUI's lists every key by name. Here a key is stored by its type's
    /// identity alone, which has no printable name, so the values are listed,
    /// sorted so that two equal environments describe alike. A key at its
    /// default value is not listed: it was never set.
    public var description: String {
        "[" + storage.values.map { String(describing: $0) }.sorted().joined(separator: ", ") + "]"
    }
}
