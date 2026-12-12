//  🖥️ TUI — A Terminal UI framework for Swift
//  AppStorage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - JSON File Storage

/// A storage backend that persists data to a JSON file.
///
/// This is the default storage backend for TUI apps. Data is stored in the
/// app-specific configuration directory (see `appConfigDirectory()`):
/// `~/Library/Application Support/[appName]/settings.json` on macOS, or
/// `$XDG_CONFIG_HOME/[appName]/settings.json` (else `~/.config/...`) elsewhere.
///
/// Any number of stores may stand over one file, such as one made afresh each
/// time a view's body runs. While any of them is alive they share what they
/// hold: a write through one is read through every other at once, and redraws
/// the views that read the key through any of them.
public final class JSONFileStorage: StorageBackend {
    /// What the store reads and writes through: the one every live store over
    /// its file shares (``files``).
    let backing: JSONFileBacking

    // Process-wide by the owner's grant under "No Singletons", O-05 (a),
    // 2026-11-21, for suites' files; widened to every JSON file by the owner
    // on 2026-12-12 (JSON-STORE-SHARE). A store made in a view's body each
    // frame loaded the file before an earlier store's save of a write had
    // landed, so it read the old value and never heard the write.
    /// The backing of each file a store stands over, shared by every store
    /// over it and held weakly (``JSONFileStorageTable``): the stores made
    /// with this type's initialisers, and on Linux, WebAssembly and Windows a
    /// ``UserDefaultsStorage``'s.
    ///
    /// Process-wide: it is keyed by the file alone, so stores over one file
    /// share it because they are one store's worth of state, whoever made
    /// them, and two apps in one process sharing a file is the point; and it
    /// holds nothing a store does not, so a backing goes with its last store.
    static let files = JSONFileStorageTable()

    /// The file the store reads and writes: `settings.json` in
    /// `appConfigDirectory()` for a store made with ``init()``.
    public let fileURL: URL

    /// Creates a JSON file storage with default location.
    public init() {
        let configDir = appConfigDirectory()
        let fileURL = configDir.appendingPathComponent("settings.json")
        self.fileURL = fileURL
        self.backing = Self.files.store(at: fileURL) {
            // Only for a backing about to be made: a live one's folder is
            // there. A failure here is not fatal — the write may still succeed
            // if the directory already exists — but it is the usual first sign
            // that the config path is unwritable, so it is reported rather
            // than dropped.
            do {
                try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
            } catch {
                StorageDiagnostics.report(
                    StorageFailure(
                        operation: .createDirectory, path: configDir.path, underlying: error))
            }
        }
    }

    /// Creates a JSON file storage with a custom file URL.
    public init(fileURL: URL) {
        self.fileURL = fileURL
        self.backing = Self.files.store(at: fileURL)
    }

    /// A store over `fileURL` that shares a backing only with the other
    /// stores of `table`: a test's, standing for another process's store
    /// over the same file.
    init(fileURL: URL, table: JSONFileStorageTable) {
        self.fileURL = fileURL
        self.backing = table.store(at: fileURL)
    }

    #if !canImport(WASILibc)
        /// A store at `fileURL` that saves on `saveQueue` if it is the first
        /// live store over its file: a test's, which it can hold, to know no
        /// save has run.
        init(fileURL: URL, saveQueue: DispatchQueue) {
            self.fileURL = fileURL
            self.backing = Self.files.store(
                at: fileURL, making: { JSONFileBacking(fileURL: $0, saveQueue: saveQueue) })
        }
    #endif

    /// Where `@SceneStorage` keeps what it is given this store for: a file of
    /// its own beside this one's, `settings.scenes.json` beside
    /// `settings.json`, so no key of this store can name a scene's value.
    public var sceneStateStore: any StorageBackend {
        backing.sceneStateStore
    }
}

// MARK: - Public API

extension JSONFileStorage {
    /// The value stored for `key` as `T`, or `nil` when absent or
    /// undecodable, with the key's ``StoredKey``.
    ///
    /// Served from memory, never from disk, because this is read on the
    /// render path. A value that does not decode is not an error: falling back
    /// to the caller's default is ``AppStorage``'s defined behaviour. See
    /// ``StorageDiagnostics``.
    public func entry<T: Codable>(forKey key: String, as type: T.Type) -> (value: T?, key: StoredKey) {
        backing.entry(forKey: key, as: T.self)
    }

    /// Stores `value` for `key` and schedules a write.
    ///
    /// The value in memory is updated synchronously — a read straight after a
    /// write sees the new value — while the file is written on a serial queue,
    /// so a per-keystroke setting does not put file I/O in the frame. Encode
    /// failures report through ``StorageDiagnostics``; see
    /// ``synchronize()`` for the flush that makes a pending write durable.
    public func store<T: Codable>(_ value: T, forKey key: String) -> StoredKey {
        backing.store(value, forKey: key)
    }

    /// Removes any value stored for `key`, scheduling the write as
    /// ``store(_:forKey:)`` does.
    public func remove(forKey key: String) -> StoredKey? {
        backing.remove(forKey: key)
    }

    /// Blocks until everything written so far is on disk: through this
    /// store, and through its ``sceneStateStore``.
    ///
    /// Call before exiting: writes are otherwise queued, and a terminal app
    /// can be killed by a signal between frames.
    public func synchronize() {
        backing.synchronize()
    }
}

// MARK: - Storage Defaults

/// Provides the default storage backend for ``AppStorage``.
///
/// Override the backend before creating any `@AppStorage` properties
/// if you want to use a custom storage backend. To use another store for
/// part of an app only, set it with `defaultAppStorage(_:)` on a view or a
/// scene instead.
///
/// ```swift
/// StorageDefaults.backend = MyCustomBackend()
/// ```
public enum StorageDefaults {
    /// The default storage backend used by ``AppStorage``.
    ///
    /// Matches SwiftUI's `@AppStorage`, which is backed by `UserDefaults`:
    /// - **Apple platforms**: ``UserDefaultsStorage`` over `UserDefaults.standard`,
    ///   so values land in the system preferences domain —
    ///   `~/Library/Preferences/<bundle-identifier>.plist` when the app is bundled
    ///   (the identifier comes from its `Info.plist`), else
    ///   `~/Library/Preferences/<executable-name>.plist` for a plain CLI binary.
    /// - **Linux / other**: ``JSONFileStorage``, since Foundation's `UserDefaults`
    ///   does not reliably persist there — written under `appConfigDirectory()`
    ///   (`$XDG_CONFIG_HOME/<app>/settings.json`, else `~/.config/<app>/…`; on
    ///   Windows `%APPDATA%\<app>\settings.json`).
    ///
    /// Setting `TUI_CONFIG_DIR` in the environment overrides both: storage
    /// becomes file-backed under that directory on every platform. That is the
    /// isolation hook for test harnesses — on Apple platforms `UserDefaults`
    /// ignores a `$HOME` override, so without it a "sandboxed" run reads and
    /// writes the developer's real preferences domain.
    ///
    /// Override before creating any `@AppStorage` properties to use a custom backend.
    public static var backend: StorageBackend {
        get { backendStore.withLock { $0 } }
        set { backendStore.withLock { $0 = newValue } }
    }

    /// ``backend``'s storage, made the first time it is asked for. Read each
    /// time an `@AppStorage` that names no store and has none from its view's
    /// environment is read or written.
    private static let backendStore = Mutex<any StorageBackend>(makeBackend())

    /// The store ``backend`` starts as.
    private static func makeBackend() -> any StorageBackend {
        if let override = ProcessInfo.processInfo.environment["TUI_CONFIG_DIR"],
            !override.isEmpty
        {
            // JSONFileStorage roots itself at appConfigDirectory(), which
            // honours the same override.
            return JSONFileStorage()
        }
        #if canImport(Darwin)
            return UserDefaultsStorage()
        #else
            return JSONFileStorage()
        #endif
    }
}

// MARK: - AppStorage Property Wrapper

/// A property wrapper that reads and writes to persistent storage.
///
/// Use `@AppStorage` to persist simple values across app launches.
/// Values are `Codable`, or `RawRepresentable` with a `Codable` raw value,
/// which is what is stored.
///
/// # Example
///
/// ```swift
/// struct SettingsView: View {
///     @AppStorage("username") var username = "Guest"
///     @AppStorage("darkMode") var darkMode = false
///     @AppStorage("fontSize") var fontSize = 14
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
    private let environmentStore: Lock<(any StorageBackend)?>?

    /// The property for `key`, falling back to `defaultValue`, in `store`, or
    /// in its view's default store when that is `nil`, kept as `codec` says.
    private init(key: String, defaultValue: Value, store: (any StorageBackend)?, codec: any StorageCodec<Value>) {
        self.key = key
        self.defaultValue = defaultValue
        self.codec = codec
        self.namedStore = store
        self.environmentStore = store == nil ? Lock(initialState: nil) : nil
    }

    /// The store read and written: the one named, else the one found for the
    /// view, else the process's default.
    private var storage: any StorageBackend {
        if let namedStore { return namedStore }
        return environmentStore?.withLock { $0 } ?? StorageDefaults.backend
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
    /// modules add (a tab view's customization, a table's columns) can reach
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
    /// Disfavoured, so a type that is `Codable` too keeps the `Codable` form
    /// it had before this one existed.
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

extension AppStorage: EnvironmentResolvable {
    /// Hands a property that names no store the one `defaultAppStorage(_:)`
    /// set where its view is, before the view's body runs.
    package func resolveEnvironment(_ environment: EnvironmentValues) {
        guard let environmentStore else { return }
        let store = environment.defaultAppStorage?.store
        environmentStore.withLock { $0 = store }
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
