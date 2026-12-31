//  🖥️ TUI — A Terminal UI framework for Swift
//  UserDefaultsStorage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - UserDefaults Storage (Apple Platforms)

// Split by what Foundation offers, not by a list of systems: where Darwin is,
// `UserDefaults` is Apple's own, and everywhere else a JSON file stands in for
// it, so a platform not yet named (visionOS, Android, a BSD) gets one arm or
// the other rather than neither. Each site that names `UserDefaults` beside
// this one (`AppStorage`, `DefaultAppStorage`, the two customization forms,
// `Scene.defaultAppStorage`) splits the same way.
#if canImport(Darwin)
    /// A storage backend that uses UserDefaults.
    ///
    /// Useful when running on Apple platforms with standard app conventions.
    ///
    /// Any number of these may stand over one defaults domain — the default
    /// store, a `store: .standard`, a `UserDefaults(suiteName:)` made afresh
    /// each time a view is — and a write through any one of them redraws the
    /// views that read the key through any other (see `sharedKeys`). So does
    /// a write made around them all, through `UserDefaults` itself or by
    /// another process, as under SwiftUI (`UserDefaultsWatcher`).
    ///
    /// A property-list value — a `Bool`, an `Int`, a `String` and the rest
    /// (`PropertyListValue`) — is kept as itself, as SwiftUI's `AppStorage`
    /// keeps it, so `UserDefaults`' own getters read what an `@AppStorage`
    /// wrote and an `@AppStorage` reads what they set. Any other `Codable`
    /// value is kept as its JSON encoding.
    public final class UserDefaultsStorage: StorageBackend, @unchecked Sendable {  // swiftlint:disable:this concurrency_escape
        /// The underlying UserDefaults.
        ///
        /// This one property is why the class is `@unchecked`: Foundation
        /// documents `UserDefaults` as thread-safe, and its SDK marks the type's
        /// `Sendable` conformance unavailable. It stays out of ``state``,
        /// because a write to it runs the key-value observers of whoever is
        /// watching the key, and they may read this store.
        private let defaults: UserDefaults

        var defaultsIdentity: ObjectIdentifier { ObjectIdentifier(defaults) }

        private struct State {
            /// Every key this store has read or written: the bytes last seen
            /// for it, the value they decoded to, and its ``StoredKey``.
            var entries: [String: StoredEntry] = [:]

            /// The keys a scene-state store has read from `UserDefaults`, or
            /// written, and serves from here from then on (``sceneStateEntry``).
            var adopted: Set<String> = []

            /// Whether the keys this store sees are watched for changes made
            /// around it (`UserDefaultsWatcher`): not a scene-state store's,
            /// whose values are TUI's own, in a suite nothing else writes.
            var watchesKeys = true

            /// The keys this store has seen since it last took them
            /// (``takeUnwatched()``), to be watched. Almost always empty: a key
            /// is new to a store once.
            var unwatched: [(key: String, stored: StoredKey)] = []

            /// ``unwatched``, emptied.
            mutating func takeUnwatched() -> [(key: String, stored: StoredKey)] {
                guard !unwatched.isEmpty else { return [] }
                defer { unwatched = [] }
                return unwatched
            }

            /// The entry for `key`, made empty if there is none, on the key's
            /// shared ``StoredKey``.
            mutating func entry(_ key: String) -> StoredEntry {
                if let entry = entries[key] { return entry }
                let stored = UserDefaultsStorage.sharedKeys.withLock { keys in
                    if let stored = keys[key] { return stored }
                    let stored = StoredKey()
                    keys[key] = stored
                    return stored
                }
                let entry = StoredEntry(key: stored)
                entries[key] = entry
                if watchesKeys { unwatched.append((key, stored)) }
                return entry
            }
        }

        private let state = Mutex(State())

        /// One ``StoredKey`` per key, shared by every store of this type:
        /// readers of a key are registered on it whichever store they read
        /// the key through, so a write through any store reaches them all.
        ///
        /// By key alone, not by domain and key, because a `UserDefaults`
        /// cannot say which domain it is — it has no `suiteName` to read back
        /// — and two made for one suite are two objects, so neither the object
        /// nor its identity names the domain. A key of the same name in
        /// another domain shares the `StoredKey` too, which costs its
        /// readers a redraw that finds nothing changed, never a missed change.
        ///
        /// Taken only when a store first sees a key, inside its own lock;
        /// nothing takes the two the other way round.
        private static let sharedKeys = Lock<[String: StoredKey]>(initialState: [:])

        /// The suite ``sceneStateStore`` keeps its values in, or `nil` for a
        /// store that is itself another's ``sceneStateStore``.
        private let sceneStateSuite: String?

        /// The ``sceneStateStore``, made the first time it is asked for.
        private let sceneState = Mutex<UserDefaultsStorage?>(nil)

        /// Creates a UserDefaults storage with standard defaults.
        public init() {
            self.defaults = .standard
            self.sceneStateSuite = Self.sceneStateSuite(of: nil)
        }

        /// Creates a UserDefaults storage with a custom suite.
        public init(suiteName: String?) {
            self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
            self.sceneStateSuite = Self.sceneStateSuite(of: suiteName)
        }

        /// Creates a UserDefaults storage over `defaults` — what
        /// `@AppStorage(_:store:)` and `defaultAppStorage(_:)` make of the
        /// `UserDefaults` they are given.
        ///
        /// Its scene state is kept in the app's scene-state suite, as a store
        /// of `.standard` keeps it: a `UserDefaults` cannot say which suite it
        /// reads.
        ///
        /// - Parameter defaults: The defaults to read and write.
        public init(_ defaults: UserDefaults) {
            self.defaults = defaults
            self.sceneStateSuite = Self.sceneStateSuite(of: nil)
        }

        /// A store of `defaults` that is another's ``sceneStateStore``.
        private init(sceneState defaults: UserDefaults) {
            self.defaults = defaults
            self.sceneStateSuite = nil
            state.withLock { $0.watchesKeys = false }
        }

        // Measured on macOS 15, 2026-11-17.
        /// The suite the scene state of a store of `suite` is kept in: the
        /// suite's name, or the app's domain for the app's own defaults, and
        /// `.scene-state`. A suite rather than the store's own domain, because
        /// any key there is one an `@AppStorage` could name; a suite's reads
        /// do not fall through to the app's domain (measured, macOS 15), so
        /// none of its keys can.
        private static func sceneStateSuite(of suite: String?) -> String {
            (suite ?? Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName) + ".scene-state"
        }
    }

    // MARK: - Public API

    extension UserDefaultsStorage {
        /// The value stored for `key` as `T`, or `nil` when absent or
        /// undecodable, with the key's ``StoredKey``.
        ///
        /// The bytes are read from `UserDefaults` every time — another process
        /// may have written them — but decoded only when they are not the bytes
        /// the kept value came from (see `StoredEntry`).
        ///
        /// A decode failure never reports to ``StorageDiagnostics``: reading a
        /// key whose stored shape no longer matches `T` — a type that gained a
        /// field between releases — falls back to the caller's default, which
        /// is ``AppStorage``'s defined behaviour rather than a storage failure.
        /// Corrupt bytes (and schema mismatches when `TUI_DIAGNOSTICS_FILE` is
        /// set) emit once per distinct `(data, T)` on ``DiagnosticChannel``
        /// after the lock is released. Write failures, which are genuinely
        /// lossy, DO report to ``StorageDiagnostics`` (see
        /// ``store(_:forKey:)``).
        public func entry<T: Codable>(forKey key: String, as type: T.Type) -> (value: T?, key: StoredKey) {
            if sceneStateSuite == nil { return sceneStateEntry(forKey: key) }
            // A property-list value is read as itself, every time: there are no
            // bytes to keep a decoding of.
            if let stored = PropertyListValue.read(T.self, from: defaults, forKey: key) {
                let (found, new) = state.withLock { ($0.entry(key).key, $0.takeUnwatched()) }
                watch(new)
                return (stored, found)
            }
            let data = defaults.data(forKey: key)
            let (read, stored, new, diagnostic) = state.withLock { state
                -> (StoredValue<T?>, StoredKey, [(key: String, stored: StoredKey)], String?) in
                let entry = state.entry(key)
                entry.reload(data)
                let (value, diagnostic) = entry.value(forKey: key) as (T?, String?)
                return (StoredValue(value), entry.key, state.takeUnwatched(), diagnostic)
            }
            if let diagnostic { DiagnosticChannel.emit(diagnostic) }
            watch(new)
            return (read.value, stored)
        }

        /// Stores `value` for `key`: as itself where `UserDefaults` keeps such
        /// a value (`PropertyListValue`), JSON-encoded otherwise.
        ///
        /// An encode failure is reported through ``StorageDiagnostics``,
        /// unlike the read path: a value that cannot be written is data the
        /// user expected to keep, so it is worth surfacing.
        public func store<T: Codable>(_ value: T, forKey key: String) -> StoredKey {
            // A scene-state store keeps every value as its JSON (``sceneStateEntry``).
            if sceneStateSuite != nil, PropertyListValue.write(value, to: defaults, forKey: key) {
                let (stored, new) = state.withLock { state in
                    let entry = state.entry(key)
                    entry.clear()
                    return (entry.key, state.takeUnwatched())
                }
                watch(new)
                return stored
            }
            let data: Data
            do {
                data = try JSONEncoder().encode(value)
            } catch {
                StorageDiagnostics.report(
                    StorageFailure(operation: .encode, key: key, underlying: error))
                let (stored, new) = state.withLock { ($0.entry(key).key, $0.takeUnwatched()) }
                watch(new)
                return stored
            }
            defaults.set(data, forKey: key)
            let crossing = StoredValue(value)
            let (stored, new) = state.withLock { state in
                let entry = state.entry(key)
                entry.set(crossing.value, encoded: data)
                if !state.watchesKeys { state.adopted.insert(key) }
                return (entry.key, state.takeUnwatched())
            }
            watch(new)
            return stored
        }

        /// Removes any value stored for `key`. A key that was never set is
        /// not an error.
        ///
        /// Returns the key's shared ``StoredKey`` even where this store has
        /// never seen the key: readers may be waiting on it through another.
        public func remove(forKey key: String) -> StoredKey? {
            defaults.removeObject(forKey: key)
            return state.withLock { state in
                guard let entry = state.entries[key] else { return Self.sharedKeys.withLock { $0[key] } }
                entry.clear()
                if !state.watchesKeys { state.adopted.insert(key) }
                return entry.key
            }
        }

        // Bug hunt FENV-6, 2026-11-20.
        /// A scene-state store's read: of the value's JSON, which keeps an
        /// optional's `nil` as `null`, and from `UserDefaults` once.
        ///
        /// Once, because `@SceneStorage` reads a session's own copy, else the
        /// last saved from any session: read afresh each time, a session that
        /// had written nothing followed another window's writes as they were
        /// made, where it should start from the last saved and keep its place.
        /// A value once read, or written, is
        /// served from here, as the JSON store, which loads its file once,
        /// serves it. Each process keeps the value it found, so two windows
        /// running the app at once keep a value each.
        ///
        /// As JSON, because a property-list optional's `nil` removes the key
        /// (`PropertyListValue`), so a session's `nil` left no copy of its own
        /// and its read fell through to the last saved from another session;
        /// `null` reads back as a present `nil`, as in the JSON store. Nothing
        /// but `@SceneStorage` reads this suite.
        ///
        /// The ledger of sessions is read afresh every time: two processes
        /// that kept their own would each write the other's records away.
        private func sceneStateEntry<T: Codable>(forKey key: String) -> (value: T?, key: StoredKey) {
            let rereads = key == SceneStorageSessions.ledgerKey
            if !rereads, let kept = state.withLock({ state -> (StoredValue<T?>, StoredKey, String?)? in
                guard state.adopted.contains(key), let entry = state.entries[key] else { return nil }
                let (value, diagnostic) = entry.value(forKey: key) as (T?, String?)
                return (StoredValue(value), entry.key, diagnostic)
            }) {
                if let diagnostic = kept.2 { DiagnosticChannel.emit(diagnostic) }
                return (kept.0.value, kept.1)
            }
            let data = defaults.data(forKey: key)
            let (read, stored, diagnostic) = state.withLock { state -> (StoredValue<T?>, StoredKey, String?) in
                let entry = state.entry(key)
                if rereads || state.adopted.insert(key).inserted { entry.reload(data) }
                let (value, diagnostic) = entry.value(forKey: key) as (T?, String?)
                return (StoredValue(value), entry.key, diagnostic)
            }
            if let diagnostic { DiagnosticChannel.emit(diagnostic) }
            return (read.value, stored)
        }

        /// Watches `keys`, new to this store, for changes made around it — by
        /// `UserDefaults` itself, another process — through the watcher of
        /// the `UserDefaults` it reads (`UserDefaultsWatcher`).
        ///
        /// Never with this store's lock held: the watcher reads each key, and
        /// `UserDefaults` may run the watcher, which reads them all, while it
        /// does. None for a scene-state store (`State.watchesKeys`).
        private func watch(_ keys: [(key: String, stored: StoredKey)]) {
            guard !keys.isEmpty else { return }
            let watcher = UserDefaultsWatcher.of(defaults)
            for (key, stored) in keys { watcher.watch(key, announcing: stored) }
        }

        /// Asks `UserDefaults` to flush pending writes: this store's suite's,
        /// and its ``sceneStateStore``'s.
        ///
        /// Rarely needed — the system persists on its own schedule — but a
        /// terminal app can be killed by a signal between frames, so the app
        /// lifecycle calls it at shutdown.
        public func synchronize() {
            defaults.synchronize()
            // The scene state's suite too, which these `defaults` are not; only
            // where it was made, as `JSONFileStorage` does.
            sceneState.withLock { $0 }?.synchronize()
        }

        /// Where `@SceneStorage` keeps what it is given this store for: the
        /// suite `<suite>.scene-state`, or `<app domain>.scene-state` for the
        /// app's own defaults, so no key of this store can name a scene's
        /// value.
        ///
        /// A store over the same suite made afresh, as `defaultAppStorage(_:)`
        /// makes one, reads the same values, and its readers hear its writes
        /// (`sharedKeys`).
        public var sceneStateStore: any StorageBackend {
            guard let sceneStateSuite else { return self }
            return sceneState.withLock { made in
                if let made { return made }
                let store = UserDefaultsStorage(sceneState: UserDefaults(suiteName: sceneStateSuite) ?? .standard)
                made = store
                return store
            }
        }
    }

    // MARK: - Property-list values

    /// An `Optional`, seen through its type: what a stored optional's `nil`
    /// removes, and what its wrapped type keeps.
    private protocol PropertyListOptional {
        /// The wrapped value, or `nil`.
        var wrappedPropertyListValue: Any? { get }
        /// The wrapped type.
        static var wrappedPropertyListType: Any.Type { get }
    }

    extension Optional: PropertyListOptional {
        var wrappedPropertyListValue: Any? { map { $0 as Any } }
        static var wrappedPropertyListType: Any.Type { Wrapped.self }
    }

    /// The values `UserDefaults` keeps as themselves, as SwiftUI's
    /// `AppStorage` keeps them: a `Bool`, an `Int`, a `Double`, a `String`, a
    /// `Date`, `Data`, a `URL` (through `UserDefaults`' own URL methods), a
    /// type whose raw value is an `Int` or a `String` (as its raw value), and
    /// the optionals of these, whose `nil` removes the key. So
    /// `UserDefaults.standard.bool(forKey:)` reads what an `@AppStorage` of a
    /// `Bool` wrote, as it does under SwiftUI. Any other `Codable` value — a
    /// TUI extension — is kept as its JSON encoding.
    enum PropertyListValue {
        /// Whether `type` is kept as itself.
        static func isPropertyList(_ type: Any.Type) -> Bool {
            if let optional = type as? any PropertyListOptional.Type {
                return isPropertyList(optional.wrappedPropertyListType)
            }
            if let raw = type as? any RawRepresentable.Type { return rawIsPropertyList(raw) }
            return type == Bool.self || type == Int.self || type == Double.self || type == String.self
                || type == Date.self || type == Data.self || type == URL.self
        }

        private static func rawIsPropertyList<R: RawRepresentable>(_: R.Type) -> Bool {
            R.RawValue.self == Int.self || R.RawValue.self == String.self
        }

        /// Writes `value` as itself — removing the key for an optional's
        /// `nil` — or returns `false` where `T` is not kept as itself.
        static func write<T>(_ value: T, to defaults: UserDefaults, forKey key: String) -> Bool {
            guard isPropertyList(T.self) else { return false }
            switch object(value) {
            case nil: defaults.removeObject(forKey: key)
            case let url as URL: defaults.set(url, forKey: key)
            case let object?: defaults.set(object, forKey: key)
            }
            return true
        }

        /// The object `UserDefaults` keeps for `value`: its raw value for a
        /// raw-representable, the wrapped value's for an optional, `nil` for
        /// an optional's `nil`.
        private static func object(_ value: Any) -> Any? {
            if let optional = value as? any PropertyListOptional {
                return optional.wrappedPropertyListValue.flatMap(object)
            }
            if let raw = value as? any RawRepresentable { return raw.rawValue }
            return value
        }

        /// The value stored for `key` as `T` — `.some(nil)` where it is
        /// absent or of another type — or `nil` where `T` is not kept as
        /// itself, or where what is stored is bytes that may be its JSON.
        static func read<T>(_: T.Type, from defaults: UserDefaults, forKey key: String) -> T?? {
            guard isPropertyList(T.self) else { return nil }
            // Absent is `nil`, for an optional `T` too: cast, a missing
            // value would become an optional's `nil` and stand in for the
            // caller's default.
            guard let found = value(T.self, from: defaults, forKey: key) else {
                // Bytes where a `Bool`, a number, a string or a raw value
                // belongs are what TUI wrote until 2026-10-14 (0.6.0 and
                // every release before it): every value as its JSON. The caller decodes them as
                // that, and keeps the decoding, as for any other Codable
                // value; they stay as they are, so an earlier build still
                // reads them, until a write keeps the value as itself.
                if defaults.object(forKey: key) is Data { return nil }
                return .some(nil)
            }
            // Where a `Data` belongs the typed read takes those bytes as they
            // are, so they are told apart by their look: a JSON string of
            // base64 is what 0.6.0 kept a `Data` as, its six bytes for
            // `[1, 2, 3]` `"AQID"` with the quotes, and were the app's value
            // until this (bug hunt FENV-7, 2026-11-20). The one value read
            // wrongly so is one kept as itself that is such a string; a write
            // keeps a value as itself afterwards.
            if let bytes = found as? Data, isEarlierJSONData(bytes) { return nil }
            return .some(found as? T)
        }

        /// Whether `bytes` are a `Data` as 0.6.0 kept it: a JSON string, its
        /// first and last bytes `"`, of base64.
        private static func isEarlierJSONData(_ bytes: Data) -> Bool {
            let quote = UInt8(ascii: "\"")
            guard bytes.count >= 2, bytes.first == quote, bytes.last == quote else { return false }
            return (try? JSONDecoder().decode(Data.self, from: bytes)) != nil
        }

        /// What a keyed archive, as `UserDefaults` keeps a `URL` that is no
        /// file's, begins with: a binary property list's header.
        private static let archiveHeader = Data("bplist".utf8)

        /// The value stored for `key` as `type`, or `nil`.
        private static func value(_ type: Any.Type, from defaults: UserDefaults, forKey key: String) -> Any? {
            if let optional = type as? any PropertyListOptional.Type {
                return value(optional.wrappedPropertyListType, from: defaults, forKey: key)
            }
            guard let object = defaults.object(forKey: key) else { return nil }
            if type == URL.self {
                // `url(forKey:)` reads a path (a file's URL) or a keyed archive
                // (any other); other bytes are 0.6.0's JSON, which it would try
                // to unarchive. It answers `nil` for them (measured, macOS
                // 15.8, 2026-11-23), so this costs nothing it read, but asks
                // Foundation nothing it cannot answer.
                if let bytes = object as? Data, !bytes.starts(with: archiveHeader) { return nil }
                return defaults.url(forKey: key)
            }
            if let raw = type as? any RawRepresentable.Type { return fromRawValue(raw, object) }
            switch type {
            case is Bool.Type: return object as? Bool
            case is Int.Type: return object as? Int
            case is Double.Type: return object as? Double
            case is String.Type: return object as? String
            case is Date.Type: return object as? Date
            case is Data.Type: return object as? Data
            default: return nil
            }
        }

        private static func fromRawValue<R: RawRepresentable>(_: R.Type, _ object: Any) -> Any? {
            (object as? R.RawValue).flatMap(R.init(rawValue:))
        }
    }

// MARK: - UserDefaults Storage (everywhere else)

#else
    /// A storage backend that emulates UserDefaults off Apple platforms: on
    /// Linux, WebAssembly and Windows. On Windows the folder is
    /// `%APPDATA%\<appName>` (`appConfigDirectory()`).
    ///
    /// Uses a JSON file at `UserDefaults.json` (or `UserDefaults-<suite>.json`)
    /// in `appConfigDirectory()` — `$XDG_CONFIG_HOME/<appName>`, else
    /// `~/.config/<appName>` — beside the default store's `settings.json`.
    ///
    /// The XDG configuration directory rather than the data directory
    /// (`~/.local/share`) where it once was: the XDG Base Directory
    /// Specification puts a user's settings there, and defaults are settings.
    /// One directory holds all of an app's settings, and `TUI_CONFIG_DIR`
    /// moves this file with the rest.
    ///
    /// Any number of these may stand over one suite — one made afresh each
    /// time a view is, as `@AppStorage(_:store:)` makes it — and they share
    /// one backing while any of them is alive (`JSONFileStorage.files`): a write
    /// through any one of them is read through every other at once, and
    /// redraws the views that read the key through any other.
    public final class UserDefaultsStorage: StorageBackend {
        /// The underlying file storage, shared by every store over its file.
        private let storage: JSONFileBacking

        /// The suite name (nil for standard defaults).
        private let suiteName: String?

        /// Creates a UserDefaults-compatible storage with standard defaults.
        public init() {
            self.suiteName = nil
            self.storage = Self.createStorage(suiteName: nil)
        }

        /// Creates a UserDefaults-compatible storage with a custom suite.
        ///
        /// Each suite gets its own JSON file, and every store over one suite
        /// shares its backing (`JSONFileStorage.files`).
        public init(suiteName: String?) {
            self.suiteName = suiteName
            self.storage = Self.createStorage(suiteName: suiteName)
        }
    }

    // MARK: - Public API

    extension UserDefaultsStorage {
        /// The value stored for `key` as `T`, from the JSON file standing in
        /// for `UserDefaults` on this platform, with the key's ``StoredKey``.
        public func entry<T: Codable>(forKey key: String, as type: T.Type) -> (value: T?, key: StoredKey) {
            storage.entry(forKey: key, as: T.self)
        }

        /// Stores `value` for `key` in the backing file.
        public func store<T: Codable>(_ value: T, forKey key: String) -> StoredKey {
            storage.store(value, forKey: key)
        }

        /// Removes any value stored for `key`.
        public func remove(forKey key: String) -> StoredKey? {
            storage.remove(forKey: key)
        }

        /// Flushes pending writes to the backing file, and to the scene
        /// state's beside it (``JSONFileStorage/synchronize()``).
        public func synchronize() {
            storage.synchronize()
        }

        /// Where `@SceneStorage` keeps what it is given this store for: the
        /// backing file's own (``JSONFileStorage/sceneStateStore``), a file
        /// beside it, so no key of this store can name a scene's value.
        public var sceneStateStore: any StorageBackend {
            storage.sceneStateStore
        }

        // MARK: - UserDefaults-compatible convenience methods

        /// Returns the string value for the given key.
        public func string(forKey key: String) -> String? {
            value(forKey: key)
        }

        /// Returns the integer value for the given key.
        public func integer(forKey key: String) -> Int {
            value(forKey: key) ?? 0
        }

        /// Returns the double value for the given key.
        public func double(forKey key: String) -> Double {
            value(forKey: key) ?? 0.0
        }

        /// Returns the boolean value for the given key.
        public func bool(forKey key: String) -> Bool {
            value(forKey: key) ?? false
        }

        /// Returns the data value for the given key.
        public func data(forKey key: String) -> Data? {
            value(forKey: key)
        }

        /// Returns the array value for the given key.
        public func array<T: Codable>(forKey key: String) -> [T]? {
            value(forKey: key)
        }

        /// Returns the dictionary value for the given key.
        public func dictionary<K: Codable & Hashable, V: Codable>(forKey key: String) -> [K: V]? {
            value(forKey: key)
        }

        /// Sets a string value for the given key.
        public func set(_ value: String?, forKey key: String) {
            if let value {
                setValue(value, forKey: key)
            } else {
                removeValue(forKey: key)
            }
        }

        /// Sets an integer value for the given key.
        public func set(_ value: Int, forKey key: String) {
            setValue(value, forKey: key)
        }

        /// Sets a double value for the given key.
        public func set(_ value: Double, forKey key: String) {
            setValue(value, forKey: key)
        }

        /// Sets a boolean value for the given key.
        public func set(_ value: Bool, forKey key: String) {
            setValue(value, forKey: key)
        }

        /// Sets a data value for the given key.
        public func set(_ value: Data?, forKey key: String) {
            if let value {
                setValue(value, forKey: key)
            } else {
                removeValue(forKey: key)
            }
        }
    }

    // MARK: - Private Helpers

    extension UserDefaultsStorage {
        /// The backing of `suiteName`'s file: the one every live store over it
        /// shares, or a new one (`JSONFileStorage.files`).
        fileprivate static func createStorage(suiteName: String?) -> JSONFileBacking {
            let appDir = appConfigDirectory()

            // Use suite name in filename if provided
            let filename: String
            if let suite = suiteName {
                filename = "UserDefaults-\(fileNamePart(suite)).json"
            } else {
                filename = "UserDefaults.json"
            }

            let fileURL = appDir.appendingPathComponent(filename)
            return JSONFileStorage.files.store(at: fileURL) {
                // Only for a backing about to be made: a live one's folder is
                // there.
                do {
                    try FileManager.default.createDirectory(
                        at: appDir, withIntermediateDirectories: true)
                    return nil
                } catch {
                    return StorageFailure(operation: .createDirectory, path: appDir.path, underlying: error)
                }
            }
        }

        /// `suite` as part of a file's name. On Windows, each character a file
        /// name cannot hold is `_`: a `:` named an alternate data stream of the
        /// file before it (`UserDefaults-a:b.json` wrote a stream `b.json` of
        /// `UserDefaults-a`), and a `\` or `/` a folder that does not exist.
        /// Elsewhere as it is, so a file already written keeps its name.
        static func fileNamePart(_ suite: String) -> String {
            #if os(Windows)
                String(suite.map { FileNameRules.isForbiddenOnWindows($0) ? "_" : $0 })
            #else
                suite
            #endif
        }
    }
#endif
