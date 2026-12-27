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

import Synchronization

/// One animated file's frames, decoded once and held by every view playing
/// them: compared by being this object, as a frame is by its decode.
package final class SharedAnimation: Sendable {
    package let animation: AnimatedImage
    /// The power-of-two reduction these frames were decoded at (1 for full size).
    package let reduction: Int

    package init(_ animation: AnimatedImage, reduction: Int = 1) {
        self.animation = animation
        self.reduction = reduction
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
/// (``JoinedLoads``); one arriving after takes the frames another holds —
/// including a larger (smaller reduction) copy already held for the same file
/// and pixel limit, so two views at different sizes share one decode where the
/// larger is already in memory. Frames never change once decoded, so one view's
/// playback cannot disturb another's: what each has made of them (its clock,
/// its conversions, what it sent the terminal) stays its own.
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

    private let held = Mutex<[Key: Held]>([:])
    private let decodes = JoinedLoads<Key, SharedAnimation?>()
    private let decode: @Sendable (String, Int?, Int) async -> SharedAnimation?
    private let didLand: (@Sendable () -> Void)?

    package init(
        decode: @escaping @Sendable (String, Int?, Int) async -> SharedAnimation? = { path, limit, reduction in
            AnimatedImageDecoder.decode(atPath: path, maxPixelCount: limit, reduction: reduction).map {
                SharedAnimation($0, reduction: reduction)
            }
        },
        didLand: (@Sendable () -> Void)? = nil
    ) {
        self.decode = decode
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
    /// A file edited since is another file: it is keyed as its still picture
    /// is, by path, size and modification time.
    ///
    /// - Throws: `CancellationError` if the calling task was cancelled while
    ///   it waited; the decode stops only when every view waiting on it has.
    package func animation(
        atPath path: String, maxPixelCount: Int?, reduction: Int = 1
    ) async throws -> SharedAnimation? {
        let clamped = min(max(1, reduction), PlatformImageLoader.maximumReduction)
        guard let file = PlatformImageLoader.cacheKey(forFile: path) else {
            return await decode(path, maxPixelCount, clamped)
        }
        let key = Key(file: file, maxPixelCount: maxPixelCount, reduction: clamped)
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
            load: { [decode] in await decode(path, maxPixelCount, clamped) })
    }
}
