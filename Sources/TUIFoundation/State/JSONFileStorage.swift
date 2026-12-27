//  🖥️ TUI — A Terminal UI framework for Swift
//  JSONFileStorage.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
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
///
/// A file that is there and cannot be read as settings, such as one cut short
/// or mistyped in an edit by hand, is never written over. The app starts
/// with its defaults, and the first save moves the file aside, to
/// `settings.json.damaged` beside it, before it writes a new one: mend that
/// file and put it back to have the old settings again.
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
                return nil
            } catch {
                return StorageFailure(operation: .createDirectory, path: configDir.path, underlying: error)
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

    /// A store over `fileURL`, alone in `table`, whose backing writes the file
    /// with `writeFile`: a test's, to have a write fail.
    init(fileURL: URL, table: JSONFileStorageTable, writeFile: @escaping @Sendable (Data, URL) throws -> Void) {
        self.fileURL = fileURL
        self.backing = table.store(at: fileURL, making: { JSONFileBacking(fileURL: $0, writeFile: writeFile) })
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
