//  🖥️ TUI — A Terminal UI framework for Swift
//  AppStorage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIView

// MARK: - AppStorage Property Wrapper

/// A property wrapper that reads and writes to persistent storage.
///
/// Use `@AppStorage` to persist app-wide preferences across launches.
/// For per-window or per-session restoration state (such as a selected tab or
/// scroll position), use ``SceneStorage`` instead; for ephemeral view state,
/// use `@State`.
/// Values are `Codable`, or `RawRepresentable` with a `Codable` raw value,
/// which is what is stored.
///
/// # Example
///
/// ```swift
/// struct SettingsView: View {
///     @AppStorage("username") var username = "Guest"
///     @AppStorage("darkMode") var darkMode = false
///     @AppStorage("itemsPerPage") var itemsPerPage = 25
///
///     var body: some View {
///         VStack {
///             Text("User: \(username)")
///             Text("Dark Mode: \(darkMode ? "On" : "Off")")
///         }
///     }
/// }
/// ```
///
/// # Supported Types
///
/// Any type that conforms to `Codable`:
/// - String, Int, Double, Bool
/// - Date, Data, URL
/// - Arrays and Dictionaries of Codable types
/// - Custom Codable structs and enums
///
/// And any `RawRepresentable` type whose raw value is `Codable` — an
/// `enum Mode: String { … }`, SwiftUI's commonest `@AppStorage` after a
/// `Bool` — stored as its raw value; a stored raw value that is no case reads
/// as nothing stored. SwiftUI takes `String` and `Int` raw values; any
/// `Codable` one is taken here. A type that is both, an `enum Mode: String,
/// Codable`, is stored by its `Codable` form, which for such an enum is its raw
/// value too.
///
/// # Where it is stored
///
/// A property that names a store (`store:`) uses it. One that names none uses
/// the store `defaultAppStorage(_:)` set nearest above its view — found where the view is drawn, before its `body` runs, as an
/// `@Environment` is — and ``StorageDefaults/backend`` where none is set. A
/// closure the body made, a button's action say, writes to the store found
/// for the body that made it.
@propertyWrapper
public struct AppStorage<Value> {
    /// The key used for storage.
    private let key: String

    /// The default value if no stored value exists.
    private let defaultValue: Value

    /// How the value is read from and written to a store: as itself, or as its
    /// raw value.
    private let codec: any StorageCodec<Value>

    /// The store the property named, or `nil` for the one its view's
    /// environment names.
    private let namedStore: (any StorageBackend)?

    /// For a property that names no store: the store `defaultAppStorage(_:)`
    /// set where its view was last drawn, or `nil` where none was set.
    ///
    /// A box, so that the copies of the property a body's closures captured
    /// see what is found for the view they came from; behind a lock, because
    /// the property is `Sendable` (where its value is) and may be read off the
    /// main actor while a walk sets this on it. `nil` for a property that
    /// names a store, which never reads it.
    private var environmentStore: Lock<ResolvedAppStore>?

    /// The property for `key`, falling back to `defaultValue`, in `store`, or
    /// in its view's default store when that is `nil`, kept as `codec` says.
    private init(key: String, defaultValue: Value, store: (any StorageBackend)?, codec: any StorageCodec<Value>) {
        self.key = key
        self.defaultValue = defaultValue
        self.codec = codec
        self.namedStore = store
        self.environmentStore = store == nil ? Lock(initialState: ResolvedAppStore()) : nil
    }

    /// The store read and written: the one named, else the one found for the
    /// view, else the process's default.
    private var storage: any StorageBackend {
        if let namedStore { return namedStore }
        return environmentStore?.withLock { $0.store } ?? StorageDefaults.backend
    }

    /// The current value.
    public var wrappedValue: Value {
        get {
            codec.read(storage, key) ?? defaultValue
        }
        nonmutating set {
            // Observed per key, as an `@Observable` property is: the store's
            // `setValue` announces the change through the key's `StoredKey`,
            // which invalidates every view that read the key — in its body, or
            // through a control's `Binding` under a kept result — and nothing
            // else, and asks for a frame. See `StoredKey` for why this used to
            // clear the whole render cache on every write.
            codec.write(storage, key, newValue)
        }
    }

    /// A binding to the stored value.
    public var projectedValue: Binding<Value> {
        Binding(
            get: { self.wrappedValue },
            set: { self.wrappedValue = $0 }
        )
    }
}

// MARK: - Codable Values

extension AppStorage where Value: Codable {
    /// Creates an AppStorage with the default storage backend.
    ///
    /// - Parameters:
    ///   - wrappedValue: The default value.
    ///   - key: The key to use for storage.
    public init(wrappedValue: Value, _ key: String) {
        self.init(key: key, defaultValue: wrappedValue, store: nil)
    }

    /// Creates an AppStorage with a custom storage backend.
    ///
    /// - Parameters:
    ///   - wrappedValue: The default value.
    ///   - key: The key to use for storage.
    ///   - storage: The storage backend to use.
    public init(wrappedValue: Value, _ key: String, store storage: any StorageBackend) {
        self.init(key: key, defaultValue: wrappedValue, store: storage)
    }

    /// Creates an AppStorage for an optional value, `nil` until something is
    /// stored — mirrors SwiftUI's `init(_:store:)`.
    ///
    /// Disfavoured, so that where SwiftUI's `UserDefaults` form exists
    /// alongside it, `@AppStorage("key") var value: Int?` means that one, as
    /// it does in SwiftUI. Both use the environment's store when given none.
    ///
    /// - Parameters:
    ///   - key: The key to use for storage.
    ///   - storage: The storage backend to use, or `nil` for the default.
    @_disfavoredOverload
    public init<Wrapped>(_ key: String, store storage: (any StorageBackend)? = nil) where Value == Wrapped? {
        self.init(key: key, defaultValue: nil, store: storage)
    }

    /// The property for `key`, falling back to `defaultValue`, in `store`, or
    /// in its view's default store when that is `nil`.
    ///
    /// Spelled with labels no public form shares, so the forms TUI's other
    /// modules add (a tab view's customisation, a table's columns) can reach
    /// it without resolving back to themselves.
    package init(key: String, defaultValue: Value, store: (any StorageBackend)?) {
        self.init(key: key, defaultValue: defaultValue, store: store, codec: CodableStorageCodec<Value>())
    }
}

// MARK: - Raw-Representable Values

extension AppStorage where Value: RawRepresentable, Value.RawValue: Codable {
    /// Creates an AppStorage for a raw-representable value, stored as its raw
    /// value — mirrors SwiftUI's `init(wrappedValue:_:store:)` for a `String`
    /// or `Int` raw value, and takes any `Codable` one.
    ///
    /// Disfavoured, so a type that is `Codable` too is stored in its
    /// `Codable` form.
    ///
    /// - Parameters:
    ///   - wrappedValue: The default value.
    ///   - key: The key to use for storage.
    @_disfavoredOverload
    public init(wrappedValue: Value, _ key: String) {
        self.init(key: key, defaultValue: wrappedValue, store: nil, codec: RawValueStorageCodec<Value>())
    }

    /// Creates an AppStorage for a raw-representable value in a custom storage
    /// backend, stored as its raw value.
    ///
    /// - Parameters:
    ///   - wrappedValue: The default value.
    ///   - key: The key to use for storage.
    ///   - storage: The storage backend to use.
    @_disfavoredOverload
    public init(wrappedValue: Value, _ key: String, store storage: any StorageBackend) {
        self.init(key: key, defaultValue: wrappedValue, store: storage, codec: RawValueStorageCodec<Value>())
    }
}

extension AppStorage {
    /// Creates an AppStorage for an optional raw-representable value, `nil`
    /// until something is stored, stored as its raw value — mirrors SwiftUI's
    /// `init(_:store:)` for a raw-representable.
    ///
    /// - Parameters:
    ///   - key: The key to use for storage.
    ///   - storage: The storage backend to use, or `nil` for the default.
    @_disfavoredOverload
    public init<R>(_ key: String, store storage: (any StorageBackend)? = nil)
    where Value == R?, R: RawRepresentable, R.RawValue: Codable {
        self.init(key: key, defaultValue: nil, store: storage, codec: OptionalRawValueStorageCodec<R>())
    }
}

// MARK: - Codecs

/// How an ``AppStorage`` or a ``SceneStorage`` keeps its value in a store: as
/// itself, for a `Codable` value, or as its raw value, for a raw-representable
/// one — one conformer each.
///
/// Empty structs behind a protocol, rather than a pair of `Sendable` closures,
/// which captured the value type's metatype (Swift 6.2 warns of it,
/// SendableMetatypes), or a class: an empty struct fits an existential's
/// inline buffer, so making a property allocates nothing and copying one
/// counts no references — and a property is made each time its view is.
protocol StorageCodec<Value>: Sendable {
    associatedtype Value

    /// The value stored for `key`, or `nil` where there is none to read.
    func read(_ store: any StorageBackend, _ key: String) -> Value?

    /// Stores `value` for `key`.
    func write(_ store: any StorageBackend, _ key: String, _ value: Value)
}

/// The value itself.
struct CodableStorageCodec<Value: Codable>: StorageCodec {
    func read(_ store: any StorageBackend, _ key: String) -> Value? { store.value(forKey: key) }
    func write(_ store: any StorageBackend, _ key: String, _ value: Value) { store.setValue(value, forKey: key) }
}

/// The raw value; one that is no case reads as nothing stored.
struct RawValueStorageCodec<Value: RawRepresentable>: StorageCodec where Value.RawValue: Codable {
    func read(_ store: any StorageBackend, _ key: String) -> Value? {
        (store.value(forKey: key) as Value.RawValue?).flatMap(Value.init(rawValue:))
    }

    func write(_ store: any StorageBackend, _ key: String, _ value: Value) {
        store.setValue(value.rawValue, forKey: key)
    }
}

/// An optional raw-representable's raw value; its `nil` as an optional raw
/// value's `nil`.
struct OptionalRawValueStorageCodec<Wrapped: RawRepresentable>: StorageCodec where Wrapped.RawValue: Codable {
    // Bug hunt FENV-6.
    /// A kept `nil` — JSON's `null` — is a value, as `.some(nil)`, not
    /// nothing stored: read as nothing, a scene session's `nil` fell through
    /// to the last saved from another session. Where a
    /// store removes the key for a `nil`, as `UserDefaults` does, there is
    /// nothing stored, as before.
    func read(_ store: any StorageBackend, _ key: String) -> Wrapped?? {
        guard let stored: Wrapped.RawValue? = store.value(forKey: key) else { return nil }
        guard let raw = stored else { return .some(nil) }
        guard let value = Wrapped(rawValue: raw) else { return nil }
        return .some(value)
    }

    func write(_ store: any StorageBackend, _ key: String, _ value: Wrapped?) {
        store.setValue(value.map(\.rawValue), forKey: key)
    }
}

// MARK: - SwiftUI's UserDefaults Forms

#if canImport(Darwin)
    extension AppStorage where Value: Codable {
        /// Creates a property that reads and writes `key` in `store` —
        /// mirrors SwiftUI's `init(wrappedValue:_:store:)`.
        ///
        /// Takes any `Codable` value, where SwiftUI's takes the property-list
        /// types and raw-representable ones. A property-list value is stored
        /// as itself, as SwiftUI stores it, and any other as its JSON encoding
        /// (``UserDefaultsStorage``).
        ///
        /// - Parameters:
        ///   - wrappedValue: The default value if a value is not specified
        ///     for the given key.
        ///   - key: The key to read and write the value to in the user
        ///     defaults store.
        ///   - store: The user defaults store to read and write to, or `nil`
        ///     for the store the view's environment names
        ///     (`defaultAppStorage(_:)`).
        public init(wrappedValue: Value, _ key: String, store: UserDefaults?) {
            self.init(key: key, defaultValue: wrappedValue, store: store.map { UserDefaultsStorage($0) })
        }

        /// Creates a property for an optional value, `nil` until something
        /// is stored, in `store` — mirrors SwiftUI's `init(_:store:)`.
        ///
        /// - Parameters:
        ///   - key: The key to read and write the value to in the user
        ///     defaults store.
        ///   - store: The user defaults store to read and write to, or `nil`
        ///     for the store the view's environment names.
        public init<Wrapped>(_ key: String, store: UserDefaults? = nil) where Value == Wrapped? {
            self.init(key: key, defaultValue: nil, store: store.map { UserDefaultsStorage($0) })
        }
    }

    extension AppStorage where Value: RawRepresentable, Value.RawValue: Codable {
        /// Creates a property for a raw-representable value that reads and
        /// writes `key` in `store`, stored as its raw value — mirrors SwiftUI's
        /// `init(wrappedValue:_:store:)` for a `String` or `Int` raw value.
        ///
        /// - Parameters:
        ///   - wrappedValue: The default value if a value is not specified
        ///     for the given key.
        ///   - key: The key to read and write the value to in the user
        ///     defaults store.
        ///   - store: The user defaults store to read and write to, or `nil`
        ///     for the store the view's environment names.
        @_disfavoredOverload
        public init(wrappedValue: Value, _ key: String, store: UserDefaults?) {
            self.init(
                key: key, defaultValue: wrappedValue, store: store.map { UserDefaultsStorage($0) }, codec: RawValueStorageCodec<Value>())
        }
    }

    extension AppStorage {
        /// Creates a property for an optional raw-representable value, `nil`
        /// until something is stored, in `store`, stored as its raw value —
        /// mirrors SwiftUI's `init(_:store:)` for a raw-representable.
        ///
        /// The store is not defaulted, as SwiftUI's is: written without one,
        /// `@AppStorage("key") var mode: Mode?` takes the form whose store is
        /// a `StorageBackend`, which reads the same store, rather than finding
        /// two forms that fit equally.
        ///
        /// - Parameters:
        ///   - key: The key to read and write the value to in the user
        ///     defaults store.
        ///   - store: The user defaults store to read and write to, or `nil`
        ///     for the store the view's environment names.
        @_disfavoredOverload
        public init<R>(_ key: String, store: UserDefaults?) where Value == R?, R: RawRepresentable, R.RawValue: Codable {
            self.init(key: key, defaultValue: nil, store: store.map { UserDefaultsStorage($0) }, codec: OptionalRawValueStorageCodec<R>())
        }
    }
#endif

// MARK: - Finding the Store

/// What an environment-backed ``AppStorage`` keeps behind its lock: the store
/// resolved for its place, and where it was last resolved (``PlaceResolvedReader``).
private struct ResolvedAppStore: Sendable {
    var store: (any StorageBackend)?
    var stamp = PlaceStamp<ViewIdentity>()
}

extension AppStorage: EnvironmentResolvable {
    /// Hands a property that names no store the one `defaultAppStorage(_:)`
    /// set where its view is, before the view's body runs.
    package func resolveEnvironment(_ environment: EnvironmentValues) {
        guard let environmentStore else { return }
        let store = environment.defaultAppStorage?.store
        environmentStore.withLock { $0.store = store }
    }
}

/// Resolved for each place a view value is drawn at, as `@Environment` and
/// `@FocusedValue` are: drawing one view value under two `defaultAppStorage`
/// stores in one pass gives the second place its own lock box.
extension AppStorage: PlaceResolvedReader {
    package static func resolveEnvironment(
        at address: UnsafeMutableRawPointer, _ environment: EnvironmentValues, place: ViewIdentity, pass: UInt32
    ) -> Bool {
        let value = unsafe address.assumingMemoryBound(to: Self.self)
        guard let box = unsafe value.pointee.environmentStore else { return false }
        let store = environment.defaultAppStorage?.store
        let needsOwnBox = box.withLock { state -> Bool in
            if state.stamp.isSecondPlace(place, in: pass) { return true }
            state.stamp.stamp(place, in: pass)
            state.store = store
            return false
        }
        guard needsOwnBox else { return false }
        var fresh = ResolvedAppStore(store: store)
        fresh.stamp.stamp(place, in: pass)
        unsafe value.pointee.environmentStore = Lock(initialState: fresh)
        return true
    }
}

// MARK: - Sendability

/// Sendable exactly when the value it stores is — and checked, not asserted.
///
/// Conditional for the reason SwiftUI's own conformance is conditional
/// (`extension AppStorage: Sendable where Value: Sendable`): the wrapper is a
/// box, so it is only as safe to send as what is in the box. Every other stored
/// property already qualifies — `key` is a `String`, ``StorageBackend``
/// refines `Sendable` and the box the environment's store is kept in is a
/// lock — so `defaultValue` is the only way anything can cross an
/// isolation boundary inside this struct, and `Value: Codable` does not stop
/// that being a mutable class.
///
/// It used to be spelled `@unchecked Sendable` on the struct itself, with no
/// constraint. That is not SwiftUI parity and it is not sound: it laundered a
/// non-`Sendable` `Value` through the wrapper, so `@AppStorage` was a hole in
/// exactly the checking the rest of the package relies on. Nothing here needs
/// `@unchecked` once the constraint is stated, which is the tell that the
/// annotation was standing in for the constraint.
extension AppStorage: Sendable where Value: Sendable {}

extension AppStorage: FrameworkDynamicProperty {}

extension AppStorage: _ValueHashing, _ValueComparing, _ElementTypesProviding {
    package static var comparedPayloads: [Any.Type] { [Value.self] }
    package static var elementTypes: [Any.Type] { [Value.self] }

    private var keySpec: StorageKeySpec<Value> {
        StorageKeySpec(key: key, namedStore: namedStore, codec: codec, defaultValue: defaultValue)
    }

    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        let storage = unsafe pointer.assumingMemoryBound(to: Self.self).pointee
        return storage.keySpec.mixHash(into: &hash, plans: plans)
    }

    package static func valuesEqual(
        _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, strict: Bool, plans: ValueHashPlans
    ) -> Bool {
        let left = unsafe lhs.assumingMemoryBound(to: Self.self).pointee
        let right = unsafe rhs.assumingMemoryBound(to: Self.self).pointee
        return StorageKeySpec.valuesEqual(left.keySpec, right.keySpec, strict: strict, plans: plans)
    }
}

struct StorageKeySpec<Value> {
    let key: String
    let namedStore: (any StorageBackend)?
    let codec: any StorageCodec<Value>
    let defaultValue: Value
}

extension StorageKeySpec {
    func mixHash(into hash: inout UInt64, plans: ValueHashPlans) -> Bool {
        guard plans.mixValue(key, into: &hash) else { return false }
        if let namedStore = self.namedStore {
            guard let storeID = Self.storageIdentity(of: namedStore) else { return false }
            let word = UInt64(UInt(bitPattern: storeID))
            guard plans.mixValue(true, into: &hash), plans.mixValue(word, into: &hash) else { return false }
        } else {
            guard plans.mixValue(false, into: &hash) else { return false }
        }
        let codecID = UInt64(UInt(bitPattern: ObjectIdentifier(type(of: codec))))
        guard plans.mixValue(codecID, into: &hash) else { return false }
        return plans.mixValue(defaultValue, into: &hash)
    }

    static func valuesEqual(
        _ lhs: StorageKeySpec<Value>,
        _ rhs: StorageKeySpec<Value>,
        strict: Bool,
        plans: ValueHashPlans
    ) -> Bool {
        guard lhs.key == rhs.key, type(of: lhs.codec) == type(of: rhs.codec) else { return false }
        switch (lhs.namedStore, rhs.namedStore) {
        case (nil, nil):
            break
        case (let lhs?, let rhs?):
            guard let leftID = storageIdentity(of: lhs), let rightID = storageIdentity(of: rhs),
                  leftID == rightID
            else { return false }
        default:
            return false
        }
        return plans.valuesEqual(lhs.defaultValue, rhs.defaultValue, strict: strict)
    }

    private static func storageIdentity(of store: any StorageBackend) -> ObjectIdentifier? {
        #if canImport(Darwin)
            if let defaultsStore = store as? UserDefaultsStorage {
                return defaultsStore.defaultsIdentity
            }
        #endif
        guard type(of: store) is AnyObject.Type else { return nil }
        return ObjectIdentifier(store as AnyObject)
    }
}
