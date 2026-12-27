//  🖥️ TUI — A Terminal UI framework for Swift
//  SharedAnimations.swift
//
//  The decoded frames of animated files, shared by every view playing one:
//  one decode, and one set of frames in memory, however many views show it.
//  The image cache's (`URLImageCache.animations`), so it travels with the
//  cache through the environment, as the cache does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

/// One animated file's frames, decoded once and held by every view playing
/// them: compared by being this object, as a frame is by its decode.
package final class SharedAnimation: Sendable {
    private let state: Mutex<AnimatedImage>
    /// The power-of-two reduction these frames were decoded at (1 for full size).
    package let reduction: Int

    /// The current snapshot of decoded frames (progressively updated while
    /// streaming, immutable once ``isComplete`` is `true`).
    package var animation: AnimatedImage {
        state.withLock { $0 }
    }

    /// Whether every frame of the animation has finished decoding.
    package var isComplete: Bool {
        state.withLock { $0.isComplete }
    }

    package init(_ animation: AnimatedImage, reduction: Int = 1) {
        self.state = Mutex(animation)
        self.reduction = reduction
    }

    /// Publishes a newer snapshot of frames for this shared animation.
    package func update(_ animation: AnimatedImage) {
        state.withLock { $0 = animation }
    }
}

// Found in bug hunt H-96 (IMAGE-10).
/// The frames of the animated files views are playing, by file, pixel limit
/// and reduction, held weakly: a file's frames last as long as a view plays
/// them and no longer, as each view's own did, so sharing them costs nothing in
/// memory. Twelve rows of a list showing one spinner decoded it twelve times
/// and held twelve copies of its frames, up to
/// ``AnimatedImageDecoder/byteBudget`` each.
///
/// A view arriving while the file decodes waits on that decode
/// (``JoinedLoads``) and receives progressive frame snapshots via `onProgress`;
/// one arriving after takes the frames another holds — including a larger
/// (smaller reduction) copy already held for the same file and pixel limit, so
/// two views at different sizes share one decode where the larger is already in
/// memory. Frames never change once decoded, so one view's playback cannot
/// disturb another's: what each has made of them (its clock, its conversions,
/// what it sent the terminal) stays its own.
///
/// Not counted against the cache's ``URLImageCache/byteLimit``: what views
/// hold, and nothing more, as before they were shared.
package final class SharedAnimations: Sendable {
    /// A file's frames under one pixel limit and box reduction.
    private struct Key: Hashable, Sendable {
        let file: String
        let maxPixelCount: Int?
        let reduction: Int
    }

    private struct Held: Sendable {
        weak let animation: SharedAnimation?
    }

    private struct StreamingEntry: Sendable {
        var latest: SharedAnimation?
        var listeners: [UUID: @Sendable (SharedAnimation) -> Void] = [:]
    }

    private let held = Mutex<[Key: Held]>([:])
    private let streaming = Mutex<[Key: StreamingEntry]>([:])
    private let decodes = JoinedLoads<Key, SharedAnimation?>()
    private let decodeStreaming:
        @Sendable (String, Int?, Int, (@Sendable (AnimatedImage) -> Void)?) async -> SharedAnimation?
    private let didLand: (@Sendable () -> Void)?

    package init(
        didLand: (@Sendable () -> Void)? = nil
    ) {
        self.decodeStreaming = { path, limit, reduction, onProgress in
            AnimatedImageDecoder.decodeStreaming(
                atPath: path, maxPixelCount: limit, reduction: reduction, onProgress: onProgress
            ).map { SharedAnimation($0, reduction: reduction) }
        }
        self.didLand = didLand
    }

    package init(
        decode: @escaping @Sendable (String, Int?, Int) async -> SharedAnimation?,
        didLand: (@Sendable () -> Void)? = nil
    ) {
        self.decodeStreaming = { path, limit, reduction, _ in
            await decode(path, limit, reduction)
        }
        self.didLand = didLand
    }

    package init(
        decodeStreaming:
            @escaping @Sendable (String, Int?, Int, (@Sendable (AnimatedImage) -> Void)?) async -> SharedAnimation?,
        didLand: (@Sendable () -> Void)? = nil
    ) {
        self.decodeStreaming = decodeStreaming
        self.didLand = didLand
    }

    /// How many times a file's frames have been decoded through this table.
    package var decodeCount: Int {
        decodes.started
    }

    /// The frames of the animated file at `path`, decoded under
    /// `maxPixelCount` and `reduction`, or `nil` if it holds none a decoder
    /// here can play (``AnimatedImageDecoder/decode(atPath:maxPixelCount:reduction:)``):
    /// another view's where one holds them (including a larger copy already
    /// held), or decoded once for every view that asks while it runs.
    ///
    /// When `onProgress` is supplied and the file is not already complete in
    /// the table, it is invoked with the shared ``SharedAnimation`` as frames
    /// land so playback can start before the last frame finishes decoding.
    ///
    /// A file edited since is another file: it is keyed as its still picture
    /// is, by path, size and modification time.
    ///
    /// - Throws: `CancellationError` if the calling task was cancelled while
    ///   it waited; the decode stops only when every view waiting on it has.
    package func animation(
        atPath path: String, maxPixelCount: Int?, reduction: Int = 1,
        onProgress: (@Sendable (SharedAnimation) -> Void)? = nil
    ) async throws -> SharedAnimation? {
        let clamped = min(max(1, reduction), PlatformImageLoader.maximumReduction)
        guard let file = PlatformImageLoader.cacheKey(forFile: path) else {
            return await runUnkeyedDecode(path: path, maxPixelCount: maxPixelCount, reduction: clamped, onProgress: onProgress)
        }
        let key = Key(file: file, maxPixelCount: maxPixelCount, reduction: clamped)
        let listenerID = registerListener(onProgress, for: key)
        defer { unregisterListener(listenerID, for: key) }

        return try await decodes.value(
            for: key,
            held: {
                held.withLock { table -> SharedAnimation?? in
                    if let exact = table[key]?.animation { return Optional(exact) }
                    // Share an already-held larger copy (smaller reduction)
                    // rather than decoding a second, smaller copy alongside it.
                    var best: (reduction: Int, animation: SharedAnimation)?
                    for (entryKey, entry) in table where
                        entryKey.file == file && entryKey.maxPixelCount == maxPixelCount
                            && entryKey.reduction <= clamped
                    {
                        guard let live = entry.animation else { continue }
                        if best.map({ entryKey.reduction > $0.reduction }) ?? true {
                            best = (entryKey.reduction, live)
                        }
                    }
                    return best.map { Optional($0.animation) }
                }
            },
            land: { [self] decoded in
                defer { didLand?() }
                guard let decoded else { return nil }
                return held.withLock { table in
                    // Let go of what no view holds any more, so the table holds
                    // nothing the views do not.
                    table = table.filter { $0.value.animation != nil }
                    // A later decode may already have landed and been handed to
                    // a live caller while this abandoned decode was finishing;
                    // keep the live instance instead of overwriting it with one
                    // that has no strong owner.
                    if let existing = table[key]?.animation {
                        return existing
                    }
                    table[key] = Held(animation: decoded)
                    return decoded
                }
            },
            load: { [self] in
                let inFlight = Mutex<SharedAnimation?>(nil)
                defer { clearStreamingLatest(for: key) }
                let completed = await decodeStreaming(path, maxPixelCount, clamped) { [self] partial in
                    let shared: SharedAnimation = inFlight.withLock { current in
                        if let current {
                            current.update(partial)
                            return current
                        }
                        let created = SharedAnimation(partial, reduction: clamped)
                        current = created
                        return created
                    }
                    self.publishStreaming(shared, for: key)
                }
                guard let completed else { return nil }
                return inFlight.withLock { current in
                    if let current {
                        current.update(completed.animation)
                        return current
                    }
                    return completed
                }
            })
    }

    private func runUnkeyedDecode(
        path: String, maxPixelCount: Int?, reduction: Int,
        onProgress: (@Sendable (SharedAnimation) -> Void)?
    ) async -> SharedAnimation? {
        let inFlight = Mutex<SharedAnimation?>(nil)
        let completed = await decodeStreaming(path, maxPixelCount, reduction) { partial in
            guard let onProgress else { return }
            let shared: SharedAnimation = inFlight.withLock { current in
                if let current {
                    current.update(partial)
                    return current
                }
                let created = SharedAnimation(partial, reduction: reduction)
                current = created
                return created
            }
            onProgress(shared)
        }
        guard let completed else { return nil }
        return inFlight.withLock { current in
            if let current {
                current.update(completed.animation)
                return current
            }
            return completed
        }
    }

    private func registerListener(
        _ onProgress: (@Sendable (SharedAnimation) -> Void)?, for key: Key
    ) -> UUID? {
        guard let onProgress else { return nil }
        let id = UUID()
        let latest = streaming.withLock { table -> SharedAnimation? in
            table[key, default: StreamingEntry()].listeners[id] = onProgress
            return table[key]?.latest
        }
        if let latest { onProgress(latest) }
        return id
    }

    private func unregisterListener(_ id: UUID?, for key: Key) {
        guard let id else { return }
        streaming.withLock { table in
            table[key]?.listeners.removeValue(forKey: id)
            if let entry = table[key], entry.latest == nil, entry.listeners.isEmpty {
                table.removeValue(forKey: key)
            }
        }
    }

    private func publishStreaming(_ shared: SharedAnimation, for key: Key) {
        let listeners = streaming.withLock { table -> [@Sendable (SharedAnimation) -> Void] in
            table[key, default: StreamingEntry()].latest = shared
            return Array(table[key]?.listeners.values ?? [:].values)
        }
        for listener in listeners { listener(shared) }
    }

    private func clearStreamingLatest(for key: Key) {
        streaming.withLock { table in
            table[key]?.latest = nil
            if let entry = table[key], entry.listeners.isEmpty {
                table.removeValue(forKey: key)
            }
        }
    }
}
