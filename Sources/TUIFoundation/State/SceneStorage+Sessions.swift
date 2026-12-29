//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneStorage+Sessions.swift
//
//  `@SceneStorage` per terminal session: the session's keys, and the ledger
//  that bounds how many sessions a store keeps.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - The Session's Keys

// Design: `Documentation/Historical/State and dynamic properties/Scene storage
// per terminal session.md`.
/// Where a ``SceneStorage`` keeps its values for one terminal session, and
/// the record of the sessions a store holds, which bounds them.
///
/// A property keeps two copies of each value, both in its scene-state store
/// (``StorageBackend/sceneStateStore``): the session's, under
/// ``key(_:session:)``, and the one last saved from any session, under its
/// plain key. It reads the session's, else the last saved, else its default.
enum SceneStorageSessions {
    /// The key a session keeps `scopedKey` (the window's namespace and the
    /// declared key) under: `@`, a fixed-length digest of the session, a dot
    /// and the key, so `@0123456789abcdef.viewer#2.tab`.
    ///
    /// A digest rather than the session itself, which is a terminal's own
    /// string (a path, a UUID, `w0t0p0:…`): fixed in length, so no session's
    /// characters can run into the key after it, and no terminal's
    /// identifiers are written into the app's preferences.
    static func key(_ scopedKey: String, session: String) -> String {
        // A collision would only mix two of one user's own sessions.
        "@" + session.stableDigest + "." + scopedKey
    }

    // MARK: - The Ledger

    /// The key the ledger is kept under. `@` and no digest, so no session's
    /// keys can be it.
    static let ledgerKey = "@sessions"

    // The owner, 2026-11-08: "let's not put any limit on how many sessions
    // there can be. If it somehow becomes a problem, such as for performance,
    // then we will address that as it rises".
    /// How long a session that wrote nothing is kept: 30 days, longer than a
    /// window is left alone and still come back to, short enough that a
    /// terminal's ended sessions do not pile up.
    ///
    /// The only bound: there is no cap on how many sessions a store keeps.
    static let sessionLifetime: TimeInterval = 30 * 24 * 60 * 60

    /// How stale a session's last-written stamp may grow before a write
    /// renews it: an hour. A write that adds no key and finds a fresher stamp
    /// leaves the ledger alone, so a slider bound to scene storage costs one
    /// ledger read a tick, not a ledger write.
    static let stampInterval: TimeInterval = 60 * 60

    /// One session's record: when it last wrote, and the keys it wrote, which
    /// go when it does — a store cannot list its keys.
    struct Record: Codable, Equatable {
        /// When the session last wrote, as seconds since 1970.
        var lastWritten: TimeInterval
        /// Every key the session has written (``key(_:session:)``).
        var keys: [String]
    }

    /// Notes in `store`'s ledger that `session` wrote `key` at `now`, and
    /// drops the sessions that wrote nothing for ``sessionLifetime``, with
    /// their keys.
    ///
    /// Read and written past observation: no view reads the ledger.
    static func noteWrite(of key: String, session: String, in store: any StorageBackend, now: Date) {
        let stamp = now.timeIntervalSince1970
        let known = store.entry(forKey: ledgerKey, as: [String: Record].self).value?[session]
        if let known, known.keys.contains(key), stamp - known.lastWritten < stampInterval { return }
        // What another copy of the app has written since this one read it: a
        // ledger as old as this copy's start drops the sessions begun since,
        // and the values of any it last saw a lifetime ago.
        (store as? JSONFileBacking)?.readAgain(ledgerKey)
        var ledger = store.entry(forKey: ledgerKey, as: [String: Record].self).value ?? [:]
        var record = ledger[session] ?? Record(lastWritten: stamp, keys: [])
        // This session's own, which may not have reached the file yet.
        for own in (known?.keys ?? []) + [key] where !record.keys.contains(own) { record.keys.append(own) }
        record.lastWritten = stamp
        ledger[session] = record

        let kept = Set(ledger.filter { stamp - $0.value.lastWritten <= sessionLifetime }.keys)
        for (dropped, record) in ledger where !kept.contains(dropped) {
            for key in record.keys { store.removeValue(forKey: key) }
            ledger[dropped] = nil
        }
        _ = store.store(ledger, forKey: ledgerKey)
    }
}

// MARK: - The Environment Value

extension EnvironmentValues {
    private struct SceneStorageSessionKey: EnvironmentKey {
        static let defaultValue: String? = nil
    }

    /// The terminal session the app runs in (`TerminalSession`), whose own
    /// copies a ``SceneStorage`` reads first and writes beside the last
    /// saved, or `nil` for none: only the last saved, as over a plain ssh
    /// connection. Set at the root by the app's run loop, and nowhere else,
    /// so a headless run or a test never depends on the terminal it was
    /// started from.
    package var sceneStorageSession: String? {
        get { self[SceneStorageSessionKey.self] }
        set { self[SceneStorageSessionKey.self] = newValue }
    }
}
