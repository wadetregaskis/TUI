//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimatedImageDecodingTests.swift
//
//  An animated file's frames, its timing, and what it is allowed to hold.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUIImage
@testable import TUITestSupport

#if canImport(ImageIO)
    import ImageIO
    import UniformTypeIdentifiers
#endif

@Suite("An animated file's frames")
struct AnimatedImageDecodingTests {
    private static let budget = AnimatedImageDecoder.byteBudget
    private static let limit = AnimatedImageDecoder.frameLimit

    private func grey(_ image: RGBAImage, _ x: Int, _ y: Int) -> UInt8 { image.pixel(at: x, y).r }

    // MARK: - What a GIF states

    @Test("A GIF plays once with no looping extension, and its repeats and one more with one, 0 being forever")
    func plays() throws {
        let frames = [GIFFixture.Frame(grey: 0), GIFFixture.Frame(grey: 100)]
        #expect(GIFStructure(GIFFixture(frames: frames).data)?.plays == 1)
        #expect(GIFStructure(GIFFixture(frames: frames, repeats: 0).data)?.plays == nil)
        #expect(GIFStructure(GIFFixture(frames: frames, repeats: 2).data)?.plays == 3)
        #expect(GIFStructure(GIFFixture(frames: frames).data)?.frameCount == 2)
    }

    @Test("A file cut short is read as far as it goes, and what is not a GIF is not one")
    func truncated() throws {
        let whole = GIFFixture(frames: [.init(grey: 0), .init(grey: 100)]).data
        for cut in stride(from: 0, to: whole.count, by: 7) {
            _ = GIFStructure(whole.prefix(cut))
        }
        #expect(GIFStructure(whole.prefix(whole.count - 2))?.frameCount == 2)
        #expect(GIFStructure(Data("not a picture at all".utf8)) == nil)
        #expect(AnimatedImageDecoder.decodeGIF(
            whole.prefix(40), maxPixelCount: nil, byteBudget: Self.budget, frameLimit: Self.limit) == nil)
    }

    @Test("What a first frame leaves undrawn is clear, whatever background colour the file names")
    func undrawnIsClear() throws {
        var data = GIFFixture(
            frames: [.init(grey: 100, rect: (0, 0, 4, 4)), .init(grey: 20, rect: (0, 0, 2, 2))]).data
        data[11] = 60  // the background's index
        let animation = try #require(
            AnimatedImageDecoder.decodeGIF(data, maxPixelCount: nil, byteBudget: Self.budget, frameLimit: Self.limit))
        for frame in animation.frames {
            #expect(frame.image.pixels[7 * 8 + 7].a == 0)
            #expect(frame.image.pixels[3 * 8 + 3].a == 255)
        }
    }

    // MARK: - Both decoders

    @Test("A small file that declares a huge canvas is not decoded to play")
    func hugeCanvas() {
        let fixture = GIFFixture(
            width: 6_000, height: 6_000,
            frames: [.init(grey: 100, rect: (0, 0, 4, 4)), .init(grey: 20, rect: (0, 0, 4, 4))])
        #expect(
            AnimatedImageDecoder.decodeGIF(
                fixture.data, maxPixelCount: nil, byteBudget: Self.budget, frameLimit: Self.limit) == nil)
        #expect(AnimatedImageDecoder.decode(fixture.data, maxPixelCount: nil) == nil)
        #expect(AnimatedImageDecoder.fits(width: 7_680, height: 4_320, maxPixelCount: nil), "an 8K screen's")
    }

    /// The frames of a file that composites: a rectangle left, one taken back,
    /// and one painted after it.
    private var compositing: GIFFixture {
        GIFFixture(
            frames: [
                .init(grey: 100, delay: 5),
                .init(grey: 20, rect: (0, 0, 4, 4), delay: 20, disposal: 3),
                .init(grey: 60, rect: (4, 4, 4, 4), delay: 30, disposal: 1),
                .init(grey: 40, rect: (0, 4, 2, 2), delay: 40, disposal: 2),
                .init(grey: 80, rect: (6, 0, 2, 2), delay: 1),
            ], repeats: 1)
    }

    private func checkCompositing(_ animation: AnimatedImage?) throws {
        let animation = try #require(animation)
        #expect(animation.frames.count == 5)
        #expect((animation.width, animation.height) == (8, 8))
        #expect(animation.plays == 2)
        // In hundredths of a second as stated, and a delay of 10 ms is 100 ms.
        #expect(animation.frames.map { (frame: AnimatedImage.Frame) -> Int64 in frame.delayNanos / 1_000_000 } == [50, 200, 300, 400, 100] as [Int64])
        let images = animation.frames.map(\.image)
        let (back, first) = (GIFFixture.level(100), GIFFixture.level(20))
        #expect(grey(images[0], 0, 0) == back)
        #expect(grey(images[1], 0, 0) == first && grey(images[1], 7, 7) == back)
        // "Restore to previous" took the first rectangle back.
        #expect(grey(images[2], 0, 0) == back && grey(images[2], 7, 7) == GIFFixture.level(60))
        #expect(grey(images[3], 0, 4) == GIFFixture.level(40) && grey(images[3], 7, 7) == GIFFixture.level(60))
        // "Clear" took that one away, to the file's background colour.
        #expect(grey(images[4], 0, 4) == GIFFixture.level(0))
        #expect(grey(images[4], 6, 0) == GIFFixture.level(80) && grey(images[4], 7, 7) == GIFFixture.level(60))
    }

    @Test("stb_image's decoder composites a GIF's frames, one at a time")
    func stbCompositing() throws {
        try checkCompositing(
            AnimatedImageDecoder.decodeGIF(
                compositing.data, maxPixelCount: nil, byteBudget: Self.budget, frameLimit: Self.limit))
    }

    #if canImport(ImageIO)
        @Test("ImageIO's frames of a GIF are the same ones")
        func imageIOCompositing() throws {
            try checkCompositing(AnimatedImageDecoder.decode(compositing.data, maxPixelCount: nil))
        }

        /// An APNG, by the only writer of one to hand.
        private func writeAPNG(frames: [UInt8], delay: Double, plays: Int) throws -> Data {
            let out = NSMutableData()
            let destination = try #require(
                CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, frames.count, nil))
            CGImageDestinationSetProperties(
                destination,
                [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: plays]] as CFDictionary)
            for level in frames {
                let pixels = [UInt8](repeating: level, count: 4 * 4)
                let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
                // Outside the macro: Swift 6.4 warns of this call inside it, even with `unsafe` before it.
                let made = unsafe CGImage(
                    width: 4, height: 4, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 4,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
                let image = try #require(made)
                CGImageDestinationAddImage(
                    destination, image,
                    [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: delay]] as CFDictionary)
            }
            #expect(CGImageDestinationFinalize(destination))
            return out as Data
        }

        @Test("ImageIO plays an APNG, its loop count counting plays")
        func apng() throws {
            let data = try writeAPNG(frames: [10, 200, 90], delay: 0.2, plays: 3)
            #expect(AnimatedImageDecoder.mayAnimate(head: [UInt8](data.prefix(4_096))))
            let animation = try #require(AnimatedImageDecoder.decode(data, maxPixelCount: nil))
            try #require(animation.frames.count == 3)
            #expect(animation.plays == 3)
            #expect(animation.frames.map { (frame: AnimatedImage.Frame) -> Int64 in frame.delayNanos / 1_000_000 } == [200, 200, 200] as [Int64])
            #expect(grey(animation.frames[1].image, 0, 0) > grey(animation.frames[0].image, 0, 0))
        }

        @Test("A PNG of one picture is not one")
        func stillPNG() throws {
            let data = try writeAPNG(frames: [10], delay: 0, plays: 0)
            #expect(AnimatedImageDecoder.decode(data, maxPixelCount: nil) == nil)
        }
    #endif

    @Test("A GIF of one picture is not one, and neither is one over the pixel limit")
    func notAnimated() throws {
        let single = GIFFixture(frames: [.init(grey: 0)]).data
        #expect(AnimatedImageDecoder.decode(single, maxPixelCount: nil) == nil)
        let two = GIFFixture(frames: [.init(grey: 0), .init(grey: 100)]).data
        #expect(AnimatedImageDecoder.decode(two, maxPixelCount: 63) == nil)
        #expect(AnimatedImageDecoder.decode(two, maxPixelCount: 64) != nil)
    }

    // MARK: - Telling from a file's first bytes

    @Test("A file's first bytes say whether it is worth reading for frames")
    func head() {
        #expect(AnimatedImageDecoder.mayAnimate(head: Array("GIF89a".utf8)))
        #expect(!AnimatedImageDecoder.mayAnimate(head: [0xFF, 0xD8, 0xFF, 0xE0]))
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        func chunk(_ name: String, length: UInt8 = 0) -> [UInt8] {
            [0, 0, 0, length] + Array(name.utf8) + [UInt8](repeating: 0, count: Int(length) + 4)
        }
        func webP(flags: UInt8) -> [UInt8] {
            // Two typed halves rather than one chain of `+`s, for the type checker.
            let riff: [UInt8] = Array("RIFF".utf8) + [0, 0, 0, 0]
            let header: [UInt8] = Array("WEBPVP8X".utf8) + [10, 0, 0, 0, flags, 0, 0, 0]
            return riff + header
        }
        // By ImageIO's being here, the only decoder of APNG, and of WebP but
        // for WIC on Windows.
        #if canImport(ImageIO)
            let (hasAPNG, hasWebP) = (true, true)
        #elseif os(Windows)
            let (hasAPNG, hasWebP) = (false, true)
        #else
            let (hasAPNG, hasWebP) = (false, false)
        #endif
        let apng = signature + chunk("IHDR", length: 13) + chunk("acTL", length: 8) + chunk("IDAT", length: 2)
        #expect(AnimatedImageDecoder.mayAnimate(head: apng) == hasAPNG)
        #expect(!AnimatedImageDecoder.mayAnimate(head: signature + chunk("IHDR", length: 13) + chunk("IDAT", length: 2)))
        #expect(AnimatedImageDecoder.mayAnimate(head: webP(flags: 0x02)) == hasWebP)
        #expect(!AnimatedImageDecoder.mayAnimate(head: webP(flags: 0x10)))
    }

    // MARK: - The bound

    @Test("A file within the budget is kept whole")
    func plannedWhole() {
        let plan = FramePlan(canvasWidth: 480, canvasHeight: 270, frameCount: 100, byteBudget: Self.budget, frameLimit: Self.limit)
        #expect(plan == FramePlan(canvasWidth: 480, canvasHeight: 270, frameCount: 1, byteBudget: Self.budget, frameLimit: Self.limit))
        #expect(plan.stride == 1 && plan.frameWidth == 480 && plan.frameHeight == 270)
    }

    @Test("FramePlan reduces frame dimensions before applying the byte budget, clamping edge reductions")
    func plannedWithReduction() {
        let reduced = FramePlan(
            canvasWidth: 480, canvasHeight: 270, frameCount: 100, byteBudget: Self.budget, frameLimit: Self.limit,
            reduction: 4)
        #expect(reduced.stride == 1 && reduced.frameWidth == 120 && reduced.frameHeight == 67)

        // Still capped by byteBudget when reduced frames still exceed it.
        let tightBudget = 10 * 30 * 15 * 4
        let capped = FramePlan(
            canvasWidth: 480, canvasHeight: 240, frameCount: 10, byteBudget: tightBudget, frameLimit: Self.limit,
            reduction: 2)
        #expect(capped.frameWidth * capped.frameHeight * 4 * 10 <= tightBudget)
        #expect(capped.frameWidth < 240 && capped.frameHeight < 120)

        // Non-positive reduction clamps to 1; reduction larger than canvas keeps full canvas.
        let clampedLow = FramePlan(
            canvasWidth: 16, canvasHeight: 16, frameCount: 4, byteBudget: Self.budget, frameLimit: Self.limit,
            reduction: 0)
        #expect(clampedLow.frameWidth == 16 && clampedLow.frameHeight == 16)
        let largerThanCanvas = FramePlan(
            canvasWidth: 8, canvasHeight: 8, frameCount: 4, byteBudget: Self.budget, frameLimit: Self.limit,
            reduction: 16)
        #expect(largerThanCanvas.frameWidth == 8 && largerThanCanvas.frameHeight == 8)
    }

    @Test("Decoding with reduction shrinks kept frames while preserving full canvas size and maxPixelCount")
    func decodedWithReduction() throws {
        let fixture = GIFFixture(
            width: 64, height: 32,
            frames: [.init(grey: 20, delay: 10), .init(grey: 100, delay: 20)],
            repeats: 0)
        for animation in [
            AnimatedImageDecoder.decodeGIF(
                fixture.data, maxPixelCount: nil, byteBudget: Self.budget, frameLimit: Self.limit, reduction: 4),
            AnimatedImageDecoder.decode(fixture.data, maxPixelCount: nil, reduction: 4),
        ] {
            let animation = try #require(animation)
            #expect((animation.width, animation.height) == (64, 32))
            #expect(animation.frames.count == 2)
            #expect(animation.frames.allSatisfy { $0.image.width == 16 && $0.image.height == 8 })
        }
        // maxPixelCount still gates the full canvas size (64*32 = 2048 > 1000).
        #expect(AnimatedImageDecoder.decode(fixture.data, maxPixelCount: 1_000, reduction: 4) == nil)
    }

    @Test(
        "However large or long the file, what is kept is within the budget",
        arguments: [
            (1_000, 1_000, 100), (65_535, 65_535, 1_000), (65_535, 1, 2), (1, 65_535, 2), (4_096, 2_160, 100_000),
            (320, 240, 5_000),
        ])
    func plannedWithin(width: Int, height: Int, frames: Int) {
        let plan = FramePlan(canvasWidth: width, canvasHeight: height, frameCount: frames, byteBudget: Self.budget, frameLimit: Self.limit)
        let kept = (frames + plan.stride - 1) / plan.stride
        #expect(kept <= Self.limit)
        #expect(plan.frameWidth * plan.frameHeight * 4 * kept <= Self.budget)
        #expect(plan.frameWidth >= 1 && plan.frameHeight >= 1)
        #expect(plan.frameWidth <= width && plan.frameHeight <= height)
    }

    @Test("A file past the budget keeps every frame, scaled down, its size still the file's")
    func scaledDown() throws {
        let fixture = GIFFixture(width: 64, height: 32, frames: (0..<4).map { .init(grey: UInt8($0 * 20)) })
        let budget = 4 * 16 * 8 * 4
        for animation in [
            AnimatedImageDecoder.decodeGIF(fixture.data, maxPixelCount: nil, byteBudget: budget, frameLimit: Self.limit),
            AnimatedImageDecoder.decode(fixture.data, maxPixelCount: nil, byteBudget: budget),
        ] {
            let animation = try #require(animation)
            try #require(animation.frames.count == 4)
            #expect((animation.width, animation.height) == (64, 32))
            let held = animation.frames.reduce(0) { $0 + $1.image.pixels.count * 4 }
            #expect(held <= budget)
            #expect(animation.frames[0].image.width == 16)
        }
    }

    @Test("Past the frame limit every nth frame stands for the ones it skips, for as long")
    func strided() throws {
        let fixture = GIFFixture(frames: (0..<10).map { .init(grey: UInt8($0 * 10), delay: 2 + $0) }, repeats: 0)
        for animation in [
            AnimatedImageDecoder.decodeGIF(fixture.data, maxPixelCount: nil, byteBudget: Self.budget, frameLimit: 4),
            AnimatedImageDecoder.decode(fixture.data, maxPixelCount: nil, frameLimit: 4),
        ] {
            let animation = try #require(animation)
            #expect(animation.frames.count == 4)
            // Both sides typed, and named apart from the `#expect`, for the type checker.
            let greys: [UInt8] = animation.frames.map { grey($0.image, 0, 0) }
            let kept: [UInt8] = [0, 3, 6, 9].map { (frame: Int) in GIFFixture.level(UInt8(frame * 10)) }
            #expect(greys == kept)
            #expect(animation.frames.map { (frame: AnimatedImage.Frame) -> Int64 in frame.delayNanos / 1_000_000 } == [90, 180, 270, 110] as [Int64])
        }
    }

    // MARK: - Timing

    private func timed(_ milliseconds: [Int], plays: Int?) -> AnimatedImage {
        AnimatedImage(
            width: 1, height: 1,
            frames: milliseconds.map {
                AnimatedImage.Frame(image: RGBAImage(width: 0, height: 0, pixels: []), delayNanos: Int64($0) * 1_000_000)
            }, plays: plays)
    }

    private func milli(_ value: Int64) -> Int64 { value * 1_000_000 }

    /// Whether `animation` shows frame `index` at `milliseconds`, with the next
    /// due at `next` milliseconds.
    private func shows(_ animation: AnimatedImage, _ index: Int, at milliseconds: Int64, next: Int64) -> Bool {
        let position = animation.position(atElapsed: milli(milliseconds))
        return position.index == index && position.nextChange == milli(next)
    }

    @Test("The frame showing follows the time, and says when the next is due")
    func position() {
        let animation = timed([100, 200, 100], plays: nil)
        #expect(shows(animation, 0, at: 0, next: 100))
        #expect(animation.position(atElapsed: milli(100) - 1).index == 0)
        #expect(shows(animation, 1, at: 100, next: 300))
        #expect(shows(animation, 2, at: 399, next: 400))
        #expect(shows(animation, 0, at: 400, next: 500))
        // Forever is forever, and a late frame skips what it missed.
        #expect(shows(animation, 1, at: 4_000_150, next: 4_000_300))
    }

    @Test("A count of plays ends on the last frame, with nothing more due")
    func ends() {
        let animation = timed([100, 100], plays: 2)
        #expect(shows(animation, 0, at: 250, next: 300))
        #expect(shows(animation, 1, at: 399, next: 400))
        #expect(animation.position(atElapsed: milli(400)).index == 1)
        #expect(animation.position(atElapsed: milli(400)).nextChange == nil)
        #expect(animation.position(atElapsed: milli(90_000)).nextChange == nil)
    }

    @Test("A delay of 10 ms or less shows for 100 ms, as in a browser")
    func delays() {
        #expect(AnimatedImage.delayNanos(milliseconds: 0) == milli(100))
        #expect(AnimatedImage.delayNanos(milliseconds: 10) == milli(100))
        #expect(AnimatedImage.delayNanos(milliseconds: 20) == milli(20))
        #expect(AnimatedImage.delayNanos(milliseconds: 655_350) == milli(655_350))
        #expect(AnimatedImage.delayNanos(milliseconds: Int.max) == Int64.max)
        let huge = AnimatedImage(
            width: 1, height: 1,
            frames: [
                AnimatedImage.Frame(image: RGBAImage(width: 0, height: 0, pixels: []), delayNanos: Int64.max - 10),
                AnimatedImage.Frame(image: RGBAImage(width: 0, height: 0, pixels: []), delayNanos: 100),
            ],
            plays: 1)
        let pos = huge.position(atElapsed: 10)
        #expect(pos.index == 0 && pos.nextChange == Int64.max - 10)
        let plan = FramePlan(canvasWidth: 1, canvasHeight: Int.max, frameCount: 1, byteBudget: 1024, frameLimit: 10)
        #expect(plan.frameWidth >= 1 && plan.frameHeight >= 1)
    }

    // MARK: - Streaming decode

    @Test("Streaming decode publishes partial frames with the full upfront delay schedule before completion")
    func streamingPublishesPartialWithFullSchedule() throws {
        let fixture = GIFFixture(
            frames: (0..<12).map { index in
                GIFFixture.Frame(grey: UInt8(index * 10), delay: index.isMultiple(of: 2) ? 10 : 20)
            },
            repeats: 0)
        let partialsBox = Mutex<[AnimatedImage]>([])
        let decoded = AnimatedImageDecoder.decodeStreaming(
            fixture.data, maxPixelCount: nil,
            onProgress: { image in partialsBox.withLock { $0.append(image) } })
        let final = try #require(decoded)
        #expect(final.isComplete)
        #expect(final.frames.count == 12)

        let partials = partialsBox.withLock { $0 }
        #expect(!partials.isEmpty, "must publish before the last frame finishes")
        let first = try #require(partials.first)
        #expect(!first.isComplete)
        #expect(first.frames.count == 2, "publishes as soon as frame 2 lands")
        #expect(first.plannedDelaysNanos == final.plannedDelaysNanos)
        #expect(first.totalDurationNanos == final.totalDurationNanos)
        #expect(first.plays == final.plays)

        // Clock advances across decoded frames without jumping when remaining frames arrive.
        #expect(first.position(atElapsed: milli(0)) == (0, milli(100)))
        #expect(first.position(atElapsed: milli(100)) == (1, milli(300)))
        // Past the last decoded frame, clamps to frame 1 with no busy wake until more frames land.
        #expect(first.position(atElapsed: milli(350)) == (1, nil))
        // Once complete, the same elapsed time lands on frame 2 on the identical clock.
        #expect(final.position(atElapsed: milli(350)) == (2, milli(400)))
    }

    @Test("Cancelling mid-stream stops decoding and returns nil")
    func streamingCancelsCleanlyMidStream() async throws {
        let fixture = GIFFixture(
            frames: (0..<40).map { GIFFixture.Frame(grey: UInt8($0 * 3), delay: 10) },
            repeats: 0)
        let data = fixture.data
        let task = Task<AnimatedImage?, Never> {
            AnimatedImageDecoder.decodeStreaming(
                data, maxPixelCount: nil,
                onProgress: { partial in
                    if partial.frames.count >= 2 {
                        unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                    }
                })
        }
        let result = await task.value
        #expect(result == nil, "cancelled streaming decode must return nil")
    }

    @Test("Hostile PNG chunk lengths do not overflow mayAnimate header scan")
    func hostilePNGChunkLengthsDoNotOverflow() {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        // Chunk length 0xFFFF_FFFF followed by a non-IDAT/non-acTL chunk type ("tEXt").
        let hugeMax = pngSignature + [0xFF, 0xFF, 0xFF, 0xFF] + Array("tEXt".utf8) + [0, 0, 0, 0]
        // Chunk length 0x7FFF_FFF8 (would overflow 32-bit `12 + length`).
        let huge32 = pngSignature + [0x7F, 0xFF, 0xFF, 0xF8] + Array("tEXt".utf8) + [0, 0, 0, 0]
        #if canImport(ImageIO)
            #expect(AnimatedImageDecoder.mayAnimate(head: hugeMax))
            #expect(AnimatedImageDecoder.mayAnimate(head: huge32))
        #else
            #expect(!AnimatedImageDecoder.mayAnimate(head: hugeMax))
            #expect(!AnimatedImageDecoder.mayAnimate(head: huge32))
        #endif
    }

    @Test("An unreadable existing file path reports a diagnostic instead of failing silently")
    func unreadablePathReportsDiagnostic() throws {
        let dir = TestFiles.folder
            .appendingPathComponent("tui-anim-dir-\(UUID().uuidString)", isDirectory: true)
        let logFile = TestFiles.folder
            .appendingPathComponent("tui-anim-diag-\(UUID().uuidString).log")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: logFile)
        }
        let result = AnimatedImageDecoder.decodeStreaming(
            atPath: dir.path, maxPixelCount: nil, onProgress: nil, diagnosticsDestination: logFile.path)
        #expect(result == nil)
        let logged = try #require(String(bytes: Data(contentsOf: logFile), encoding: .utf8))
        #expect(logged.contains("could not read"), "\(logged)")
        #expect(logged.contains(dir.lastPathComponent), "\(logged)")
    }
}
