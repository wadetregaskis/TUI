//  🖥️ TUI — A Terminal UI framework for Swift
//  JSONFileStorageTableTests.swift
//
//  The table every `JSONFileStorage` over one file shares its backing
//  through, and every `UserDefaultsStorage` over one suite's file on Linux,
//  WebAssembly and Windows. That arm is not compiled on Apple platforms, so
//  most of these test the table itself, on a table of their own: it is the
//  whole of what the arm adds (bug hunt FENV-2, H-41). The last few test
//  `JSONFileStorage`'s own, the process's (JSON-STORE-SHARE, 2026-12-12).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Synchronization
import Testing
import TUITestSupport

@testable import TUIFoundation

@Suite("One backing for each file, shared while a store over it lives")
struct JSONFileStorageTableTests {

    /// A folder of the test's own, removed afterwards.
    private static func withDirectory(_ body: (URL) throws -> Void) rethrows {
        let directory = TestFiles.folder
            .appendingPathComponent("tui.tests.\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    @Test("Two stores over one file see each other's writes at once")
    func oneFileOneBacking() {
        Self.withDirectory { directory in
            let table = JSONFileStorageTable()
            let file = directory.appendingPathComponent("UserDefaults-prefs.json")
            let first = table.store(at: file)
            // Another spelling of the same path is the same file.
            let second = table.store(at: directory.appendingPathComponent("./x/../UserDefaults-prefs.json"))
            defer { first.synchronize() }

            #expect(first === second, "two stores over one file had a backing each")
            first.setValue("dark", forKey: "theme")
            #expect(second.value(forKey: "theme") == Optional("dark"), "a write was not read through the other store")
            #expect(
                first.entry(forKey: "theme", as: String.self).key
                    === second.entry(forKey: "theme", as: String.self).key,
                "the two stores' readers wait on different keys, so one's write would not redraw the other's")
        }
    }

    @Test("A backing goes with the last store over it, and the next one reads what it saved")
    func freedWithItsLastStore() {
        Self.withDirectory { directory in
            let table = JSONFileStorageTable()
            let file = directory.appendingPathComponent("UserDefaults-prefs.json")
            weak var backing: JSONFileBacking?
            // In a function of its own, so both stores are let go at its end
            // rather than at their last use.
            func useAndLetGo() {
                let first = table.store(at: file)
                let second = table.store(at: file)
                backing = first
                second.setValue(3, forKey: "count")
                #expect(first.value(forKey: "count") == Optional(3))
                // Past the queued save, which holds the backing while it runs.
                first.synchronize()
            }
            useAndLetGo()
            #expect(backing == nil, "the table kept the backing alive after its last store went")

            let next = table.store(at: file)
            defer { next.synchronize() }
            #expect(next.value(forKey: "count") == Optional(3), "the freed backing's write was lost")
        }
    }

    @Test("Two files keep a backing each, even of one name")
    func twoFilesStaySeparate() {
        Self.withDirectory { directory in
            let table = JSONFileStorageTable()
            let elsewhere = directory.appendingPathComponent("elsewhere", isDirectory: true)
            try? FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            let here = table.store(at: directory.appendingPathComponent("UserDefaults.json"))
            let there = table.store(at: elsewhere.appendingPathComponent("UserDefaults.json"))
            let other = table.store(at: directory.appendingPathComponent("UserDefaults-other.json"))
            defer { [here, there, other].forEach { $0.synchronize() } }

            #expect(here !== there, "two folders' files of one name shared a backing")
            #expect(here !== other, "two suites' files shared a backing")
            here.setValue(1, forKey: "count")
            #expect(there.value(forKey: "count") == Int?.none)
            #expect(other.value(forKey: "count") == Int?.none)
        }
    }

    @Test("An entry whose backing has gone is dropped when another is added")
    func goneEntriesAreDropped() {
        Self.withDirectory { directory in
            let table = JSONFileStorageTable()
            func useAndLetGo(_ name: String) {
                _ = table.store(at: directory.appendingPathComponent(name))
            }
            useAndLetGo("UserDefaults-a.json")
            useAndLetGo("UserDefaults-b.json")
            useAndLetGo("UserDefaults-c.json")
            let kept = table.store(at: directory.appendingPathComponent("UserDefaults-d.json"))
            withExtendedLifetime(kept) {
                #expect(table.entryCount == 1, "entries for files no store is over were kept")
            }
        }
    }

    // MARK: - JSONFileStorage's own

    #if !canImport(WASILibc)  // A queue to hold, which wasip1 does not have.
        /// tuitop's redraw bug (G5): a store made in a view's body each frame.
        /// A write went through one frame's store and was saved in the
        /// background; the next frame's store loaded the file before the save
        /// landed, read the old value, and never heard the write. The first
        /// store's queue is held here, so no save has run.
        @Test("A store made after a write over the same file reads it at once, before it is saved")
        func freshStoreReadsAnUnsavedWrite() {
            Self.withDirectory { directory in
                let file = directory.appendingPathComponent("settings.json")
                let queue = DispatchQueue(label: "JSONFileStorageTableTests.held")
                queue.suspend()
                let first = JSONFileStorage(fileURL: file, saveQueue: queue)
                first.setValue("dark", forKey: "theme")

                let next = JSONFileStorage(fileURL: file)
                #expect(next.value(forKey: "theme") == Optional("dark"), "the next frame's store read the file, not the write")

                // Saved before the folder goes, so no failed save is reported.
                queue.resume()
                first.synchronize()
            }
        }
    #endif

    @Test("A view that read a key through one store hears a write through another over the same file")
    func readersHearAnotherStoresWrites() {
        Self.withDirectory { directory in
            let file = directory.appendingPathComponent("settings.json")
            let reader = JSONFileStorage(fileURL: file)
            final class Heard: @unchecked Sendable { var times = 0 }
            let heard = Heard()
            withObservationTracking {
                let _: String? = reader.value(forKey: "theme")
            } onChange: {
                heard.times += 1
            }

            let writer = JSONFileStorage(fileURL: file)
            writer.setValue("dark", forKey: "theme")
            writer.synchronize()
            #expect(heard.times == 1, "the reader's view was not told of the write")
            #expect(reader.value(forKey: "theme") == Optional("dark"))
        }
    }

    @Test("Stores over two files keep a backing each")
    func storesOverTwoFilesStaySeparate() {
        Self.withDirectory { directory in
            let one = JSONFileStorage(fileURL: directory.appendingPathComponent("one.json"))
            let other = JSONFileStorage(fileURL: directory.appendingPathComponent("other.json"))
            defer { [one, other].forEach { $0.synchronize() } }

            #expect(one.backing !== other.backing, "two files shared a backing")
            one.setValue(1, forKey: "count")
            #expect(other.value(forKey: "count") == Int?.none, "a write to one file was read from another")
        }
    }

    @Test("A store's backing goes with the last store over its file")
    func storesBackingFreedWithTheLast() {
        Self.withDirectory { directory in
            let file = directory.appendingPathComponent("settings.json")
            weak var backing: JSONFileBacking?
            // In a function of its own, so both stores are let go at its end
            // rather than at their last use.
            func useAndLetGo() {
                let first = JSONFileStorage(fileURL: file)
                let second = JSONFileStorage(fileURL: file)
                backing = first.backing
                #expect(first.backing === second.backing, "two stores over one file had a backing each")
                second.setValue(3, forKey: "count")
                // Past the queued save, which holds the backing while it runs.
                first.synchronize()
            }
            useAndLetGo()
            #expect(backing == nil, "the process's table kept the backing alive after its last store went")

            let next = JSONFileStorage(fileURL: file)
            defer { next.synchronize() }
            #expect(next.value(forKey: "count") == Optional(3), "the freed backing's write was lost")
        }
    }

    #if !os(Windows) && !canImport(WASILibc)
        @Test("A save waits for another copy's that a busy disk holds up")
        func saveWaitsForASlowOne() throws {
            let folder = TestFiles.folder.appendingPathComponent("tui-slow-save-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("settings.json")
            // Another copy, in the middle of its save.
            let other = unsafe open(folder.path, O_RDONLY)
            #expect(flock(other, LOCK_EX | LOCK_NB) == 0)

            let saved = DispatchSemaphore(value: 0)
            // A thread of its own: a busy run's tests can hold all of the
            // global queue's.
            Thread.detachNewThread {
                let store = JSONFileStorage(fileURL: file, table: JSONFileStorageTable())
                store.setValue(1, forKey: "ours")
                store.synchronize()
                saved.signal()
            }
            #expect(saved.wait(timeout: .now() + 1) == .timedOut, "it saved over the other's")
            let theirs = ["theirs": Data("2".utf8).base64EncodedString()]
            try JSONSerialization.data(withJSONObject: theirs).write(to: file)
            close(other)
            #expect(saved.wait(timeout: .now() + 600) == .success)

            let reader = JSONFileStorage(fileURL: file, table: JSONFileStorageTable())
            #expect(reader.value(forKey: "ours") == Optional(1))
            #expect(reader.value(forKey: "theirs") == Optional(2))
        }

    #endif

    // Apple platforms' alone: Linux gives a lock to whoever asks first once it is
    // let go, which is most often the copy that had it (12 to 45 saves in a row on
    // CI, 2026-12-23), so a save there has only `InterprocessLock`'s patience.
    #if canImport(Darwin)
        @Test("A copy that saves over and over does not keep another waiting")
        func saveGetsInBetweenAnothers() throws {
            let folder = TestFiles.folder.appendingPathComponent("tui-turns-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            // Another copy, with the lock again as soon as it has let it go.
            let theirSaves = Mutex(0)
            let isDone = Mutex(false)
            let (started, ended) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
            let theirs = folder.appendingPathComponent("theirs.json")
            let settings = Data(count: 1 << 22)
            Thread.detachNewThread {
                while !isDone.withLock({ $0 }) {
                    let other = unsafe open(folder.path, O_RDONLY)
                    while flock(other, LOCK_EX) != 0, errno == EINTR {}
                    let saves = theirSaves.withLock { saves in
                        saves += 1
                        return saves
                    }
                    if saves == 3 { started.signal() }
                    try? settings.write(to: theirs, options: .atomic)
                    close(other)
                }
                ended.signal()
            }
            started.wait()

            let store = JSONFileStorage(
                fileURL: folder.appendingPathComponent("settings.json"), table: JSONFileStorageTable())
            var waited = 0
            for index in 0..<20 {
                store.setValue(index, forKey: "ours")
                let before = theirSaves.withLock { $0 }
                store.synchronize()
                waited += theirSaves.withLock { $0 } - before
            }
            isDone.withLock { $0 = true }
            ended.wait()
            // Counted in saves, not time, which is the machine's.
            #expect(waited <= 80, "20 saves waited for \(waited) of the other's")
        }
    #endif

    /// Two tables stand for two processes: neither knows of the other's stores.
    @Test("Two copies of an app that save at once keep both their settings")
    func copiesSavingAtOnce() async throws {
        let folder = TestFiles.folder.appendingPathComponent("tui-copies-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        await withTaskGroup(of: Void.self) { group in
            for copy in ["a", "b"] {
                group.addTask {
                    let store = JSONFileStorage(fileURL: file, table: JSONFileStorageTable())
                    for index in 0..<100 {
                        store.setValue(index, forKey: "\(copy)\(index)")
                        store.synchronize()
                    }
                }
            }
        }
        let reader = JSONFileStorage(fileURL: file, table: JSONFileStorageTable())
        let missing = ["a", "b"].flatMap { copy in (0..<100).map { "\(copy)\($0)" } }
            .filter { reader.value(forKey: $0) as Int? == nil }
        #expect(missing.isEmpty, "\(missing.count) of 200 were lost")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
    }
}
