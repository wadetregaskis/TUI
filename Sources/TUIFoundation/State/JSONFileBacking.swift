//  🖥️ TUI — A Terminal UI framework for Swift
//  JSONFileBacking.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - JSON File Backing

/// One JSON file's values, as the stores over it read and write them: what a
/// ``JSONFileStorage`` stands on, and on Linux, WebAssembly and Windows a
/// ``UserDefaultsStorage``.
///
/// A store is a handle on one of these. The values, their ``StoredKey``s, the
/// save queue and the scene state are all here, so that stores over one file
/// can share them (``JSONFileStorageTable``).
final class JSONFileBacking: StorageBackend {
    /// The file the backing reads and writes.
    let fileURL: URL

    /// What changes, behind one lock that guards nothing slow: disk writes
    /// snapshot under the lock and write outside it.
    private struct State {
        /// Every key this store has read, loaded or written: its persisted
        /// bytes, the value they last decoded to, and its ``StoredKey``. A key
        /// read and never stored keeps an entry with no bytes, so the readers
        /// waiting on its `StoredKey` hear of the first write.
        var entries: [String: StoredEntry] = [:]

        /// The keys THIS instance has written or removed since its last flush.
        ///
        /// A flush merges these — and only these — over what is currently on
        /// disk, and forgets them once they are written: kept, every later
        /// flush put back every key the instance had ever written, with the
        /// bytes it held for it, over a sibling's newer write. Snapshotting the whole cache instead rewrote the entire file
        /// from a copy loaded once at startup, so two instances of one app (two
        /// terminal tabs) silently clobbered each other's saved settings: the
        /// second to write anything erased everything the first had saved since
        /// launch. Merging per key narrows a lost update to a key both actually
        /// contested.
        var dirtyKeys: Set<String> = []

        /// Whether a save is already queued. Writes arrive in bursts (a slider
        /// bound to storage emits one per tick); one queued flush snapshots
        /// whatever the cache holds when it runs, so the burst costs one disk
        /// write, not one per tick.
        var savePending = false

        /// Why the file could not be loaded, until it has been reported
        /// (``JSONFileBacking/takeLoadFailure()``).
        var loadFailure: StorageFailure?

        /// The entry for `key`, made empty if there is none.
        mutating func entry(_ key: String) -> StoredEntry {
            if let entry = entries[key] { return entry }
            let entry = StoredEntry()
            entries[key] = entry
            return entry
        }

        /// Notes that `key` must reach the disk, and returns whether a flush
        /// has to be started for it (``flushSoon()``): none does if one is
        /// already queued, since that one will snapshot this write too.
        mutating func noteChanged(_ key: String) -> Bool {
            dirtyKeys.insert(key)
            guard !savePending else { return false }
            savePending = true
            return true
        }
    }

    private let state = Mutex(State())

    /// Writes a whole file. The backing's own, except in a test that needs a
    /// write to fail.
    private let writeFile: @Sendable (Data, URL) throws -> Void

    /// Whether this store is another's ``sceneStateStore``, and so its own.
    private let isSceneState: Bool

    /// The ``sceneStateStore``, made the first time it is asked for: most apps
    /// keep no scene state, and should not read a file for it.
    private let sceneState = Mutex<JSONFileBacking?>(nil)

    /// Serialises every disk write. A dedicated serial queue rather than
    /// `Task.detached` for three reasons: writes land in submission order (two
    /// detached saves could race and let an older snapshot win the file);
    /// `synchronize()` can flush *behind* any queued save with a plain
    /// `queue.sync`; and a slow disk never occupies a width-limited
    /// cooperative-pool thread.
    ///
    /// wasip1 has no threads, so it has no queue either, and the two properties
    /// the queue was buying — ordering and coalescing — are already the
    /// property of a single thread that does the write where it stands. The
    /// arms below say so at each of the two hops rather than pretending to a
    /// concurrency this platform does not have.
    #if !canImport(WASILibc)
        private let saveQueue: DispatchQueue

        /// A queue of a store's own to save on.
        private static func makeSaveQueue() -> DispatchQueue {
            DispatchQueue(label: "TUI.JSONFileStorage.save", qos: .utility)
        }
    #endif

    /// A backing for `fileURL`, loaded from it.
    convenience init(fileURL: URL) {
        self.init(fileURL: fileURL, writeFile: { try $0.writeAtomicallyWherePossible(to: $1) })
    }

    /// A backing for `fileURL`, loaded from it, which writes the file with
    /// `writeFile`: a test's, to have a write fail.
    init(fileURL: URL, writeFile: @escaping @Sendable (Data, URL) throws -> Void) {
        self.fileURL = fileURL
        self.isSceneState = false
        self.writeFile = writeFile
        #if !canImport(WASILibc)
            self.saveQueue = Self.makeSaveQueue()
        #endif
        loadFromDisk()
    }

    #if !canImport(WASILibc)
        /// A backing for `fileURL` that saves on `saveQueue`: a test's, which
        /// it can hold, to know no save has run.
        init(fileURL: URL, saveQueue: DispatchQueue) {
            self.fileURL = fileURL
            self.isSceneState = false
            self.writeFile = { try $0.writeAtomicallyWherePossible(to: $1) }
            self.saveQueue = saveQueue
            loadFromDisk()
        }
    #endif

    /// A backing for `fileURL`, which is another's ``sceneStateStore`` where
    /// `isSceneState` says so.
    private init(fileURL: URL, isSceneState: Bool) {
        self.fileURL = fileURL
        self.isSceneState = isSceneState
        self.writeFile = { try $0.writeAtomicallyWherePossible(to: $1) }
        #if !canImport(WASILibc)
            self.saveQueue = Self.makeSaveQueue()
        #endif
        loadFromDisk()
    }

    // Bug hunt FENV-2, 2026-11-20.
    /// Writes what is still unsaved: a store let go with a save queued would
    /// otherwise never write it, for the queued save holds the store weakly
    /// and finds it gone. Synchronous, and
    /// without the queue: no save of this store can be running, since a
    /// running one holds the store, and where the last hold was a save's own
    /// this runs on the queue already, after it. Nothing is written for a
    /// store with nothing unsaved, as a store made for a frame and let go
    /// has.
    deinit {
        if state.withLock({ !$0.dirtyKeys.isEmpty }), let failure = flushToDisk() {
            StorageDiagnostics.report(failure)
        }
    }

    /// Where `@SceneStorage` keeps what it is given this store for: a file of
    /// its own beside this one's, `settings.scenes.json` beside
    /// `settings.json`, so no key of this store can name a scene's value.
    var sceneStateStore: any StorageBackend {
        if isSceneState { return self }
        let store = sceneState.withLock { made in
            if let made { return made }
            let name = fileURL.deletingPathExtension().lastPathComponent + ".scenes.json"
            let store = JSONFileBacking(
                fileURL: fileURL.deletingLastPathComponent().appendingPathComponent(name), isSceneState: true)
            made = store
            return store
        }
        // Outside the lock, which the app's handler may need.
        if let failure = store.takeLoadFailure() { StorageDiagnostics.report(failure) }
        return store
    }

    /// Why the file could not be loaded, the first time it is asked. Whoever
    /// made the backing reports it, once the app's handler, asking for the
    /// same store, would be given this one.
    func takeLoadFailure() -> StorageFailure? {
        state.withLock { state in
            defer { state.loadFailure = nil }
            return state.loadFailure
        }
    }
}

// MARK: - Reading and Writing

extension JSONFileBacking {
    /// The value stored for `key` as `T`, or `nil` when absent or
    /// undecodable, with the key's ``StoredKey``.
    ///
    /// Served from memory, never from disk, because this is read on the
    /// render path: the value the bytes last decoded to when it is a `T`, else
    /// decoded from the bytes the file was loaded into at init (see
    /// `StoredEntry`). A decode failure never reports to ``StorageDiagnostics``:
    /// falling back to the caller's default is ``AppStorage``'s defined
    /// behaviour, not a storage failure. Corrupt bytes (and schema mismatches
    /// when `TUI_DIAGNOSTICS_FILE` is set) emit once per distinct `(data, T)`
    /// on ``DiagnosticChannel`` after the lock is released.
    func entry<T: Codable>(forKey key: String, as type: T.Type) -> (value: T?, key: StoredKey) {
        let (read, stored, diagnostic) = state.withLock { state -> (StoredValue<T?>, StoredKey, String?) in
            let entry = state.entry(key)
            let (value, diagnostic) = entry.value(forKey: key) as (T?, String?)
            return (StoredValue(value), entry.key, diagnostic)
        }
        if let diagnostic { DiagnosticChannel.emit(diagnostic) }
        return (read.value, stored)
    }

    /// Stores `value` for `key` and schedules a write.
    ///
    /// The value in memory is updated synchronously — a read straight after a
    /// write sees the new value — while the file is written on a serial queue,
    /// so a per-keystroke setting does not put file I/O in the frame. Encode
    /// failures report through ``StorageDiagnostics``; see
    /// ``synchronize()`` for the flush that makes a pending write durable.
    func store<T: Codable>(_ value: T, forKey key: String) -> StoredKey {
        let data: Data
        do {
            data = try JSONEncoder().encode(value)
        } catch {
            // Reported before the lock is taken at all, deliberately, rather
            // than from a `catch` inside the critical section: ``report`` runs
            // the app's handler synchronously on this thread, and the lock
            // cannot be taken twice. A handler that touches this backend — even
            // just `value(forKey:)`, the coalescing ``StorageDiagnostics``
            // invites — would re-enter it, which ends the process. `flushToDisk`
            // reports after its own unlock for the same reason.
            StorageDiagnostics.report(
                StorageFailure(operation: .encode, key: key, path: fileURL.path, underlying: error))
            return state.withLock { $0.entry(key).key }
        }

        let crossing = StoredValue(value)
        let (stored, needsFlush) = state.withLock { state in
            let entry = state.entry(key)
            entry.set(crossing.value, encoded: data)
            return (entry.key, state.noteChanged(key))
        }
        if needsFlush { flushSoon() }
        return stored
    }

    /// Removes any value stored for `key`, scheduling the write as
    /// ``store(_:forKey:)`` does.
    func remove(forKey key: String) -> StoredKey? {
        let (stored, needsFlush) = state.withLock { state -> (StoredKey?, Bool) in
            let entry = state.entries[key]
            entry?.clear()
            return (entry?.key, state.noteChanged(key))
        }
        if needsFlush { flushSoon() }
        return stored
    }

    /// Blocks until everything written so far is on disk: through this
    /// store, and through its ``sceneStateStore``.
    ///
    /// Call before exiting: writes are otherwise queued, and a terminal app
    /// can be killed by a signal between frames.
    func synchronize() {
        // A plain sync hop onto the serial save queue: any already-queued
        // asynchronous save runs first, then this flush writes whatever the
        // cache holds now — so "synchronize then exit" cannot lose a value.
        #if canImport(WASILibc)
            let failure = flushToDisk()
        #else
            let failure = saveQueue.sync { self.flushToDisk() }
        #endif
        if let failure { tell(of: failure, elsewhere: false) }
        // And the scene state kept beside this store, which `@SceneStorage`
        // writes on a queue of its own: an app reaches that store only through
        // this one, and quitting flushed only this one, so a scene's last write
        // before a quit could miss its file. Only where it was made: a store
        // never asked for reads no file just to be flushed.
        sceneState.withLock { $0 }?.synchronize()
    }
}

// MARK: - Private Helpers

extension JSONFileBacking {
    fileprivate func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

        do {
            let data = try Data(contentsOf: fileURL)
            guard let decoded = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                // JSON, but an array or a lone value: as lost to the app as a
                // file that does not parse, and said as that one is.
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: fileURL.path])
            }
            state.withLock { state in
                // Each key's value is its JSON in base64. Any other value
                // is one a later TUI kept some other way: skipped, not
                // the file — cast to `[String: String]` whole, one such
                // value read as an empty file, every setting at its
                // default. ``flushToDisk()`` keeps it as it was.
                for (key, value) in decoded {
                    if let base64String = value as? String, let valueData = Data(base64Encoded: base64String) {
                        state.entries[key] = StoredEntry(data: valueData)
                    }
                }
            }
        } catch {
            // Starting fresh is the right recovery, but the app has just lost
            // every stored setting and should be able to say so.
            let failure = StorageFailure(operation: .load, path: fileURL.path, underlying: error)
            state.withLock { $0.loadFailure = failure }
        }
    }

    /// Queues one flush, once ``State/noteChanged(_:)`` has said one is needed.
    /// Bursts coalesce: if a flush is already queued it will snapshot this
    /// write too, so a slider dragging a bound value costs one disk write per
    /// drain, not one per tick.
    ///
    /// Called outside the lock, because on wasip1 the flush runs right here,
    /// and it takes the lock itself and reports a failed write to the app's
    /// handler.
    fileprivate func flushSoon() {
        #if canImport(WASILibc)
            // Inline, and therefore synchronous: the burst-coalescing above still
            // holds (`savePending` is cleared by the flush), and a write that
            // cannot be deferred to another thread is better done now than not
            // at all.
            if let failure = flushToDisk() { tell(of: failure, elsewhere: false) }
        #else
            // Weakly, so a queued save does not keep a store alive; one let go
            // first writes what is unsaved as it goes (`deinit`).
            saveQueue.async { [weak self] in
                guard let self, let failure = self.flushToDisk() else { return }
                self.tell(of: failure, elsewhere: true)
            }
        #endif
    }

    /// The stores whose failures the app's handler is being told of here.
    @TaskLocal private static var telling: Set<ObjectIdentifier> = []

    /// Records a failed save, and tells the app's handler of it: `elsewhere`,
    /// on another thread, from the save queue. A handler that tried the save
    /// again there would wait for the queue it was on.
    ///
    /// Not of one the handler made itself by trying the save again, which would
    /// go round until its stack was gone.
    private func tell(of failure: StorageFailure, elsewhere: Bool) {
        guard let handler = StorageDiagnostics.record(failure) else { return }
        let store = ObjectIdentifier(self)
        guard !Self.telling.contains(store) else { return }
        let tell: @Sendable () -> Void = {
            Self.$telling.withValue(Self.telling.union([store])) { handler(failure) }
        }
        #if !canImport(WASILibc)
            if elsewhere {
                DispatchQueue.global(qos: .utility).async(execute: tell)
                return
            }
        #endif
        tell()
    }

    /// Reads the value of `key` again from the file, for one another process
    /// may have written since and this one is about to write over. Not one
    /// this instance has yet to save.
    func readAgain(_ key: String) {
        guard case .settings(let onDisk) = fileOnDisk() else { return }
        let data = (onDisk[key] as? String).flatMap { Data(base64Encoded: $0) }
        state.withLock { state in
            guard !state.dirtyKeys.contains(key) else { return }
            state.entry(key).reload(data)
        }
    }

    /// Runs only on `saveQueue`. Snapshots this instance's changes under the
    /// lock, then serialises and writes OUTSIDE it — the old detached save
    /// iterated the cache with no lock at all, racing `setValue`'s mutation on
    /// the main thread (a CoW dictionary read overlapping a mutation of the
    /// same reference).
    ///
    /// - Returns: Why it failed, if it did, for the caller to report: nothing
    ///   that runs on the save queue may call the app's handler.
    fileprivate func flushToDisk() -> StorageFailure? {
        let changed = state.withLock { state in
            state.savePending = false
            let changed = state.dirtyKeys.map { ($0, state.entries[$0]?.data) }
            state.dirtyKeys.removeAll()
            return changed
        }
        guard !changed.isEmpty else { return nil }
        // No other copy of the app may write between the read and the write:
        // the later would put back what it had read, without the other's keys.
        return InterprocessLock.holding(for: fileURL) { write(changed) }
    }

    /// Writes `changed` over what is on disk, for ``flushToDisk()``.
    private func write(_ changed: [(String, Data?)]) -> StorageFailure? {
        // Start from what is on disk NOW — another instance may have written
        // since this one loaded — and overlay only this instance's own
        // changes. See `dirtyKeys`. A fresh read each flush rather than a
        // kept file handle: flushes are rare (bursts coalesce), and the read
        // is what makes a sibling's keys survive. Every value on disk is kept,
        // whatever it is: one this build cannot read is a later TUI's, and an
        // app built with it reads it again (the API stability policy's
        // persisted state). Read as `[String: String]`, one such value failed
        // the cast and this write erased every key it had not made itself.
        //
        // A file that is there and is not settings is not an empty one: a
        // file cut short, or mistyped in an edit by hand, written over with
        // the keys that changed, lost every other setting it held. Every
        // setting held here is written in its place, and it is set aside
        // whole (`replaceDamagedFile`). One that cannot be read at all says
        // nothing of what it holds (no descriptors left, an input error, a
        // network home gone stale), so nothing is moved or written for it.
        var serializable: [String: Any] = [:]
        var isDamaged = false
        switch fileOnDisk() {
        case .none: break
        case .settings(let onDisk): serializable = onDisk
        case .unreadable(let error): return stillToWrite(changed, after: error)
        case .damaged:
            isDamaged = true
            let held: [(String, Data)] = state.withLock { state in
                state.entries.compactMap { held in held.value.data.map { (held.key, $0) } }
            }
            for (key, data) in held {
                serializable[key] = data.base64EncodedString()
            }
        }
        for (key, data) in changed {
            serializable[key] = data?.base64EncodedString()
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: serializable, options: .prettyPrinted)
            if isDamaged {
                try replaceDamagedFile(with: data)
            } else {
                // Atomically where the platform can: a half-written settings
                // file is worse than a stale one. Not on WASI, which has no
                // atomic write.
                try writeFile(data, fileURL)
            }
            return nil
        } catch {
            // The write that just failed is the whole point of the API: without
            // this report the app shows a saved setting that will not survive
            // the next launch.
            return stillToWrite(changed, after: error)
        }
    }

    /// Keeps `changed` as this instance's to write, so the next flush tries
    /// them again, and gives the failure to report.
    private func stillToWrite(_ changed: [(String, Data?)], after error: any Error) -> StorageFailure {
        state.withLock { state in
            for (key, _) in changed { state.dirtyKeys.insert(key) }
        }
        return StorageFailure(operation: .save, path: fileURL.path, underlying: error)
    }

    /// Puts `data` where the damaged file is, and the damaged file aside.
    ///
    /// The new file is written first, beside it, and the damaged one moved
    /// only once that has succeeded. Moved first, a write that then failed (a
    /// full disk, which a rename does not need) left no file at all, and the
    /// next flush, finding none, wrote only the keys that had changed since.
    /// Now a failure leaves the damaged file where it was, to be found damaged
    /// again and replaced whole by the next flush.
    private func replaceDamagedFile(with data: Data) throws {
        let replacement = URL(fileURLWithPath: fileURL.path + ".replacement")
        do {
            try writeFile(data, replacement)
        } catch {
            try? FileManager.default.removeItem(at: replacement)
            throw error
        }
        let aside: URL
        do {
            aside = try setDamagedFileAside()
        } catch {
            try? FileManager.default.removeItem(at: replacement)
            throw error
        }
        do {
            try FileManager.default.moveItem(at: replacement, to: fileURL)
        } catch {
            // Back where it was, for the next flush to find it damaged still.
            try? FileManager.default.moveItem(at: aside, to: fileURL)
            try? FileManager.default.removeItem(at: replacement)
            throw error
        }
    }

    /// What a flush finds where the file should be.
    private enum FileOnDisk {
        /// Nothing, or a file with nothing in it: there is nothing to keep.
        case none
        /// The settings it holds, every value as it is.
        case settings([String: Any])
        /// A file that was read, and is not a JSON object.
        case damaged
        /// A file that could not be read, and why. What it holds is unknown.
        case unreadable(any Error)
    }

    private func fileOnDisk() -> FileOnDisk {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .none }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            return .unreadable(error)
        }
        if data.isEmpty { return .none }
        guard let onDisk = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .damaged }
        return .settings(onDisk)
    }

    /// Moves the file aside, to its name with `.damaged` after it, or with a
    /// number after that where an earlier one is there: never over one, so
    /// that what a person can still mend is never lost.
    ///
    /// - Returns: Where it now is.
    private func setDamagedFileAside() throws -> URL {
        var aside = URL(fileURLWithPath: fileURL.path + ".damaged")
        var number = 2
        while FileManager.default.fileExists(atPath: aside.path) {
            aside = URL(fileURLWithPath: fileURL.path + ".damaged-\(number)")
            number += 1
        }
        try FileManager.default.moveItem(at: fileURL, to: aside)
        return aside
    }
}
