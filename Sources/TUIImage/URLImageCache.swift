//  🖥️ TUI — A Terminal UI framework for Swift
//  URLImageCache.swift
//
//  Bounded LRU cache of decoded pictures and downloaded encoded bytes, shared
//  through the environment.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

// MARK: - URL Image Cache

/// A cache of the images downloaded from URLs and read from files, decoded,
/// bounded in bytes. A file's picture is kept under its path, size and
/// modification time, so an edited file is read again.
///
/// Not process-wide: each app has its own, which `Image` and `AsyncImage`
/// find through the environment, and `.urlImageCache(_:)` gives a subtree a
/// different one — a test's own, say, which nothing else can see. Outside an
/// app nothing is cached. (CLAUDE.md, No Singletons: a cache holding what an
/// app sees travels through the environment.)
///
/// Bounded by the bytes its images take, four a pixel: past ``byteLimit`` the
/// least recently used go first. A single image larger than the limit is not
/// kept at all. Thread-safe through an internal lock: a load decodes off the
/// main actor.
///
/// It is also where a loaded picture's pixels live. A view keeps the key and
/// which decode it drew (a few words), holds the pixels only while it is
/// drawn, and reads them back from here when it is drawn again — so a list
/// that keeps every row's state for as long as it lives, as SwiftUI's do,
/// holds at most this cache's bytes of pictures rather than every row's ever
/// drawn. A picture this cache let go of loads again when its view is next
/// drawn: a small file on that frame, a larger one or a URL in a task, the
/// view showing what it last drew meanwhile where it drew glyphs. A picture
/// with no cache to go to — made from pixels in memory, larger than the
/// limit, or drawn outside an app — stays with its view.
public final class URLImageCache: Sendable {
    // Each entry is filed with the decode it is (`ImageDecodeID`): a new one
    // for every image set, so a key whose picture was evicted and decoded
    // again is a different decode, though its name is the same.
    /// The bytes the cache keeps at most, by default: 64 MiB, about eleven
    /// full-HD pictures. The app's own cache keeps this many unless the
    /// environment variable `TUI_IMAGE_CACHE_SIZE` names another size.
    public static let defaultByteLimit = 64 << 20

    /// The bytes the app's own cache keeps at most: what the environment
    /// variable `TUI_IMAGE_CACHE_SIZE` says, if it names a size, otherwise
    /// ``defaultByteLimit``. A size is a whole number of bytes, or of KiB,
    /// MiB or GiB with a suffix: `K`, `M` or `G`, alone or followed by `B` or
    /// `iB`, in either case (`256M`, `1 GiB`). `0` keeps nothing. Anything
    /// else is ignored, as the other `TUI_` variables ignore what they do not
    /// understand.
    ///
    /// Only the app's own cache reads it: a cache an app makes for itself
    /// keeps the limit it was made with.
    package static let appByteLimit: Int =
        byteLimit(named: ProcessInfo.processInfo.environment["TUI_IMAGE_CACHE_SIZE"]) ?? defaultByteLimit

    /// The bytes `text` names, as `TUI_IMAGE_CACHE_SIZE` spells them, or `nil`
    /// if it names none. A size too large for an `Int` is `Int.max`: no bound.
    package static func byteLimit(named text: String?) -> Int? {
        guard let text = text?.lowercased() else { return nil }
        var number = Substring(text.trimmingCharacters(in: .whitespaces))
        var shift = 0
        for (place, letter) in ["k", "m", "g"].enumerated() {
            guard let unit = [letter + "ib", letter + "b", letter].first(where: number.hasSuffix) else { continue }
            number = number.dropLast(unit.count)
            shift = 10 * (place + 1)
            break
        }
        number = Substring(number.trimmingCharacters(in: .whitespaces))
        guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isWholeNumber }) else { return nil }
        // Digits too many for an `Int` name more than any bound could.
        guard let count = Int(number), count <= Int.max >> shift else { return Int.max }
        return count << shift
    }

    /// The bytes the cache keeps at most.
    public let byteLimit: Int

    private struct State {
        var entries: [String: (image: RGBAImage, lastUse: UInt64, decode: ImageDecodeID)] = [:]
        /// Downloaded encoded bytes kept so a URL picture can be re-decoded at
        /// a finer reduction when its box grows without hitting the network
        /// again. Counted against `byteLimit` and evicted by the same LRU clock.
        var encoded: [String: (data: Data, lastUse: UInt64)] = [:]
        var bytes = 0
        var clock: UInt64 = 0
    }

    private let state = Mutex(State())

    /// Creates an empty cache that keeps at most `byteLimit` bytes of images.
    public init(byteLimit: Int = URLImageCache.defaultByteLimit) {
        self.byteLimit = max(0, byteLimit)
    }

    /// The bytes the cached images take now.
    public var byteCount: Int {
        state.withLock { $0.bytes }
    }

    // Not public. The cache's keys are TUI's own and change with how pictures are stored. Could be public, as a
    // way to put a picture in ahead of time, if an app needs to warm the cache.
    /// Returns a cached image for the given URL string, or nil.
    package func get(_ urlString: String) -> RGBAImage? {
        entry(urlString)?.image
    }

    /// The image cached for `key` and which decode it is
    /// (``ImageDecodeID``), or `nil`: what a view that keeps only the key and
    /// the decode — not the pixels — reads its pixels back from while it
    /// draws. Counts as a use, as ``get(_:)`` does.
    package func entry(_ key: String) -> (image: RGBAImage, decode: ImageDecodeID)? {
        state.withLock { state in
            guard let entry = state.entries[key] else { return nil }
            state.clock &+= 1
            state.entries[key] = (entry.image, state.clock, entry.decode)
            return (entry.image, entry.decode)
        }
    }

    /// Stores an image in the cache for the given URL string, letting the
    /// least recently used go until it fits.
    package func set(_ urlString: String, image: RGBAImage) {
        _ = file(urlString, image: image, adopting: false)
    }

    /// Files `image` under `key`, letting the least recently used go until it
    /// fits, and returns the picture filed there: `image`, or with `adopting`
    /// the one already there, if there is one, which counts as a use.
    private func file(_ key: String, image: RGBAImage, adopting: Bool) -> RGBAImage {
        let cost = Self.cost(of: image)
        return state.withLock { state in
            if adopting, let held = state.entries[key] {
                state.clock &+= 1
                state.entries[key] = (held.image, state.clock, held.decode)
                return held.image
            }
            if let old = state.entries.removeValue(forKey: key) { state.bytes -= Self.cost(of: old.image) }
            guard cost <= byteLimit else { return image }
            evictLRU(toFit: cost, in: &state)
            state.clock &+= 1
            state.entries[key] = (image, state.clock, ImageDecodeID())
            state.bytes += cost
            return image
        }
    }

    /// Evicts the least recently used entry (decoded pixels or encoded bytes)
    /// until `cost` bytes fit within `byteLimit`.
    private func evictLRU(toFit cost: Int, in state: inout State) {
        while state.bytes + cost > byteLimit {
            let oldestImage = state.entries.min { $0.value.lastUse < $1.value.lastUse }
            let oldestEncoded = state.encoded.min { $0.value.lastUse < $1.value.lastUse }
            switch (oldestImage, oldestEncoded) {
            case (let img?, let enc?):
                if img.value.lastUse <= enc.value.lastUse {
                    state.entries.removeValue(forKey: img.key)
                    state.bytes -= Self.cost(of: img.value.image)
                } else {
                    state.encoded.removeValue(forKey: enc.key)
                    state.bytes -= enc.value.data.count
                }
            case (let img?, nil):
                state.entries.removeValue(forKey: img.key)
                state.bytes -= Self.cost(of: img.value.image)
            case (nil, let enc?):
                state.encoded.removeValue(forKey: enc.key)
                state.bytes -= enc.value.data.count
            case (nil, nil):
                return
            }
        }
    }

    /// Returns cached encoded bytes for `key`, counting as a use, or `nil`.
    package func encodedData(_ key: String) -> Data? {
        state.withLock { state in
            guard let entry = state.encoded[key] else { return nil }
            state.clock &+= 1
            state.encoded[key] = (entry.data, state.clock)
            return entry.data
        }
    }

    /// Files encoded `data` under `key` against the same `byteLimit` as decoded
    /// images, adopting any bytes already held there.
    package func keepEncoded(_ key: String, data: Data) -> Data {
        let cost = data.count
        return state.withLock { state in
            if let held = state.encoded[key] {
                state.clock &+= 1
                state.encoded[key] = (held.data, state.clock)
                return held.data
            }
            guard cost <= byteLimit else { return data }
            evictLRU(toFit: cost, in: &state)
            state.clock &+= 1
            state.encoded[key] = (data, state.clock)
            state.bytes += cost
            return data
        }
    }

    /// What an image costs the cache: four bytes a pixel.
    private static func cost(of image: RGBAImage) -> Int {
        image.width * image.height * 4
    }

    // MARK: Joined Loads

    /// A load of one key under one pixel limit: loads of a key under
    /// different limits are not joined, as a load past one limit is refused
    /// where it is within another.
    struct LoadKey: Hashable, Sendable {
        let key: String
        let maxPixelCount: Int?
    }

    /// The loads under way, which a caller asking for the same key joins.
    private let loads = JoinedLoads<LoadKey, RGBAImage>()

    /// Raw URL downloads under way, joined by address so views asking for
    /// different reductions of one URL fetch it once.
    private let downloads = JoinedLoads<String, Data>()

    /// Encoded bytes for `urlString`: cached if still held, or fetched once
    /// across concurrent callers and kept in this cache.
    package func joinedDownload(
        _ urlString: String, download: @escaping @Sendable () async throws -> Data
    ) async throws -> Data {
        try await downloads.value(
            for: urlString, held: { encodedData(urlString) },
            land: { [self] data in keepEncoded(urlString, data: data) }, load: download)
    }

    /// The frames of the animated files views play through this cache, shared
    /// by every view playing one file.
    package let animations = SharedAnimations()

    /// The picture for `key`: the one this cache holds, or the one `load`
    /// comes back with, filed here — `load` run once for every caller that
    /// asks for `key` under `maxPixelCount` while it runs (``JoinedLoads``).
    ///
    /// A caller cancelled while it waits throws `CancellationError` at once,
    /// and the load goes on for the others; it is cancelled itself only when
    /// every caller waiting on it has gone.
    ///
    /// What it hands back is not checked against `maxPixelCount`: a held
    /// picture another caller loaded under another limit is the caller's to
    /// check.
    package func joinedLoad(
        _ key: String, maxPixelCount: Int?, load: @escaping @Sendable () async throws -> RGBAImage
    ) async throws -> RGBAImage {
        try await loads.value(
            for: LoadKey(key: key, maxPixelCount: maxPixelCount), held: { entry(key)?.image },
            land: { [self] image in keep(key, image: image) }, load: load)
    }

    /// How many callers wait on a load or download of `key` under way, under any limit.
    package func loadersWaiting(on key: String) -> Int {
        let prefix = key + "#1/"
        return max(
            downloads.waiting { $0 == key },
            loads.waiting { $0.key == key || $0.key.hasPrefix(prefix) })
    }

    /// Files `image` under `key`, unless the cache holds a picture there
    /// already, and returns the picture it holds: `image`, the one already
    /// there, or — where it is too large to keep — `image` again.
    ///
    /// A load that lands where another's has landed first takes that one's
    /// decode, so every view of the picture draws one buffer, and the terminal
    /// is sent one picture. Filed over it, as ``set(_:image:)`` files, each
    /// view held a decode of its own, which the cache accounted for one of.
    package func keep(_ key: String, image: RGBAImage) -> RGBAImage {
        file(key, image: image, adopting: true)
    }
}
