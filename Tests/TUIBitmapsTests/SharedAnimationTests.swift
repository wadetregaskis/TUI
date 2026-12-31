//  🖥️ TUI — A Terminal UI framework for Swift
//  SharedAnimationTests.swift
//
//  Views playing one animated file share its frames: one decode, one set of
//  frames in memory. Each view decoded the file for itself and held its own
//  frames, up to 64 MiB of them (hunt H-96, IMAGE-10).
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUIImage
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Views of one animated file share its frames")
struct SharedAnimationTests {
    /// Three frames, black, white and black, looping.
    private func spinner() throws -> String {
        try GIFFixture(
            frames: [.init(grey: 0, delay: 10), .init(grey: 127, delay: 20), .init(grey: 0, delay: 10)], repeats: 0
        ).write()
    }

    @Test("Three views of one animated file decode it once")
    func threeViewsOneDecode() async throws {
        let path = try spinner()
        let cache = URLImageCache()
        let app = HeadlessApp(
            PageApp {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in Image(.file(path)).frame(width: 8, height: 2) }
                }
                .urlImageCache(cache)
            }, width: 20, height: 10)
        await settle(until: {
            app.frame(atNanos: 0)
            return app.nextWake(after: 0) != nil
        })
        // Every view's decode, which waits on the first or takes what it landed.
        for _ in 0..<6 {
            app.frame(atNanos: 0)
            await finishStartedTasks(of: app.lifecycle)
        }
        #expect(app.nextWake(after: 0) != nil, "they play")
        #expect(cache.animations.decodeCount == 1, "one decode for three views")
    }

    @Test("Callers asking for one file's frames get one set, until none holds them")
    func framesSharedWhileHeld() async throws {
        let path = try spinner()
        let animations = SharedAnimations()
        // In a function of its own, so that every hold on the frames has gone
        // when it returns.
        func share() async throws {
            async let first = animations.animation(atPath: path, maxPixelCount: nil)
            async let second = animations.animation(atPath: path, maxPixelCount: nil)
            let (one, other) = try await (first, second)
            let shared = try #require(one)
            #expect(other === shared, "both callers have the one decode's frames")
            let later = try await animations.animation(atPath: path, maxPixelCount: nil)
            #expect(later === shared, "a caller after it landed takes the frames still held")
            #expect(shared.animation.frames.count == 3)
        }
        try await share()
        #expect(animations.decodeCount == 1)

        // Nobody holds them, and the table does not either: they are decoded again.
        let again = try await animations.animation(atPath: path, maxPixelCount: nil)
        #expect(again != nil)
        #expect(animations.decodeCount == 2, "frames nobody holds are not kept")
    }

    @Test("An abandoned decode finishing second does not evict a live animation from the weak table")
    func abandonedDecodeDoesNotOverwriteLiveEntry() async throws {
        let path = try spinner()
        final class Gate: Sendable {
            private struct State {
                var decodeCount = 0
                var firstStarted: CheckedContinuation<Void, Never>?
                var firstStartedFlag = false
                var firstRelease: CheckedContinuation<Void, Never>?
                var firstReleasedFlag = false
                var landCount = 0
                var secondLanded: CheckedContinuation<Void, Never>?
            }

            private let state = Mutex(State())

            func decode(_ path: String, _ limit: Int?) async -> SharedAnimation? {
                let index = state.withLock { s -> Int in
                    s.decodeCount += 1
                    return s.decodeCount
                }
                let decoded = AnimatedImageDecoder.decode(atPath: path, maxPixelCount: limit).map {
                    SharedAnimation($0)
                }
                if index == 1 {
                    // One lock decides whether the release has come: either it
                    // has, and this resumes itself, or the continuation is left
                    // for `releaseFirst()` to resume. Never both.
                    await withCheckedContinuation { continuation in
                        let (waiter, released) = state.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                            s.firstStartedFlag = true
                            let waiter = s.firstStarted
                            s.firstStarted = nil
                            if !s.firstReleasedFlag { s.firstRelease = continuation }
                            return (waiter, s.firstReleasedFlag)
                        }
                        waiter?.resume()
                        if released { continuation.resume() }
                    }
                }
                return decoded
            }

            func waitForFirstStart() async {
                await withCheckedContinuation { continuation in
                    let alreadyStarted = state.withLock { s -> Bool in
                        if s.firstStartedFlag { return true }
                        s.firstStarted = continuation
                        return false
                    }
                    if alreadyStarted { continuation.resume() }
                }
            }

            func releaseFirst() {
                let waiter = state.withLock { s -> CheckedContinuation<Void, Never>? in
                    s.firstReleasedFlag = true
                    let continuation = s.firstRelease
                    s.firstRelease = nil
                    return continuation
                }
                waiter?.resume()
            }

            func noteLanded() {
                let waiter = state.withLock { s -> CheckedContinuation<Void, Never>? in
                    s.landCount += 1
                    guard s.landCount >= 2 else { return nil }
                    let continuation = s.secondLanded
                    s.secondLanded = nil
                    return continuation
                }
                waiter?.resume()
            }

            func waitForSecondLand() async {
                await withCheckedContinuation { continuation in
                    let done = state.withLock { s -> Bool in
                        if s.landCount >= 2 { return true }
                        s.secondLanded = continuation
                        return false
                    }
                    if done { continuation.resume() }
                }
            }
        }

        let gate = Gate()
        let animations = SharedAnimations(
            decode: { path, limit, _ in await gate.decode(path, limit) },
            didLand: { gate.noteLanded() })

        // Flight 1 starts and suspends inside decode, then its caller cancels.
        let caller1 = Task { try await animations.animation(atPath: path, maxPixelCount: nil) }
        await gate.waitForFirstStart()
        caller1.cancel()
        _ = await caller1.result

        // Flight 2 runs to completion and Caller 2 holds the live instance.
        let live = try #require(await animations.animation(atPath: path, maxPixelCount: nil))

        // Abandoned Flight 1 now finishes and lands after Flight 2.
        gate.releaseFirst()
        await gate.waitForSecondLand()

        // A third caller must still receive Caller 2's live instance without re-decoding.
        let third = try await animations.animation(atPath: path, maxPixelCount: nil)
        #expect(third === live)
        #expect(animations.decodeCount == 2)
    }

    @Test("A smaller view shares an already-held larger animation; a larger view decodes finer frames")
    func largerHeldCopySharedWithSmallerView() async throws {
        let path = try GIFFixture(
            width: 32, height: 32,
            frames: [.init(grey: 0, delay: 10), .init(grey: 127, delay: 20)],
            repeats: 0
        ).write()
        let animations = SharedAnimations()

        // First caller requests reduction 2 (16x16); second requests reduction 4 (8x8)
        // while the reduction-2 copy is held -> shares it without re-decoding.
        let medium = try #require(await animations.animation(atPath: path, maxPixelCount: nil, reduction: 2))
        #expect(medium.reduction == 2)
        #expect((medium.animation.width, medium.animation.height) == (32, 32))
        #expect((medium.animation.frames[0].image.width, medium.animation.frames[0].image.height) == (16, 16))
        #expect(animations.decodeCount == 1)

        let small = try #require(await animations.animation(atPath: path, maxPixelCount: nil, reduction: 4))
        #expect(small === medium, "smaller box reuses already-held larger animation")
        #expect(animations.decodeCount == 1)

        // Third caller requests reduction 1 (32x32), finer than what is held -> decodes again.
        let full = try #require(await animations.animation(atPath: path, maxPixelCount: nil, reduction: 1))
        #expect(full !== medium)
        #expect(full.reduction == 1)
        #expect((full.animation.frames[0].image.width, full.animation.frames[0].image.height) == (32, 32))
        #expect(animations.decodeCount == 2)
    }

    @Test("Concurrent callers share progressive frames on one SharedAnimation while later frames decode")
    func concurrentCallersShareStreamingFrames() async throws {
        let path = try GIFFixture(
            frames: (0..<6).map { GIFFixture.Frame(grey: UInt8($0 * 20), delay: 10) },
            repeats: 0
        ).write()
        let full = try #require(AnimatedImageDecoder.decode(atPath: path, maxPixelCount: nil))
        let partial = AnimatedImage(
            width: full.width, height: full.height, frames: Array(full.frames.prefix(2)),
            plannedDelaysNanos: full.plannedDelaysNanos, plays: full.plays, isComplete: false)

        final class StreamGate: Sendable {
            private struct State {
                var release: CheckedContinuation<Void, Never>?
                var released = false
                var receivedOne: SharedAnimation?
                var receivedTwo: SharedAnimation?
            }
            private let state = Mutex(State())
            func waitUntilReleased() async {
                await withCheckedContinuation { continuation in
                    let shouldResume = state.withLock { s -> Bool in
                        if s.released { return true }
                        s.release = continuation
                        return false
                    }
                    if shouldResume { continuation.resume() }
                }
            }
            func releaseAll() {
                let cont = state.withLock { s -> CheckedContinuation<Void, Never>? in
                    s.released = true
                    defer { s.release = nil }
                    return s.release
                }
                cont?.resume()
            }
            func recordOne(_ shared: SharedAnimation) { state.withLock { $0.receivedOne = shared } }
            func recordTwo(_ shared: SharedAnimation) { state.withLock { $0.receivedTwo = shared } }
            func snapshot() -> (SharedAnimation?, SharedAnimation?) {
                state.withLock { ($0.receivedOne, $0.receivedTwo) }
            }
        }

        let gate = StreamGate()
        let animations = SharedAnimations(decodeStreaming: { _, _, reduction, onProgress in
            onProgress?(partial)
            await gate.waitUntilReleased()
            guard !Task.isCancelled else { return nil }
            return SharedAnimation(full, reduction: reduction)
        })

        let first = Task {
            try await animations.animation(
                atPath: path, maxPixelCount: nil, onProgress: { gate.recordOne($0) })
        }
        let second = Task {
            try await animations.animation(
                atPath: path, maxPixelCount: nil, onProgress: { gate.recordTwo($0) })
        }

        await settle(until: {
            let (one, two) = gate.snapshot()
            return one != nil && two != nil
        })
        let (onePartial, twoPartial) = gate.snapshot()
        let sharedPartial = try #require(onePartial)
        #expect(twoPartial === sharedPartial, "both callers receive the same streaming SharedAnimation")
        #expect(!sharedPartial.isComplete)
        #expect(sharedPartial.animation.frames.count == 2)
        #expect(sharedPartial.animation.totalDurationNanos == full.totalDurationNanos)

        gate.releaseAll()
        let oneFinal = try #require(await first.value)
        let twoFinal = try #require(await second.value)
        #expect(oneFinal === sharedPartial && twoFinal === sharedPartial)
        #expect(oneFinal.isComplete && oneFinal.animation.frames.count == 6)
        #expect(animations.decodeCount == 1)
    }

    @Test("_ImageCore.decodedAnimation returns nil when cancelled with cache == nil")
    func uncachedDecodedAnimationReturnsNilOnCancellation() async throws {
        let path = try spinner()
        let result: _ImageCore.DecodedAnimation? = await withTaskGroup(of: _ImageCore.DecodedAnimation?.self) { group in
            group.cancelAll()
            group.addTask {
                await _ImageCore.decodedAnimation(
                    path: path, maxPixelCount: nil, reduction: 1, cache: nil,
                    initialMonoSettings: nil, onProgress: nil)
            }
            return await group.next().flatMap { $0 }
        }
        #expect(result == nil)
    }
}
