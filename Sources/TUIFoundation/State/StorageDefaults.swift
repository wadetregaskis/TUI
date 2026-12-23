//  🖥️ TUI — A Terminal UI framework for Swift
//  StorageDefaults.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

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
        get {
            if let made = backendStore.withLock({ $0 }) { return made }
            // Made outside the lock: loading it can report a failure to the
            // app's handler, which may read a setting. That read finds this
            // unset, makes a store over the backing already loaded, and it is
            // the one kept.
            let made = makeBackend()
            return backendStore.withLock { store in
                if let store { return store }
                store = made
                return made
            }
        }
        set { backendStore.withLock { $0 = newValue } }
    }

    /// ``backend``'s storage, made the first time it is asked for. Read each
    /// time an `@AppStorage` that names no store and has none from its view's
    /// environment is read or written.
    private static let backendStore = Mutex<(any StorageBackend)?>(nil)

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
